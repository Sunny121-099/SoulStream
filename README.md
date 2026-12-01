<div align="center">

# 🎧 SoulStream
### *Your Weather-Adaptive Music Companion*

[![Build & Release APK](https://github.com/Sunny121-099/SoulStream/actions/workflows/build.yml/badge.svg)](https://github.com/Sunny121-099/SoulStream/actions/workflows/build.yml)
[![Latest Release](https://img.shields.io/github/v/release/Sunny121-099/SoulStream?include_prereleases&style=flat-square&color=6366f1)](https://github.com/Sunny121-099/SoulStream/releases/latest)
[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-blue.svg?style=flat-square)](https://www.gnu.org/licenses/gpl-3.0.html)
[![Flutter](https://img.shields.io/badge/Flutter-3.24+-02569B?style=flat-square&logo=flutter)](https://flutter.dev)

[Explore Features](#-features) • [Weather-to-Mood Engine](#-weather-to-mood-mapping-engine) • [Live Website](https://sunny121-099.github.io/SoulStream/) • [Download APK](https://github.com/Sunny121-099/SoulStream/releases/latest)

</div>

---

## ✨ Overview

**SoulStream** is an intelligent Flutter application that bridges the gap between your physical environment and your musical soul. By dynamically detecting real-time weather conditions and time of day, SoulStream curates and transitions your playlist to match the atmospheric vibe — turning stormy downpours into cozy lofi beats and sunny mornings into high-energy anthems, with a built-in **Offline Vibe Pack** that plays even without an internet connection.

---

## 🌟 Features

- 🌤️ **Weather + Time-of-Day Engine**: Combines live Open-Meteo weather data and your local time of day into curated musical moods.
- ⚡ **Built-In Offline Vibe Pack**: 6 bundled ambient mood tracks (`assets/audio/`) so SoulStream plays right away with zero external API keys.
- 🎵 **Audio Player & Queue Controls**: Full-screen player and persistent mini-player with seek bar, repeat-track toggle, and next/previous queue navigation.
- ❤️ **Favorites & Library**: Bookmark tracks persistently via `SharedPreferences`.
- ⏱️ **Daily Listening Timer**: Tracks active daily listening time right on the Discover screen.
- 🌐 **Companion Website**: Interactive browser preview & download site in [`docs/`](docs/) ready for GitHub Pages.
- 🚀 **Automated CI/CD**: GitHub Actions workflows that run `flutter analyze`, `flutter test`, build & release APKs, and deploy the website.

---

## 🌤️ Weather-to-Mood Mapping Engine

| Weather Condition | Atmospheric Vibe | Curated Genre / Mood | Primary Vibe / Tempo |
| :--- | :--- | :--- | :--- |
| ☀️ **Sunny / Clear** | Bright, Warm, Energetic | Upbeat Pop, Indie Dance | High Energy, 120-130 BPM |
| 🌧️ **Rainy / Drizzle** | Cozy, Melancholic, Reflective | Lofi Hip Hop, Acoustic, Ambient | Relaxed, 70-90 BPM |
| 🌩️ **Thunderstorm** | Dramatic, Intense, Electric | Synthwave, Dark Ambient, Cinematic | Moody, Dynamic |
| ☁️ **Cloudy / Overcast** | Calm, Mellow, Thoughtful | Indie Folk, Soft Jazz, Chillwave | Mid Tempo, 95-110 BPM |
| ❄️ **Snow / Frosty** | Crisp, Serene, Peaceful | Classical Piano, Neo-Classical, Chill | Slow & Peaceful, 60-80 BPM |

---

## 🏛️ Architecture

SoulStream follows a clean, modular architecture separating UI screens, core domain services, data models, and reusable components:

```text
SoulStream/
├── assets/audio/              # Bundled Offline Vibe Pack (.wav tracks)
├── docs/                      # Companion website & browser preview (GitHub Pages)
├── lib/
│   ├── app.dart               # App root, theme & navigation shell
│   ├── main.dart              # Application entry point
│   ├── models/                # Domain data structures
│   │   ├── song.dart          # Song / Track model (remote & asset)
│   │   └── weather_mood.dart  # Weather + time-of-day mood engine
│   ├── screens/               # Application view screens
│   │   ├── favorites_screen.dart
│   │   ├── home_screen.dart
│   │   └── player_screen.dart
│   ├── services/              # Business logic & integrations
│   │   ├── music_service.dart
│   │   ├── player_manager.dart
│   │   ├── usage_tracker.dart
│   │   └── weather_service.dart
│   └── widgets/               # Reusable UI components
│       ├── mini_player.dart
│       └── song_tile.dart
└── test/                      # Unit tests
```

---

## 📥 Download & Install

Grab the latest Android APK directly from GitHub Releases:

<div align="center">

[📥 **Download SoulStream Latest APK**](https://github.com/Sunny121-099/SoulStream/releases/latest)

</div>

---

## 🛠️ Local Development

1. **Clone the repository**:
   ```bash
   git clone https://github.com/Sunny121-099/SoulStream.git
   cd SoulStream
   ```
2. **Install dependencies**:
   ```bash
   flutter pub get
   ```
3. **Run on device/emulator**:
   ```bash
   flutter run
   ```

---

## ▶️ YouTube extraction engines

The development branch adds three fallback extraction engines for audio-only playback:

- youtube_explode_dart with its Deno EJS challenge solver when a Deno runtime is available.
- NewPipeExtractor on Android.
- InnerTubeX / YouTubeCipherService on Android.

The official YouTube IFrame player remains available as the compatibility fallback. Extracted stream URLs are temporary and must not be stored or logged. YouTube private APIs and player scripts can change without notice. The Deno solver is optional at runtime; standard Flutter Android builds do not bundle a Deno executable.

This branch contains modifications dated 1 December 2026.

## 📄 License

SoulStream is distributed under the GNU General Public License v3.0. See LICENSE for the full text. Third-party dependency licenses and attribution are listed in THIRD_PARTY_NOTICES.md.
