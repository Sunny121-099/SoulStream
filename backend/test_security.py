import base64
import hashlib
import hmac
import os
import unittest
from unittest.mock import patch

import httpx
from fastapi.testclient import TestClient

import auto_moods
import main


class AutoMoodsSecurityTest(unittest.TestCase):
    def setUp(self):
        auto_moods._recent.clear()
        auto_moods._daily.clear()
        self.client = TestClient(auto_moods.app)
        self.ranking = {
            "time": "Morning",
            "day_of_week": 1,
            "weather": None,
            "terrain": None,
            "output": "Unknown",
            "artists": ["Example"],
            "tracks": [{"title": "Example song", "artist": "Example"}],
        }

    def test_only_supported_fields_reach_gemini(self):
        with patch.object(auto_moods, "ask_gemini") as upstream:
            response = self.client.post(
                "/v1/auto-moods/rank", json={**self.ranking, "coordinates": [0, 0]}
            )
            self.assertEqual(response.status_code, 422)
            self.assertNotIn("coordinates", response.text)
            upstream.assert_not_called()

    def test_request_body_has_size_limit(self):
        response = self.client.post(
            "/v1/auto-moods/rank",
            content=b" " * (auto_moods.BODY_LIMIT + 1),
            headers={"content-type": "application/json"},
        )
        self.assertEqual(response.status_code, 413)

    def test_rank_returns_permitted_unique_indices_only(self):
        with patch.object(auto_moods, "ask_gemini", return_value="[true,0,0,1,-1]"):
            response = self.client.post("/v1/auto-moods/rank", json=self.ranking)
        self.assertEqual(response.json(), {"indices": [0]})

    def test_rank_can_include_copy_in_the_same_gemini_call(self):
        reply = """{
          "indices": [0],
          "headline": "  Morning light ",
          "captions": [
            {"index": 2, "line": "Out of range"},
            {"index": 0, "line": "A lighter start"},
            {"index": 0, "line": "Same track again"}
          ]
        }"""
        with patch.object(auto_moods, "ask_gemini", return_value=reply) as upstream:
            response = self.client.post("/v1/auto-moods/rank?copy=1", json=self.ranking)
        self.assertEqual(response.json(), {
            "indices": [0],
            "copy": {
                "headline": "Morning light",
                "captions": [{"index": 0, "line": "A lighter start"}],
            },
        })
        upstream.assert_awaited_once()
        self.assertTrue(upstream.call_args.kwargs["include_copy"])

    def test_activity_returns_exact_prompt_only_when_requested(self):
        with patch.object(auto_moods, "ask_gemini", return_value="[0]") as upstream:
            response = self.client.post(
                "/v1/auto-moods/rank",
                json=self.ranking,
                headers={"x-soulstream-activity": "1"},
            )
        self.assertEqual(
            response.json(), {"indices": [0], "prompt": upstream.call_args.args[1]}
        )
        with patch.object(auto_moods, "ask_gemini", return_value="No known failures.") as upstream:
            response = self.client.post(
                "/v1/auto-moods/diagnostics",
                json={"playback": 0, "download": 0, "recommendations": 0},
                headers={"x-soulstream-activity": "1"},
            )
        self.assertEqual(
            response.json(),
            {"summary": "No known failures.", "prompt": upstream.call_args.args[1]},
        )

    def test_quota_blocks_upstream_call(self):
        with patch.dict(os.environ, {"GEMINI_API_KEY": "test-key"}):
            with patch.object(auto_moods, "DAILY_LIMIT", 1):
                # Simulate a full daily budget before handling the request.
                auto_moods._daily.append(auto_moods.monotonic())
                with patch.object(auto_moods.httpx, "AsyncClient") as upstream:
                    response = self.client.post("/v1/auto-moods/rank", json=self.ranking)
                    self.assertEqual(response.status_code, 429)
                    upstream.assert_not_called()

    def test_music_search_uses_one_short_prompt_with_optional_context(self):
        with patch.object(auto_moods, "ask_gemini", return_value="  road trip songs  ") as ai:
            response = self.client.post(
                "/v1/auto-moods/search",
                json={
                    "kind": "activity",
                    "request": "Road trip",
                    "time": "Morning",
                    "weather": "rain",
                    "artists": ["Example"],
                },
            )
        self.assertEqual(response.json(), {"query": "road trip songs"})
        ai.assert_awaited_once()
        self.assertTrue(ai.call_args.kwargs["short_answer"])
        self.assertIn('"artists":["Example"]', ai.call_args.args[1])

    def test_music_chat_keeps_context_and_returns_a_reply_and_query(self):
        model_output = '{"reply":"Let’s slow it down.","query":"quiet Hindi acoustic"}'
        request = {
            "kind": "mood",
            "request": "Make it quieter",
            "time": "Evening",
            "previous": ["Hindi songs for my drive"],
            "last_query": "Hindi road trip music",
        }
        with patch.object(auto_moods, "ask_gemini", return_value=model_output) as ai:
            response = self.client.post("/v1/auto-moods/chat", json=request)
            self.assertEqual(response.json(), {
                "reply": "Let’s slow it down.",
                "query": "quiet Hindi acoustic",
            })
            self.assertIn('"last_query":"Hindi road trip music"', ai.call_args.args[1])
            self.assertEqual(ai.call_args.kwargs["response_schema"], auto_moods.CHAT_SCHEMA)
            ai.assert_awaited_once()
            response = self.client.post(
                "/v1/auto-moods/chat", json={**request, "previous": ["Hi"] * 4}
            )
            self.assertEqual(response.status_code, 422)
            ai.assert_awaited_once()

    def test_chat_continues_after_an_empty_legacy_query(self):
        request = {
            "kind": "mood", "request": "Thanks", "time": "Evening",
            "previous": ["Listener: Hi | Soul: How are you?"],
            "last_query": "",
        }
        with patch.object(auto_moods, "ask_gemini",
                          return_value='{"reply":"You’re welcome!","query":""}') as ai:
            response = self.client.post("/v1/auto-moods/chat", json=request)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), {"reply": "You’re welcome!", "query": ""})
        self.assertIn('"last_query":null', ai.call_args.args[1])
        self.assertIn("ask one useful", ai.call_args.args[1])
        self.assertIn("return an empty query and continue talking", ai.call_args.args[1])
        self.assertIn("Never claim to have searched", ai.call_args.args[1])

    def test_chat_preserves_provider_rate_limit_and_rejects_other_upstream_4xx(self):
        request = {"kind": "mood", "request": "Hello", "time": "Night"}
        for upstream_status, expected in [(429, 429), (401, 424), (500, 502)]:
            with self.subTest(status=upstream_status):
                with patch.dict(os.environ, {"GEMINI_API_KEY": "test-key"}):
                    with patch.object(auto_moods.httpx, "AsyncClient") as upstream:
                        post = upstream.return_value.__aenter__.return_value.post
                        post.return_value = httpx.Response(
                            upstream_status,
                            request=httpx.Request("POST", "https://example.test"),
                            headers={"retry-after": "90"},
                            json={"error": "private upstream details"},
                        )
                        response = self.client.post("/v1/auto-moods/chat", json=request)
                        self.assertEqual(response.status_code, expected)
                        self.assertNotIn("private upstream details", response.text)
                        if expected == 429:
                            self.assertEqual(response.headers["retry-after"], "90")
                        post.assert_awaited_once()

    def test_chat_reports_provider_timeout_without_exposing_details(self):
        request = {"kind": "mood", "request": "Hello", "time": "Night"}
        with patch.dict(os.environ, {"GEMINI_API_KEY": "test-key"}):
            with patch.object(auto_moods.httpx, "AsyncClient") as upstream:
                post = upstream.return_value.__aenter__.return_value.post
                post.side_effect = httpx.ReadTimeout("private upstream details")
                response = self.client.post("/v1/auto-moods/chat", json=request)
                self.assertEqual(response.status_code, 504)
                self.assertNotIn("private upstream details", response.text)
                post.assert_awaited_once()

    def test_humming_sends_bounded_audio_and_returns_only_track_names(self):
        settings = {
            "ACRCLOUD_HUMMING_HOST": "identify-example.acrcloud.com",
            "ACRCLOUD_HUMMING_KEY": "test-project",
            "ACRCLOUD_HUMMING_SECRET": "test-secret",
        }
        audio = b"\0\0\0\x18ftyp" + bytes(160)
        path = "/v1/auto-moods/humming"
        with patch.dict(os.environ, settings):
            self.assertEqual(self.client.get(path).json(), {"available": True})
            with patch.object(auto_moods.httpx, "AsyncClient") as client:
                post = client.return_value.__aenter__.return_value.post
                post.return_value = httpx.Response(
                    200,
                    request=httpx.Request("POST", "https://identify-example.acrcloud.com/v1/identify"),
                    json={
                        "status": {"code": 0},
                        "metadata": {"humming": [
                            {"title": "A song", "artists": [{"name": "An artist"}], "acrid": "internal"},
                        ]},
                    },
                )
                headers = {"content-type": "audio/mp4"}
                too_large = self.client.post(path, content=audio * 2000, headers=headers)
                self.assertEqual(too_large.status_code, 413)
                post.assert_not_called()
                response = self.client.post(path, content=audio, headers=headers)
        self.assertEqual(response.json(), {"matches": [{"title": "A song", "artist": "An artist"}]})
        post.assert_awaited_once()
        fields = post.call_args.kwargs["data"]
        material = f"POST\n/v1/identify\ntest-project\naudio\n1\n{fields['timestamp']}"
        signature = hmac.new(b"test-secret", material.encode(), hashlib.sha1).digest()
        self.assertEqual(fields["signature"], base64.b64encode(signature).decode())
        self.assertEqual(post.call_args.kwargs["files"]["sample"][1], audio)

    def test_public_app_has_no_youtube_account_routes(self):
        self.assertEqual(self.client.get("/playlists").status_code, 404)
        self.assertEqual(self.client.get("/docs").status_code, 404)

    def test_legacy_account_routes_reject_remote_clients_and_origins(self):
        remote = TestClient(main.app, base_url="http://127.0.0.1")
        self.assertEqual(remote.get("/playlists").status_code, 403)
        local = TestClient(
            main.app, base_url="http://127.0.0.1", client=("127.0.0.1", 54432)
        )
        self.assertEqual(
            local.get("/playlists", headers={"origin": "https://example.invalid"}).status_code,
            403,
        )
        with patch.object(main, "_get_write_client", side_effect=RuntimeError("private data")):
            response = local.get("/playlists")
            self.assertEqual(response.status_code, 502)
            self.assertNotIn("private data", response.text)


if __name__ == "__main__":
    unittest.main()
