# Animated cover catalog

These three animated WebP samples were created specifically for SoulStream using
original procedural artwork (gradient skies, geometric silhouettes, rain and
clouds). They contain no audio stream, third-party artwork, photos, logos or
external footage. The samples are provided for use and redistribution with this
project.

| File | Bundled recording ID | Dimensions | Loop duration |
| --- | --- | --- | --- |
| sunny_horizon.webp | offline_sunny_horizon | 320 × 320 | 3.6 s |
| rainy_window.webp | offline_rainy_window | 320 × 320 | 3.6 s |
| cloud_drift.webp | offline_cloud_drift | 320 × 320 | 3.6 s |

The allowlist is in `lib/services/animated_cover_catalog.dart`. Keep future
entries limited to local, silent motion art that SoulStream has permission to
use. Document provenance here and scope IDs to the music provider; prefer
recording IDs over album IDs, and use complete metadata only for unique matches.
Do not add remote search, scraping or automatic third-party clip downloads.

In Settings → Appearance, enable Animated Cover Art, then open an eligible
Offline Vibe Pack track in Now Playing. It works with either cover layout.
Unmatched tracks, reduced motion, hidden/backgrounded player and failed artwork
loads use the existing still artwork instead. Mini-player and lyric/queue
thumbnails remain static.
