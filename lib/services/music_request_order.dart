import 'dart:async';

/// Return the first source that the player has actually loaded.
Future<T?> loadPreferredAudio<T>({
  required Future<T?> Function() youtube,
  Future<T?> Function()? fallback,
  required bool Function() isCurrent,
}) async {
  if (!isCurrent()) return null;
  final primary = await youtube();
  if (!isCurrent() || primary != null || fallback == null) return primary;
  return fallback();
}

/// Suggestions can arrive first or last without blocking the song list.
void publishSongSearch<S, T>({
  required Future<S> Function() searchSongs,
  required Future<T> Function() searchSuggestions,
  required bool Function() isCurrent,
  required void Function(S) onSongs,
  required void Function(T) onSuggestions,
}) {
  unawaited(searchSongs().then((songs) {
    if (isCurrent()) onSongs(songs);
  }));
  unawaited(searchSuggestions().then((suggestions) {
    if (isCurrent()) onSuggestions(suggestions);
  }));
}


/// Retain only the latest exact query while it is in flight or very fresh.
/// Empty/error results are never reused, so a retry can try the network again.
class ExactSearchReuse<T> {
  ExactSearchReuse({DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  String? _query;
  Future<T>? _pending;
  DateTime? _completedAt;

  Future<T> load(String query, Future<T> Function() fetch,
      {required bool Function(T) reusable}) {
    final pending = _pending;
    final finished = _completedAt;
    if (_query == query &&
        pending != null &&
        (finished == null ||
            _now().difference(finished) < const Duration(seconds: 10))) {
      return pending;
    }
    final request = Future<T>.sync(fetch);
    _query = query;
    _pending = request;
    _completedAt = null;
    unawaited(request.then<void>((result) {
      if (!identical(_pending, request)) return;
      if (reusable(result)) {
        _completedAt = _now();
      } else {
        clear();
      }
    }, onError: (Object _, StackTrace __) {
      if (identical(_pending, request)) clear();
    }));
    return request;
  }

  void clear() {
    _query = null;
    _pending = null;
    _completedAt = null;
  }
}
