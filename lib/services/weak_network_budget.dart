/// Bound a Home request so a slow shelf does not discard ready results.
Future<T> boundedHomePart<T>(
  Future<T> request,
  T fallback, {
  bool optional = false,
  Duration? budget,
}) async {
  try {
    return await request.timeout(budget ?? Duration(seconds: optional ? 4 : 7));
  } catch (_) {
    return fallback;
  }
}

/// Do not make speculative work compete with a stream still starting up.
bool hasNextTrackWarmupHeadroom({
  required Duration buffered,
  required Duration position,
  required bool buffering,
}) =>
    !buffering && buffered - position >= const Duration(seconds: 10);
