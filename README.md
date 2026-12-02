<div align="center">

<br/>

<img src="assets/soulstream_logo.svg" alt="SoulStream app icon" width="160" />

# SoulStream

### Liquid-Glass OLED Music Client for Android & Web

<br/>

[![Build APK](https://img.shields.io/github/actions/workflow/status/Sunny121-099/SoulStream/build.yml?branch=main&style=for-the-badge&label=Build&labelColor=0d1117)](https://github.com/Sunny121-099/SoulStream/actions/workflows/build.yml)
[![Latest Release](https://img.shields.io/github/v/release/Sunny121-099/SoulStream?include_prereleases&style=for-the-badge&labelColor=0d1117)](https://github.com/Sunny121-099/SoulStream/releases)
[![Flutter](https://img.shields.io/badge/Flutter-3.47+-02569B?style=for-the-badge&logo=flutter&labelColor=0d1117)](https://flutter.dev)
[![Platform](https://img.shields.io/badge/Android-SDK%2036-3DDC84?style=for-the-badge&logo=android&labelColor=0d1117)](https://github.com/Sunny121-099/SoulStream/actions/workflows/build.yml)

<br/>

[**Features**](#features) · [**Download**](#download) · [**Development**](#development) · [**Web Preview**](https://sunny121-099.github.io/SoulStream/) · [**Disclaimer**](#disclaimer)

</div>

> [!IMPORTANT]
> **SoulStream** is an independent open-source Flutter client. It is not affiliated with, endorsed by, or connected to YouTube or Google LLC in any way.

---

<div align="center">

<h1><a id="features"></a>Features</h1>

<table>
  <tr>
    <td width="50%" valign="top">

#### Discovery & Streaming
- **YouTube Music Shelves** — personalized `Listen again`, `Trending for you`, `Forgotten favorites`, `Song mixes`, and `Quick picks` shelves.
- **Live Search & Quick Replay** — instant query suggestions and live song results as you type, plus a persistent top-10 **Played from Search** list for one-tap replay.
- **Explore Moods & Regional Genres** — curated mood tiles and Indian regional language playlists.
- **Auto Song Mix Queue** — automatically builds an **Up Next** song mix when you start any track.

#### Accounts & Sync
- **In-App YouTube Music Sign-In** — sign in inside the embedded WebView flow without extra OAuth project setup.
- **Two-Way Library Sync** — syncs your **Liked** songs and **Playlists** between SoulStream and your YouTube Music account.
- **ListenBrainz Scrobbling** — optional user-token listen submission right from **Library**.
- **Offline Fallbacks** — bundled **Offline Vibe Pack** (`assets/audio/`) plus offline file saving for permitted non-YouTube HTTPS audio URLs.

    </td>
    <td width="50%" valign="top">

#### Design & Motion
- **OLED × Liquid Glass UI** — pitch-black `#000000` canvas with a frosted icon-only navigation capsule and floating pill mini-player.
- **Full-Bleed Edge-to-Edge Player** — full-bleed cover art fading seamlessly into artwork-extracted palette gradients, with swipe-down-to-close gesture support.
- **120Hz High-Refresh Motion** — requests the highest native display refresh rate on supported Android devices with smooth spring animations.
- **Adjustable Haptic Engine** — customizable vibration strength (`Off`, `Soft`, `Sweet`, `Strong`) with live tap-to-preview, tab taps, and sweet heart/transport pulses.

#### Lyrics & Playback Controls
- **Word-Synced Lyrics** — live line and syllable/word highlighting powered by **LyricsPlus** with **LRCLIB** fallback.
- **Background Playback** — foreground `audio_service` notification and lockscreen transport controls.
- **Playback Tweaks** — `0.5×–2.0×` speed, `0–8s` crossfade, skip silence, Data Saver, sleep timer / stop-after-track, and Android system equalizer integration.
- **Track Info Sheet** — inspect audio codec, bitrate, source transport, and lyric sync mode directly from the player.

    </td>
  </tr>
</table>

</div>

---

<div align="center">

<h1><a id="download"></a>Download</h1>

Grab the latest Android APK from [**GitHub Releases**](https://github.com/Sunny121-099/SoulStream/releases) or download the latest CI build artifact (`SoulStream-Android`) from [**GitHub Actions**](https://github.com/Sunny121-099/SoulStream/actions/workflows/build.yml).

<br/>

[![Download Android APK](https://img.shields.io/badge/Download_APK-GitHub_Releases-161B22?style=for-the-badge&logo=android&logoColor=3DDC84)](https://github.com/Sunny121-099/SoulStream/releases)
[![Latest CI Build](https://img.shields.io/badge/Latest_Artifact-GitHub_Actions-161B22?style=for-the-badge&logo=githubactions&logoColor=2088FF)](https://github.com/Sunny121-099/SoulStream/actions/workflows/build.yml)

<sub>Enable <i>Install unknown apps</i> when sideloading the APK on Android.</sub>

</div>

---

<h2><a id="development"></a>Local Development & Structure</h2>

### Optional lossless audio

YouTube Music supplies search and recommendations. In **Settings → Audio Sources**, enter the server URL for the [SpotiFLAC multi-source add-on](https://github.com/Pavan-Kotian/bitchord-spotiflac-addon) and, optionally, a separate [TIDAL HiFi API](https://github.com/binimum/hifi-api) server. Follow each tool's setup instructions and use accounts and content you are authorized to access. SoulStream ships with both server fields empty. Configured servers receive the song title and artist when looking for a match. For the web preview, the server and media host must allow the browser request. Localhost HTTP is supported for development.

**High** streaming tries Qobuz and TIDAL via the add-on, then the separate TIDAL endpoint, then YouTube Music. **Low** streaming chooses a lower available YouTube Music bitrate. New streaming choices apply the next time a track loads. The player's **Track info** shows the source and any quality details it reports.

On Android, open a track’s three-dot menu in search or a playlist, or tap **Download** in Now Playing. **High** prefers FLAC, ALAC, or WAV when a configured source offers that format. **Low** prefers smaller audio files. If no configured source can supply an in-app download, SoulStream tries a direct YouTube Music audio format at the selected quality. Downloads appear in **Library → Downloads**. The web preview supports streaming.

```bash
git clone https://github.com/Sunny121-099/SoulStream.git
cd SoulStream
flutter pub get
flutter test
flutter run
```

```text
SoulStream/
├── assets/
│   ├── audio/                           # Bundled Offline Vibe Pack (.wav)
│   └── soulstream_logo.svg              # Vector app emblem
├── android/app/src/main/kotlin/...      # MediaStore audio, Equalizer, 120Hz & cookie bridge
├── lib/
│   ├── app.dart                         # OLED theme, floating glass dock & root navigation
│   ├── main.dart                        # AudioService & app startup initialization
│   ├── models/                          # Song, UserPlaylist & weather models
│   ├── screens/                         # Home, Explore, Library, Account, Search, Player & WebView Sign-In
│   ├── services/                        # PlayerManager, YouTube catalog/sync, Lyrics, Haptics & Downloads
│   └── widgets/                         # MiniPlayer pill, SweetHeartButton, TrackSlider & SongTile
├── docs/                                # Companion GitHub Pages site
└── test/                                # Unit & widget tests
```

---

<div align="center">

<h1><a id="disclaimer"></a>Disclaimer</h1>

SoulStream is an independent third-party Flutter audio client created for personal and educational use.

* **No Media Hosting:** SoulStream does not host, upload, or distribute copyrighted audio files. It streams or reads from user-selected local files, open APIs, and user-authenticated web sessions.
* **User Responsibility:** You are responsible for ensuring your usage complies with local copyright laws and the terms of any connected third-party services.

</div>

---

<div align="center">

<h3>License</h3>

Distributed under the **MIT License**.

</div>
