# Configure Spotify sign-in for SoulStream

1. In the [Spotify developer dashboard](https://developer.spotify.com/dashboard), open or create the SoulStream app and enable its Web API access.
2. Register `http://127.0.0.1/spotify/callback` for Android. The app binds a temporary loopback port; Spotify permits dynamic ports on registered loopback IPs. If deploying to the web, register the exact HTTPS web callback separately.
3. In GitHub → Settings → Secrets and variables → Actions → **Variables**, create `SOULSTREAM_SPOTIFY_CLIENT_ID` with the app’s public Client ID. A client secret or any Spotify session cookie is not needed.
4. Rebuild through the Android workflow. Check sign-in, cancellation, returning from the browser, and displaying profile/top artists on a phone. In Spotify Development Mode, check the app’s dashboard for tester access restrictions.

Without configuration, the app displays an availability message. It never asks listeners to supply a developer Client ID.
