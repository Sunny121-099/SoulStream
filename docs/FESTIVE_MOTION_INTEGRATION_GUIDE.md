# SoulStream — Festive Winter → New Year Motion & Lyric Prototypes Integration Guide

**Baseline:** `craftedbysunny/SoulStream` official `v1.0.327` (`c22e3396a509215cf74840756b8d22985cc91e1c`)  
**Branch:** `demo/festive-winter-kinetic-lyrics` (isolated; `main` and official APK untouched)

---

## 1. File Locations & Architecture

All animation components are isolated under `lib/festive_motion/` with zero edits to production screens, lyric providers, calendar logic, recommendations, settings, or release workflows:

| File | Responsibility |
| --- | --- |
| `lib/festive_motion/festive_scene_config.dart` | `FestiveWeatherVisualState`, `FestiveQualityTier`, `FestiveSeasonState` (normalized seasonal morph & fade parameters + presets), `FestivePalette` |
| `lib/festive_motion/winter_particle_engine.dart` | Single shared deterministic `WinterParticleEngine` (3-layer snow, independent stars, confetti, fireworks, lifecycle/offscreen pause, paint telemetry) |
| `lib/festive_motion/festive_atmosphere_host.dart` | `FestiveAtmosphereHost` (one continuity-preserving host across all tabs/players), `FestiveAtmosphereScope`, `SnowSettledSurface` |
| `lib/festive_motion/winter_hero_scene.dart` | `WinterHeroScene` (`CustomPainter` for swaying snow-covered Christmas tree, twinkling fairy lights & star, 3D-shaded snowman + wind-rippling scarf, aurora, stars, fireworks, static reduced-motion variant) |
| `lib/festive_motion/festive_music_shelves.dart` | Pure visual `FestiveSpecialChip` and `FestiveSpecialShelf` components for temporary Home "Christmas Special" / "New Year Special" shelves |
| `lib/festive_motion/lyric_motion_prototypes.dart` | Standalone `KineticLyricsView` and `CinematicFlowLyricsView` prototypes + `TimedLyricLine` / `TimedLyricWord` models |
| `lib/festive_motion/festive_motion_demo_app.dart` | Runnable standalone showcase (`flutter run -t lib/festive_motion/festive_motion_demo_app.dart`) |
| `test/festive_motion/festive_motion_test.dart` | Unit & widget tests covering bounds, determinism, quality tiers, tab continuity, touch pass-through, reduced motion, line-only fallback, and seek/replay |

---

## 2. Component APIs & Parameter Defaults

### `FestiveSeasonState`
- `celebrationMorph` (`double`, default `0.0`): `0.0` = full Christmas (through Dec 25), `0.0 → 1.0` = continuous Dec 26–Jan 1 morph, `1.0` = full New Year celebration (Jan 1).
- `fadeOutToNormal` (`double`, default `0.0`): `0.0` = full festive presence, `0.0 → 1.0` = gradual fade back to ordinary SoulStream (Jan 2–4).
- `intensity` (`double`, default `1.0`): global visual intensity (`0.0..1.0`).
- `motionScale` (`double`, default `1.0`): motion speed/amplitude multiplier.
- `reducedMotion` (`bool`, default `false`): static high-craft fallback (also auto-honors `MediaQuery.disableAnimationsOf(context)`).
- `weather` (`FestiveWeatherVisualState`, default `deepBlueNight`): `warmSunnyDay | cloudyColdDay | goldenSunset | deepBlueNight`.
- `quality` (`FestiveQualityTier`, default `high`): `low` (48 flakes / 24 confetti / no blur), `medium` (96 / 48), `high` (148 / 68).

### `FestiveAtmosphereHost`
Wrap the root navigation shell (containing `Home`, `Soul`, `Search`, `Library`, `Downloads`, `MiniPlayer`, and `ExpandablePlayer`) **once** so snowfall stays continuous when navigating tabs:
```dart
FestiveAtmosphereHost(
  state: seasonState, // computed by integration agent from local date + weather
  child: appShell,
)
```
- Uses `IgnorePointer` + `ExcludeSemantics` + `RepaintBoundary` so touches, scroll gestures, and accessibility trees are never obstructed.
- Automatically pauses its `Ticker` when backgrounded (`WidgetsBindingObserver`) or when `TickerMode.of(context) == false`.

### `SnowSettledSurface`
Wrap artwork cards, `HomeLakeSection` tiles, `MiniPlayer` pill (`borderRadius: 999`), or `PlayerCover` (`borderRadius: 24`):
```dart
SnowSettledSurface(
  borderRadius: 16,
  seed: cardId.hashCode,
  child: cardWidget,
)
```

### Mapping Existing SoulStream `LyricLine` → Standalone Prototypes
Without modifying `lib/services/lyrics_service.dart` or `lib/widgets/timed_lyric_text.dart`:
```dart
TimedLyricLine toMotionLine(LyricLine line, Duration? nextLineStart) =>
    TimedLyricLine(
      text: line.text,
      start: line.timestamp,
      end: nextLineStart,
      words: [
        for (var i = 0; i < line.words.length; i++)
          TimedLyricWord(
            text: line.words[i].text,
            start: line.words[i].timestamp,
            end: i + 1 < line.words.length ? line.words[i + 1].timestamp : nextLineStart,
          ),
      ],
    );
```

### Mapping Local Calendar Date (Integration Agent)
- **Dec 1 – Dec 25:** `celebrationMorph = 0.0`, `fadeOutToNormal = 0.0`
- **Dec 26 – Jan 1:** `celebrationMorph = ((dayProgress) / 7.0).clamp(0.0, 1.0)`, `fadeOutToNormal = 0.0`
- **Jan 2 – Jan 4:** `celebrationMorph = 1.0`, `fadeOutToNormal = ((daysAfterJan1) / 3.0).clamp(0.0, 1.0)`
- **Other dates:** `FestiveSeasonState.ordinarySoulStream` (zero ticker ticks, zero paint cost).

---

## 3. Performance & Verification Notes
- **Architecture:** Single `WinterParticleEngine` with `CustomPainter` + `RepaintBoundary` (never one `AnimationController` per card, never heavyweight looping video per surface).
- **Host-rendered demo telemetry:** All 4 reference motion clips (`540x960 @ 30fps`, full multi-pass Cairo + Gaussian bloom + DOF bokeh) rendered in `39.7–49.4 ms/frame` on CPU in the Linux sandbox.
- **Unverified device performance:** Real on-device Flutter/Impeller frame times on lower-end Android hardware (e.g., Samsung Galaxy A-series) and `flutter test` execution were **not** measured on a physical Android device in this environment (the sandbox VM does not have Flutter SDK or an Android device attached). The integration agent should run `flutter test test/festive_motion/festive_motion_test.dart` and profile `WinterParticleEngine.avgPaintMicros` on target Android devices across `FestiveQualityTier.low/medium/high`.
- **Attribution:** 100% original procedural vector artwork and typography; no third-party copyrighted assets or brand replications.
