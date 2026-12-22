import os
import unittest
from unittest.mock import patch

from fastapi.testclient import TestClient

import auto_moods
import song_recognition as recognition


class SongRecognitionTest(unittest.TestCase):
    path = "/v1/auto-moods/song-recognition"
    audio = b"\0\0\0\x18ftyp" + bytes(160)
    headers = {"content-type": "audio/mp4"}

    def setUp(self):
        recognition._recent.clear()
        recognition._daily.clear()
        recognition._in_flight = 0
        self.client = TestClient(auto_moods.app)
        self.env = patch.dict(os.environ, {"SOULSTREAM_SHAZAM_RECOGNITION": "1"})
        self.sdk = patch.object(recognition, "_sdk_available", return_value=True)
        self.env.start()
        self.sdk.start()
        self.addCleanup(self.env.stop)
        self.addCleanup(self.sdk.stop)

    def test_disabled_service_does_not_call_adapter(self):
        with patch.dict(os.environ, {"SOULSTREAM_SHAZAM_RECOGNITION": "0"}):
            self.assertEqual(self.client.get(self.path).json(), {
                "available": False, "provider": "shazamio",
            })
            with patch.object(recognition, "recognize_audio") as upstream:
                self.assertEqual(self.client.post(self.path, content=self.audio, headers=self.headers).status_code, 503)
                upstream.assert_not_called()

    def test_missing_library_is_unavailable(self):
        with patch.object(recognition, "_sdk_available", return_value=False):
            self.assertEqual(self.client.get(self.path).json()["available"], False)

    def test_status_and_validation_do_not_send_audio(self):
        self.assertEqual(self.client.get(self.path).json(), {
            "available": True, "provider": "shazamio",
        })
        with patch.object(recognition, "recognize_audio") as upstream:
            self.assertEqual(self.client.post(self.path, json={}).status_code, 415)
            self.assertEqual(self.client.post(self.path, content=b"x" * 256, headers=self.headers).status_code, 422)
            self.assertEqual(self.client.post(self.path, content=self.audio * 2000, headers=self.headers).status_code, 413)
            upstream.assert_not_called()

    def test_recognition_returns_only_title_and_artist(self):
        answer = {
            "matches": [{"id": "secret"}],
            "track": {"title": "  Real  song ", "subtitle": "An artist",
                      "url": "https://untrusted.example", "id": "provider"},
            "raw_audio": "private",
        }
        with patch.object(recognition, "recognize_audio", return_value=answer) as upstream:
            response = self.client.post(self.path, content=self.audio, headers=self.headers)
            upstream.assert_awaited_once_with(self.audio)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), {"matches": [{"title": "Real song", "artist": "An artist"}]})
        self.assertEqual(recognition._in_flight, 0)

    def test_no_match_is_not_an_error(self):
        with patch.object(recognition, "recognize_audio", return_value={"matches": []}):
            self.assertEqual(self.client.post(self.path, content=self.audio, headers=self.headers).json(), {"matches": []})

    def test_bad_response_and_upstream_error_do_not_leak(self):
        for failure in [ValueError("audio contents"), TimeoutError("upstream detail")]:
            with patch.object(recognition, "recognize_audio", side_effect=failure):
                response = self.client.post(self.path, content=self.audio, headers=self.headers)
                self.assertEqual(response.status_code, 502)
                self.assertNotIn(str(failure), response.text)
                self.assertEqual(recognition._in_flight, 0)
        with patch.object(recognition, "recognize_audio", return_value={"track": {"title": "Wrong"}}):
            self.assertEqual(self.client.post(self.path, content=self.audio, headers=self.headers).status_code, 502)

    def test_recognition_budget_is_independent_and_bounded(self):
        with patch.object(recognition, "recognize_audio", return_value={"matches": []}) as upstream:
            start = len(auto_moods._recent)
            for _ in range(recognition.PER_IP_LIMIT):
                self.assertEqual(self.client.post(self.path, content=self.audio, headers=self.headers).status_code, 200)
            self.assertEqual(self.client.post(self.path, content=self.audio, headers=self.headers).status_code, 429)
            self.assertEqual(len(auto_moods._recent), start)
            self.assertEqual(upstream.await_count, recognition.PER_IP_LIMIT)

    def test_concurrency_gate_does_not_forward_when_busy(self):
        recognition._in_flight = recognition.MAX_IN_FLIGHT
        with patch.object(recognition, "recognize_audio") as upstream:
            self.assertEqual(self.client.post(self.path, content=self.audio, headers=self.headers).status_code, 429)
            upstream.assert_not_called()


if __name__ == "__main__":
    unittest.main()
