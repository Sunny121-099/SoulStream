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
