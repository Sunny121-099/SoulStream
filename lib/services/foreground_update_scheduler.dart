import 'dart:async';

enum ForegroundUpdateOutcome {
  /// A verified check finished, or the previously verified prompt was shown.
  settled,
  /// A transient or unverifiable result; do not treat it as up-to-date.
  retry,
  /// Foreground UI is busy, or there is an existing update dialog.
  waitingForUi,
}

/// Runs an isolated, serialized update check only while the app is active.
/// A check already in flight may finish while paused, but must not present UI;
/// its attempt callback is responsible for rechecking the foreground state.
class ForegroundUpdateScheduler {
  ForegroundUpdateScheduler({
    required this.attempt,
    required this.enabled,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now, _zone = Zone.current;

  final Future<ForegroundUpdateOutcome> Function() attempt;
  final bool enabled;
  final DateTime Function() _now;
  final Zone _zone;

  static const startupDelay = Duration(seconds: 3);
  static const idleInterval = Duration(hours: 12);
  static const busyInterval = Duration(seconds: 5);
  static const _retrySeconds = [5, 10, 20, 40, 80, 160, 300];

  Timer? _timer;
  DateTime? _due;
  bool _foreground = false;
  bool _running = false;
  bool _disposed = false;
  bool _waitingForUi = false;
  int _failures = 0;

  bool get isForeground => enabled && _foreground && !_disposed;

  void resume() {
    if (!enabled || _disposed || _foreground) return;
    _foreground = true;
    _due ??= _now().add(startupDelay);
    _schedule();
  }

  void pause() {
    _foreground = false;
    _timer?.cancel();
    _timer = null;
  }

  /// A route transition can make a deferred prompt presentable immediately.
  /// Do not interrupt the backoff for failed network requests.
  void nudgeIfWaitingForUi() {
    if (!isForeground || !_waitingForUi || _running) return;
    _waitingForUi = false;
    _due = _now();
    _schedule();
  }

  void _schedule() {
    if (!isForeground || _running) return;
    _timer?.cancel();
    final delay = (_due ?? _now()).difference(_now());
    _timer = _zone.run(() => Timer(
      delay.isNegative ? Duration.zero : delay, _run,
    ));
  }

  Future<void> _run() async {
    _timer = null;
    if (!isForeground || _running) return;
    _running = true;
    ForegroundUpdateOutcome outcome;
    try {
      outcome = await attempt();
    } catch (_) {
      outcome = ForegroundUpdateOutcome.retry;
    } finally {
      _running = false;
    }
    if (_disposed) return;
    _waitingForUi = outcome == ForegroundUpdateOutcome.waitingForUi;
    late final Duration delay;
    switch (outcome) {
      case ForegroundUpdateOutcome.settled:
        _failures = 0;
        delay = idleInterval;
      case ForegroundUpdateOutcome.retry:
        final index = _failures < _retrySeconds.length
            ? _failures : _retrySeconds.length - 1;
        delay = Duration(seconds: _retrySeconds[index]);
        if (_failures < _retrySeconds.length) _failures++;
      case ForegroundUpdateOutcome.waitingForUi:
        // The verified pending data is reused, not re-fetched, while the home
        // surface is unavailable. A route change can also nudge this timer.
        delay = busyInterval;
    }
    _due = _now().add(delay);
    _schedule();
  }

  void dispose() {
    _disposed = true;
    pause();
  }
}
