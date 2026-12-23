import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'lyrics_service.dart';

/// Release gate: turn on only with the official Google Translate attribution
/// asset bundled in pubspec.yaml and the corresponding branding review.
const localLyricsTranslationReady = bool.fromEnvironment(
  'SOULSTREAM_LYRICS_LOCAL_TRANSLATION_READY',
);

enum LyricsMeaningStatus { idle, loading, ready, alreadyEnglish, unavailable }

typedef LocalLyricsTranslator = Future<Map<Object?, Object?>> Function(List<String> lines);

/// Original lyric lines stay indexed by their actual source text. The
/// translated display lines never change a LyricLine or its timestamps.
/// Only one song's results are active; stale results cannot cross tracks.
/// No remote translation service, keys, logs or persistent translation text.
class LyricsMeaningService extends ChangeNotifier {
  LyricsMeaningService({LocalLyricsTranslator? translate, VoidCallback? cancel,
      bool? supported})
      : _translate = translate ?? _translateNative,
        _cancel = cancel ?? _cancelNative,
        supported = supported ?? (localLyricsTranslationReady &&
            !kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  static final instance = LyricsMeaningService();
  static const _channel = MethodChannel('com.soulstream.app/lyrics_translation');
  final bool supported;
  final LocalLyricsTranslator _translate;
  final VoidCallback _cancel;
  LyricsResult? _result;
  LyricsMeaningStatus _status = LyricsMeaningStatus.idle;
  Map<String, String> _meanings = const {};
  int _revision = 0;
  bool _enabled = false;
  // Small in-memory cache only; cleared when the listener disables the feature.
  final _cache = <String, Map<String, String>>{};

  static Future<Map<Object?, Object?>> _translateNative(List<String> lines) async =>
      await _channel.invokeMapMethod<Object?, Object?>('translateLines',
          {'lines': lines}) ?? const {};

  static void _cancelNative() {
    unawaited(_channel.invokeMethod<void>('cancel').catchError((Object _) {}));
  }

  LyricsMeaningStatus statusFor(LyricsResult result) =>
      identical(_result, result) ? _status : LyricsMeaningStatus.idle;

  String? meaningFor(LyricsResult result, String original) =>
      identical(_result, result) ? _meanings[original.trim()] : null;

  void use(LyricsResult result, bool enabled) {
    if (identical(_result, result) && enabled == _enabled) return;
    final ticket = ++_revision;
    if (_status == LyricsMeaningStatus.loading) _cancel();
    _result = result;
    _enabled = enabled;
    _meanings = const {};
    _status = LyricsMeaningStatus.idle;
    if (!enabled) {
      _cache.clear();
      notifyListeners();
      return;
    }
    if (result.isEmpty) { notifyListeners(); return; }
    if (!supported) {
      _status = LyricsMeaningStatus.unavailable;
      notifyListeners();
      return;
    }
    final lines = <String>{
      for (final line in result.isSynced
          ? result.syncedLines.map((line) => line.text)
          : result.plainLyrics.split('\n'))
        if (line.trim().isNotEmpty) line.trim()
    }.toList(growable: false);
    if (lines.isEmpty || lines.length > 400 ||
        lines.any((line) => line.length > 512) ||
        lines.fold<int>(0, (count, line) => count + line.length) > 32000) {
      _status = LyricsMeaningStatus.unavailable;
      notifyListeners();
      return;
    }
    // Include all source lines in the exact key (not track titles or a
    // potentially colliding hash). Do not persist lyrics outside this process.
    final key = lines.join('\u0000');
    final cached = _cache[key];
    if (cached != null) {
      _meanings = cached;
      _status = LyricsMeaningStatus.ready;
      notifyListeners();
      return;
    }
    _status = LyricsMeaningStatus.loading;
    notifyListeners();
    unawaited(_load(ticket, key, lines));
  }

  Future<void> _load(int ticket, String key, List<String> lines) async {
    try {
      final response = await _translate(lines).timeout(const Duration(minutes: 3));
      if (ticket != _revision) return;
      if (response['status'] == 'alreadyEnglish') {
        _status = LyricsMeaningStatus.alreadyEnglish;
      } else {
        final translated = response['lines'];
        if (response['status'] != 'ok' || translated is! List ||
            translated.length != lines.length ||
            translated.any((line) => line is! String || line.trim().isEmpty)) {
          _status = LyricsMeaningStatus.unavailable;
        } else {
          final entries = <String, String>{
            for (int i = 0; i < lines.length; i++)
              if ((translated[i] as String).trim() != lines[i])
                lines[i]: (translated[i] as String).trim()
          };
          // Unchanged input is not a verified English meaning.
          if (entries.isEmpty) {
            _status = LyricsMeaningStatus.unavailable;
          } else {
            _meanings = Map.unmodifiable(entries);
            if (_cache.length >= 4) _cache.remove(_cache.keys.first);
            _cache[key] = _meanings;
            _status = LyricsMeaningStatus.ready;
          }
        }
      }
    } catch (_) {
      if (ticket != _revision) return;
      _cancel();
      _status = LyricsMeaningStatus.unavailable;
    }
    if (ticket == _revision) notifyListeners();
  }

  void invalidateTrack() {
    ++_revision;
    if (_status == LyricsMeaningStatus.loading) _cancel();
    _result = null;
    _meanings = const {};
    _status = LyricsMeaningStatus.idle;
    // Retain the bounded cache only while the option remains enabled.
    notifyListeners();
  }

  void retry(LyricsResult result) {
    if (!identical(_result, result) || !_enabled ||
        _status == LyricsMeaningStatus.loading) return;
    _result = null;
    use(result, true);
  }

  @override
  void dispose() {
    ++_revision;
    if (_status == LyricsMeaningStatus.loading) _cancel();
    _cache.clear();
    _meanings = const {};
    super.dispose();
  }
}
