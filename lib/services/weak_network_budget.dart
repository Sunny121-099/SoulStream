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

/// Preserve the already vetted reserve when the next page stalls. Do not
/// force a second fetch just to change the order under Data Saver.
Future<List<T>> radioPage<T>({
  required Future<List<T>> Function() load,
  required List<T> reserve,
  required bool dataSaver,
  required bool Function() isCurrent,
}) async {
  if (!isCurrent()) return const [];
  if (dataSaver && reserve.isNotEmpty) return reserve;
  final fresh = await boundedHomePart(
    Future.sync(load),
    <T>[],
    budget: Duration(milliseconds: reserve.isEmpty ? 3600 : 1200),
  );
  if (!isCurrent()) return const [];
  return [...fresh, ...reserve];
}
