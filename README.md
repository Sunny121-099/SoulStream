# SoulStream

SoulStream is a Flutter music companion app. This modified development branch adds YouTube extraction integration (modified 1 December 2026).

## License

SoulStream is distributed under the **GNU General Public License v3.0**. See [LICENSE](LICENSE).

## YouTube playback and extraction

The YouTube screen retains the official YouTube IFrame player as the user-facing compatibility fallback. The extraction work is being developed on the `feature/youtube-extraction-engines` branch and includes:

- `youtube_explode_dart` with its Deno EJS challenge solver (Deno must be available in the runtime).
- NewPipeExtractor on Android.
- InnerTubeX / YouTubeCipherService on Android.

YouTube's private endpoints and player scripts can change without notice. Extraction can fail for particular videos, clients, regions, or accounts. Do not treat extracted media URLs as permanent; they are short-lived and should not be logged or persisted. Use the official IFrame player when an extractor cannot resolve a stream.

## Local development

```bash
flutter pub get
flutter run
```

## Third-party licensing

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for dependency licenses and attribution.
