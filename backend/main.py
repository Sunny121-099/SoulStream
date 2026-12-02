import os
from pathlib import Path
from tempfile import NamedTemporaryFile
from typing import Optional

from fastapi import Depends, FastAPI, HTTPException
from fastapi import Request as WebRequest
from fastapi.middleware.cors import CORSMiddleware
from google.auth.transport.requests import Request
from google.oauth2.credentials import Credentials
from google_auth_oauthlib.flow import InstalledAppFlow
from googleapiclient.discovery import build
from pydantic import BaseModel

SCOPES = ["https://www.googleapis.com/auth/youtube.force-ssl"]
BASE_DIR = Path(__file__).resolve().parent
CLIENT_SECRETS_FILE = BASE_DIR / "client_secrets.json"
TOKEN_FILE = BASE_DIR / "token.json"

app = FastAPI(
    title="SoulStream Official YouTube API Backend",
    docs_url=None,
    redoc_url=None,
    openapi_url=None,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=[os.environ["SOULSTREAM_WEB_ORIGIN"]]
    if os.environ.get("SOULSTREAM_WEB_ORIGIN")
    else [],
    allow_methods=["GET", "POST"],
    allow_headers=["Content-Type"],
)


class CreatePlaylistRequest(BaseModel):
    title: str
    description: str = "Created with SoulStream"
    privacy_status: str = "private"


class AddToPlaylistRequest(BaseModel):
    playlist_id: str
    video_id: str


def _require_local_account(request: WebRequest):
    loopback = {"localhost", "127.0.0.1", "::1"}
    origin = request.headers.get("origin")
    if (
        request.client is None
        or request.client.host not in loopback
        or request.url.hostname not in loopback
        or request.headers.get("sec-fetch-site") == "cross-site"
        or origin not in (None, f"{request.url.scheme}://{request.url.netloc}")
    ):
        raise HTTPException(403, "YouTube account access requires a local connection")


def _save_token(creds: Credentials):
    with NamedTemporaryFile(
        mode="w", encoding="utf-8", dir=BASE_DIR, prefix=".oauth-token-", delete=False
    ) as temporary:
        path = Path(temporary.name)
        try:
            temporary.write(creds.to_json())
            temporary.close()
            path.replace(TOKEN_FILE)
        finally:
            temporary.close()
            path.unlink(missing_ok=True)


def _get_oauth_credentials() -> Credentials:
    creds: Optional[Credentials] = None
    if TOKEN_FILE.exists():
        creds = Credentials.from_authorized_user_file(str(TOKEN_FILE), SCOPES)

    if creds and creds.valid:
        return creds

    if creds and creds.expired and creds.refresh_token:
        creds.refresh(Request())
        _save_token(creds)
        return creds

    if not CLIENT_SECRETS_FILE.exists():
        raise HTTPException(
            status_code=503,
            detail=(
                "Missing backend/client_secrets.json. Download an OAuth Desktop Client JSON "
                "from Google Cloud Console (YouTube Data API v3) to enable playlist writes."
            ),
        )

    flow = InstalledAppFlow.from_client_secrets_file(str(CLIENT_SECRETS_FILE), SCOPES)
    creds = flow.run_local_server(port=0)
    _save_token(creds)
    return creds


def _get_read_client(request: WebRequest):
    api_key = os.environ.get("YOUTUBE_API_KEY", "").strip()
    if api_key:
        return build("youtube", "v3", developerKey=api_key)
    _require_local_account(request)
    return build("youtube", "v3", credentials=_get_oauth_credentials())


def _get_write_client():
    return build("youtube", "v3", credentials=_get_oauth_credentials())


@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/search/{query}")
def search_music(request: WebRequest, query: str, max_results: int = 20):
    try:
        youtube = _get_read_client(request)
        response = (
            youtube.search()
            .list(
                part="snippet",
                q=query,
                type="video",
                videoCategoryId="10",
                maxResults=min(max(max_results, 1), 25),
            )
            .execute()
        )
        items = []
        for entry in response.get("items", []):
            video_id = entry.get("id", {}).get("videoId", "")
            snippet = entry.get("snippet", {})
            thumbs = snippet.get("thumbnails", {})
            thumb_url = (
                thumbs.get("high", {}).get("url")
                or thumbs.get("medium", {}).get("url")
                or thumbs.get("default", {}).get("url")
                or ""
            )
            if video_id:
                items.append(
                    {
                        "video_id": video_id,
                        "title": snippet.get("title", "Untitled"),
                        "channel_title": snippet.get("channelTitle", "YouTube"),
                        "thumbnail_url": thumb_url,
                    }
                )
        return {"items": items}
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(502, "YouTube search is unavailable") from None


@app.get("/playlists", dependencies=[Depends(_require_local_account)])
def list_playlists():
    try:
        youtube = _get_write_client()
        response = (
            youtube.playlists()
            .list(part="snippet,contentDetails", mine=True, maxResults=25)
            .execute()
        )
        return {
            "items": [
                {
                    "id": p.get("id", ""),
                    "title": p.get("snippet", {}).get("title", ""),
                    "item_count": p.get("contentDetails", {}).get("itemCount", 0),
                }
                for p in response.get("items", [])
            ]
        }
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(502, "YouTube playlists are unavailable") from None


@app.post("/playlist/create", dependencies=[Depends(_require_local_account)])
def create_playlist(req: CreatePlaylistRequest):
    try:
        youtube = _get_write_client()
        response = (
            youtube.playlists()
            .insert(
                part="snippet,status",
                body={
                    "snippet": {
                        "title": req.title,
                        "description": req.description,
                    },
                    "status": {"privacyStatus": req.privacy_status},
                },
            )
            .execute()
        )
        return {"id": response.get("id", ""), "title": req.title}
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(502, "Could not create the YouTube playlist") from None


@app.post("/playlist/add", dependencies=[Depends(_require_local_account)])
def add_to_playlist(req: AddToPlaylistRequest):
    try:
        youtube = _get_write_client()
        response = (
            youtube.playlistItems()
            .insert(
                part="snippet",
                body={
                    "snippet": {
                        "playlistId": req.playlist_id,
                        "resourceId": {
                            "kind": "youtube#video",
                            "videoId": req.video_id,
                        },
                    }
                },
            )
            .execute()
        )
        return {"status": "success", "id": response.get("id", "")}
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(502, "Could not update the YouTube playlist") from None
