# SoulStream Official YouTube Data API v3 Backend

This companion FastAPI service uses Google's **official YouTube Data API v3** (`google-api-python-client` + Google OAuth 2.0) to search music videos, list playlists, create playlists, and add songs to your YouTube playlists.

## Setup

1. Create a project in [Google Cloud Console](https://console.cloud.google.com/) and enable **YouTube Data API v3**.
2. Choose one or both auth methods:
   - **For search only (`YOUTUBE_API_KEY`):** Create an API key and set `$env:YOUTUBE_API_KEY="AIza..."` before running `uvicorn`.
   - **For creating/editing playlists (OAuth 2.0):** Create an **OAuth client ID (Desktop app)**, download the JSON, and save it as `backend/client_secrets.json`.
3. Install dependencies and run:
   ```powershell
   cd backend
   pip install -r requirements.txt
   uvicorn main:app --host 0.0.0.0 --port 8000
   ```
4. In the SoulStream app's **YouTube** tab, tap the **Settings / Key** icon and set your backend URL (e.g. `http://192.168.1.10:8000` on the same Wi-Fi, or `http://10.0.2.2:8000` on an Android emulator) or use an on-device **YouTube Data API v3** key directly with no server.
