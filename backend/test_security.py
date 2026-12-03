import os
import unittest
from unittest.mock import patch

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
