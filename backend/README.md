# SoulStream backend

## Auto Moods

Install dependencies with `python -m pip install -r requirements.txt` from this directory. Supply `GEMINI_API_KEY` using the host's secret manager. For development on Windows, run the following in PowerShell.

```powershell
$key = Read-Host 'Gemini API key' -AsSecureString
try {
    $env:GEMINI_API_KEY = [System.Net.NetworkCredential]::new('', $key).Password
    python -m uvicorn auto_moods:app --host 127.0.0.1 --port 8001 --no-proxy-headers --no-access-log --limit-concurrency 64
} finally {
    Remove-Item Env:GEMINI_API_KEY -ErrorAction SilentlyContinue
    $key.Dispose()
}
```

If a development key has already been saved under your Windows account, replace the `Read-Host` line with `$key = Get-Content -LiteralPath (Join-Path $env:LOCALAPPDATA 'SoulStream\auto-moods-gemini.dpapi') | ConvertTo-SecureString`.

Use `--dart-define=SOULSTREAM_AUTO_MOODS_URL=http://127.0.0.1:8001` for a local Flutter debug build. On Android, `adb reverse tcp:8001 tcp:8001` connects device loopback to the local server. For Flutter Web, set `SOULSTREAM_WEB_ORIGIN` on the server to the precise web origin, including the port for a local web build.

For production, serve **`auto_moods:app`** at a dedicated HTTPS origin. Set `SOULSTREAM_AUTO_MOODS_URL` to that origin in the Flutter build or GitHub Actions repository variables. The APK contains the URL. The server runtime gets the key. Supply a fresh, restricted key for production and set a Gemini project spending limit where supported. Run one worker for the in-process request budget. With a reverse proxy, forward client IPs only from a trusted proxy address and apply a provider-level rate limit for limits that survive restarts and scale across replicas. [Gemini API key guidance](https://aistudio.google.com/docs/api-key)

The server accepts bounded recommendation metadata or diagnostic counts, sends them to Gemini for the response, and keeps no request bodies. Auto Moods falls back to local ranking when the API is unavailable or its quota is reached.

Deploy the current `auto_moods:app` for Soul chat and Song, Activity, and Mood searches to use Gemini. Soul sends the typed request, optional broad listening context, and up to three recent messages in the open chat. YouTube Music supplies the playable results. The hosted service uses the `soulstream-render` branch and requires a manual deployment.

For Android **Identify playing song**, use the opt-in ShazamIO 0.9.0 adapter (MIT; its pinned shazamio-core 2.0.0 also contains GPL-3.0-or-later code, compatible with SoulStream GPL-3.0). It identifies a real recording, not humming or singing. It uses an unofficial Shazam service and can be unavailable or rate-limited. The microphone records for at most 12 seconds only after an explicit tap. **Match song** sends the bounded clip to the SoulStream HTTPS backend; ShazamIO creates a fingerprint on the backend and sends that fingerprint to the third-party service. The clip is not saved by this adapter or logged. It returns matched title and artist only; the app can then search YouTube Music.

For a staged Render deploy, apply the recognition adapter to the `soulstream-render` branch, install dependencies from requirements.txt (Python 3.10+), and manually deploy with `SOULSTREAM_SHAZAM_RECOGNITION=1` only when authorized and the upstream service terms are acceptable. Verify GET /v1/auto-moods/song-recognition before testing a real permitted song. Keep the flag unset for disabled/unavailable status and preserve existing recommendation endpoints. Independent recognition in-process limits require one worker; use provider-level limits for multiple replicas. Legacy ACRCloud endpoints, where present, remain available for older APKs but the new app does not call them.

Spotify browser sign-in accepts a Spotify Client ID through the `SOULSTREAM_SPOTIFY_CLIENT_ID` build flag or GitHub Actions repository variable. Add `http://127.0.0.1/spotify/callback` for Android. For Flutter Web, add the exact HTTPS app URL or an IP-loopback URL displayed on the sign-in screen. Spotify uses [PKCE](https://developer.spotify.com/documentation/web-api/tutorials/code-pkce-flow) and a registered [redirect URI](https://developer.spotify.com/documentation/web-api/concepts/redirect_uri).

For [Spotify Development Mode](https://developer.spotify.com/documentation/web-api/tutorials/february-2026-migration-guide), the app owner needs an active Premium subscription and listeners need access in the app dashboard.

Run backend tests from this directory with `python -m unittest -v`.

## Local YouTube Data API companion

Run `python -m uvicorn main:app --host 127.0.0.1 --port 8000 --no-proxy-headers` for local use. Enable YouTube Data API v3 in your Google Cloud project and set `YOUTUBE_API_KEY` for search. Playlist access uses a desktop OAuth client saved as `client_secrets.json` beside `main.py` and is limited to connections from the same machine. The project ignores both that file and the OAuth token. The public Auto Moods service has its own entry point.


### Soul chat conversation compatibility

The chat contract remains `reply` + `query` (the latter may be empty). The
client sends the latest request and at most three bounded prior turns **from
that conversation only**. A legacy client's empty `last_query` is normalized
to null; unrelated extra fields remain rejected. Conversational replies and
clarifications should not generate a catalog query. The client searches its
actual catalog only for a non-empty query or an explicit direct-search action.

This source change requires an separately authorized deployment of the tested
`auto_moods:app` code to the production service before the new conversational
prompt or provider error classification reaches installed apps. Client retry,
chat history and empty-query validation work with the existing endpoint. No
change to provider secrets, budgets, model, or hosting plan is required.
