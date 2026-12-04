# Spotify sign-in setup

SoulStream users sign in on Spotify's website. They never supply a Client ID or
share their Spotify password with SoulStream. Configure the app once:

1. Open your [Spotify developer dashboard](https://developer.spotify.com/dashboard)
   and select your SoulStream Spotify app.
2. In the app's settings, register this redirect URI exactly as written:
   `http://127.0.0.1/spotify/callback`. Leave the port out; Spotify allows a
   dynamically assigned port for an explicitly registered loopback address.
3. Copy the Spotify app's public **Client ID** into the GitHub Actions repository
   variable `SOULSTREAM_SPOTIFY_CLIENT_ID` (Settings → Secrets and variables →
   Actions → Variables). Do not copy the client secret. The next APK build picks
   up the variable. For a local build, pass
   `--dart-define=SOULSTREAM_SPOTIFY_CLIENT_ID=YOUR_CLIENT_ID`.
4. If the Spotify app is in Development Mode, the owner needs an active Spotify
   Premium subscription and can allow up to five users from the dashboard.
   A public APK does not remove these restrictions. See Spotify's
   [Developer Access update](https://developer.spotify.com/blog/2026-02-06-update-on-developer-access-and-platform-security).
5. On Android, open **Settings → Connect Spotify → Sign in with Spotify**.
   After granting consent, tap **Return to SoulStream**. Confirm that your
   profile/top artists load. Also check denial, retry, and disconnect.

Spotify's [redirect requirements](https://developer.spotify.com/documentation/web-api/concepts/redirect_uri)
and [PKCE flow](https://developer.spotify.com/documentation/web-api/tutorials/code-pkce-flow)
explain the redirect and token exchange. The Android return link only opens
SoulStream; it does not transport codes or tokens.
