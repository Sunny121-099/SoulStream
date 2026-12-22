"""Opt-in recorded-song recognition via ShazamIO (not humming recognition)."""

import asyncio
import os
from collections import deque
from time import monotonic

from fastapi import APIRouter, HTTPException, Request

router = APIRouter()
MAX_SAMPLE = 192 * 1024
# Independent budget: recognition traffic must not consume the Soul AI budget.
PER_IP_LIMIT = 4
MINUTE_LIMIT = 16
DAILY_LIMIT = 150
MAX_IN_FLIGHT = 2
_recent: deque[tuple[float, str]] = deque()
_daily: deque[float] = deque()
_in_flight = 0


def _sdk_available():
    try:
        from shazamio import HTTPClient, Shazam, SignatureError  # noqa: F401
        from aiohttp_retry import ExponentialRetry  # noqa: F401
    except (ImportError, OSError):
        return False
    return True


def _enabled():
    return os.environ.get("SOULSTREAM_SHAZAM_RECOGNITION") == "1" and _sdk_available()


@router.get("/v1/auto-moods/song-recognition")
def availability():
    # This indicates that the adapter is configured, not that an upstream match
    # is guaranteed. No audio is captured or sent by this check.
    return {"available": _enabled(), "provider": "shazamio"}


def _reserve(request):
    now = monotonic()
    host = request.client.host if request.client else ""
    while _recent and now - _recent[0][0] >= 60:
        _recent.popleft()
    while _daily and now - _daily[0] >= 86_400:
        _daily.popleft()
    if len(_daily) >= DAILY_LIMIT:
        wait = int(86_400 - (now - _daily[0])) + 1
        raise HTTPException(429, "Song recognition budget reached",
                            headers={"Retry-After": str(wait)})
    if (len(_recent) >= MINUTE_LIMIT
            or sum(ip == host for _, ip in _recent) >= PER_IP_LIMIT
            or _in_flight >= MAX_IN_FLIGHT):
        raise HTTPException(429, "Song recognition is busy",
                            headers={"Retry-After": "60"})
    _recent.append((now, host))
    _daily.append(now)


async def recognize_audio(audio: bytes) -> dict:
    # ShazamIO 0.9.0 decodes AAC/M4A and builds a 12-second fingerprint
    # locally; the unofficial upstream receives the derived fingerprint,
    # not the microphone clip itself. Never retry upstream rate limits.
    from aiohttp_retry import ExponentialRetry
    from shazamio import HTTPClient, RateLimited, Shazam, SignatureError

    try:
        async with HTTPClient(retry_options=ExponentialRetry(attempts=1)) as client:
            async with Shazam(http_client=client) as shazam:
                return await shazam.recognize(audio)
    except SignatureError:
        raise HTTPException(422, "Could not decode recording") from None
    except RateLimited:
        raise HTTPException(429, "Song recognition provider is busy",
                            headers={"Retry-After": "60"}) from None


def _match_metadata(answer):
    # Return only metadata needed to perform a normal SoulStream search.
    # Never forward upstream URLs, fingerprints, identifiers or raw responses.
    matches = answer.get("matches") if isinstance(answer, dict) else None
    if not isinstance(matches, list):
        raise ValueError("Invalid recognition response")
    if not matches:
        return []
    track = answer.get("track")
    if not isinstance(track, dict):
        raise ValueError("Missing track metadata")
    title, artist = track.get("title"), track.get("subtitle")
    if not isinstance(title, str) or not isinstance(artist, str):
        raise ValueError("Invalid track metadata")
    title = " ".join(title.split())[:160]
    artist = " ".join(artist.split())[:160]
    if not title:
        raise ValueError("Missing track title")
    return [{"title": title, "artist": artist}]


@router.post("/v1/auto-moods/song-recognition")
async def recognize_song(request: Request):
    global _in_flight
    if not _enabled():
        raise HTTPException(503, "Song recognition is unavailable")
    if request.headers.get("content-type") != "audio/mp4":
        raise HTTPException(415, "Expected an AAC recording")
    audio = bytearray()
    async for chunk in request.stream():
        if len(audio) + len(chunk) > MAX_SAMPLE:
            raise HTTPException(413, "Recording is too large")
        audio.extend(chunk)
    if len(audio) < 128 or audio[4:8] != b"ftyp":
        raise HTTPException(422, "Invalid recording")
    _reserve(request)
    _in_flight += 1
    try:
        # Bound request time and keep no clip files or payload logs.
        answer = await asyncio.wait_for(recognize_audio(bytes(audio)), timeout=12.0)
        return {"matches": _match_metadata(answer)}
    except HTTPException:
        raise
    except Exception:
        # Do not reveal upstream response bodies, audio, errors or credentials.
        raise HTTPException(502, "Song recognition is unavailable") from None
    finally:
        _in_flight -= 1
