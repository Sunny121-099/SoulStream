<div align="center">

<br/>

<img src="assets/soulstream_logo.svg" alt="SoulStream app icon" width="160" />

# SoulStream

### Music discovery shaped by how you listen
- **Persistent Playback Memory** — remembers your last played track and playback position across sessions.
- **Enhanced Mini-Player & Slider** — sleek shadow lighting and layered mountain wave ribbons for precise scrubbing.

<br/>

[![Build APK](https://img.shields.io/github/actions/workflow/status/Sunny121-099/SoulStream/build.yml?branch=main&style=for-the-badge&label=Build&labelColor=0d1117)](https://github.com/Sunny121-099/SoulStream/actions/workflows/build.yml)
[![Latest Release](https://img.shields.io/github/v/release/Sunny121-099/SoulStream?include_prereleases&style=for-the-badge&labelColor=0d1117)](https://github.com/Sunny121-099/SoulStream/releases)
[![Flutter](https://img.shields.io/badge/Flutter-3.47+-02569B?style=for-the-badge&logo=flutter&labelColor=0d1117)](https://flutter.dev)
[![Platform](https://img.shields.io/badge/Android-SDK%2036-3DDC84?style=for-the-badge&logo=android&labelColor=0d1117)](https://github.com/Sunny121-099/SoulStream/actions/workflows/build.yml)

<br/>

[**The listening experience**](#the-listening-experience) · [**Features**](#features) · [**Download**](#download) · [**Development**](#development) · [**Web Preview**](https://sunny121-099.github.io/SoulStream/)

</div>

> [!IMPORTANT]
> **SoulStream** is an independent open-source Flutter client. It is not affiliated with, endorsed by, or connected to YouTube or Google LLC in any way.

---

## The listening experience

I built SoulStream to make music discovery feel personal. The app starts with what you already enjoy. When you connect YouTube Music, SoulStream can use recent listening history to find artists you return to. Plays and favorites in SoulStream can also inform recommendations.

Turn on **Auto Moods** on Home or in Account to let the time of day and your audio output shape the order of those picks. **Include weather** adds local conditions and approximate elevation. If you're spending time in the hills, SoulStream can favor acoustic or folk tracks from artists you already enjoy. Weather and terrain use approximate location through [Open-Meteo](https://open-meteo.com/).

When an Auto Moods server is configured, it sends Gemini a short list of candidate tracks, preferred artists and broad listening context. Location coordinates and account tokens stay out of this request. SoulStream validates the ranking against the YouTube Music candidates and falls back to local ranking when the server is unavailable. Turning Auto Moods off stops ranking and location lookups. [Backend setup](backend/README.md)

**Review an issue report** shows playback, download and Home failure counts for the current app session. You can ask Gemini to summarize the counts, review the result and open a prefilled GitHub issue for submission.

---

<div align="center">

<h1><a id="features"></a>Features</h1>

<table>
  <tr>
    <td width="50%" valign="top">

#### Discovery & Streaming
- **YouTube Music Shelves** — personalized `Listen again`, `Trending for you`, `Forgotten favorites`, `Song mixes`, and `Quick picks` shelves.
- **Live Search, Voice & Humming Search** — instant query suggestions and live song results as you type with auto-focus keyboard popup, plus built-in microphone & humming audio recording search.
- **Explore Moods & Regional Genres** — curated mood tiles and Indian regional language playlists.
- **Auto Song Mix Queue** — automatically builds an **Up Next** song mix when you start any track.

#### Accounts & Sync
- **In-App YouTube Music Sign-In** — sign in inside the embedded WebView flow without extra OAuth project setup.
- **Spotify Integration** — full Spotify account connect & authorization with playlist browsing and track import.
- **Two-Way Library Sync** — syncs your **Liked** songs and **Playlists** between SoulStream and your YouTube Music account.
- **ListenBrainz Scrobbling** — optional user-token listen submission right from **Library**.
- **Offline Downloads** — save available tracks on Android and play them from **Library → Downloads**.
- **In-App Auto Updater** — direct GitHub releases update checker with background download manager and progress tracking.

    </td>
    <td width="50%" valign="top">

#### Design & Motion
- **OLED × Liquid Glass UI** — pitch-black `#000000` canvas with a frosted icon-only navigation capsule, clean greeting header (soul logo streamlined), and floating pill mini-player.
- **Iconic Soul Headphones Emblem** — custom reactive vector mascot logo (`soulstream_logo.dart` & SVG) with dynamic expressions (`listening`, `gathering`, `excited`, `rainy`, `sunny`, `cold`).
- **Smooth 3D Tab Deck & Swipe Navigation** — fluid horizontal swipe gestures across bottom tabs with 3D multi-plane dimensional portal peek transitions.
- **Full-Bleed Edge-to-Edge Player** — full-bleed cover art fading seamlessly into artwork-extracted palette gradients, with swipe-down-to-close gesture support.
- **120Hz High-Refresh Motion** — requests the highest native display refresh rate on supported Android devices with smooth spring animations.
- **Adjustable Haptic Engine** — customizable vibration strength (`Off`, `Soft`, `Sweet`, `Strong`) with live tap-to-preview, tab taps, and sweet heart/transport pulses.
- **Customizable App Icons** — choose between 4 tactile-matte app icon themes (`Obsidian Coral`, `Obsidian Amber`, `Obsidian Mint`, `Bold Coral`) in **Account / Settings** under **APP ICON**, dynamically updating both the in-app logo and the Android home-screen launcher icon.
- 
#### Lyrics & Playback Controls
- **Audio Quality Selector** — quick streaming bitrate adjustment directly in Now Playing (`Low <120kbps`, `High 120kbps`, `Lossless`).
- **Comprehensive Track Info** — detailed music metadata sheet displaying artists, album, source transport, audio codec, bitrate, sample rate, track ID, playback speed, crossfade, and lyric sync status.
- **Word-Synced Lyrics** — live line and syllable/word highlighting powered by **LyricsPlus** with **LRCLIB** fallback.
- **Background Playback** — foreground `audio_service` notification and lockscreen transport controls.
- **Playback Tweaks** — `0.5×–2.0×` speed, `0–8s` crossfade, skip silence, Data Saver, sleep timer / stop-after-track, and Android system equalizer integration.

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

On Android, open a track’s three-dot menu in search or a playlist, or tap **Download** in Now Playing. **High** prefers FLAC, ALAC, or WAV when a configured source offers that format. **Low** prefers smaller audio files. SoulStream can also save directly available YouTube Music audio or the AAC audio from a complete, unencrypted playlist when a direct file is unavailable. Find your tracks and cover art in **Library → Downloads** or **My Files → Downloads → SoulStream** on Android 10 and later. In Library, tap **Share** to share the audio with its available cover art and details. The web preview supports streaming.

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
