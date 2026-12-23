import 'dart:async';

import 'package:flutter/foundation.dart';

import 'higher_lossy_upgrade.dart';
import 'lossless_upgrade.dart';

enum QualityUpgradeResult { upgraded, unavailable, cancelled, alreadyActive }

/// Owns one explicit current-song request. The primary player keeps playing
/// throughout; only the native sinks can report an active higher quality.
class ManualQualityUpgrade extends ChangeNotifier {
  ManualQualityUpgrade(this.lossless, this.higherLossy);

  final LosslessUpgrade lossless;
  final HigherLossyUpgrade higherLossy;
  bool _busy = false;
  int _revision = 0;
  bool get busy => _busy;

  String? get activeLabel {
    if (lossless.active) return 'Lossless';
    final codec = higherLossy.codec;
    final bitrate = higherLossy.bitrate;
    return codec != null && bitrate != null
        ? '$codec · ${(bitrate / 1000).round()} kbps'
        : null;
  }

  Listenable get changes => Listenable.merge([this, lossless, higherLossy]);

  /// Waits for the real native terminal result, not the metadata request or
  /// the method-channel acknowledgement. Never runs two preparation jobs at
  /// once. A pending automatic job can be adopted without restarting audio.
  Future<QualityUpgradeResult> start({
    required bool Function() isCurrent,
    required Listenable currentChanges,
    required Future<void> Function(bool Function()) runLossless,
    required Future<bool> Function(bool Function(), int) runHigher,
  }) async {
    if (_busy || !isCurrent()) return QualityUpgradeResult.cancelled;
    if (activeLabel != null) return QualityUpgradeResult.alreadyActive;
    final revision = ++_revision;
    _busy = true;
    notifyListeners();
    var expired = false;
    bool current() => revision == _revision && !expired && isCurrent();
    QualityUpgradeResult outcome() =>
        revision != _revision || !isCurrent()
            ? QualityUpgradeResult.cancelled
            : activeLabel != null
                ? QualityUpgradeResult.upgraded
                : QualityUpgradeResult.unavailable;
    final deadline = Timer(const Duration(seconds: 60), () {
      if (revision != _revision) return;
      expired = true;
      _cancelPending();
      notifyListeners();
    });

    Future<void> settled(Listenable operation, bool Function() pending) async {
      if (!current() || !pending()) return;
      final done = Completer<void>();
      void changed() {
        if ((!current() || !pending()) && !done.isCompleted) done.complete();
      }
      operation.addListener(changed);
      currentChanges.addListener(changed);
      addListener(changed);
      try {
        changed();
        await done.future;
      } finally {
        operation.removeListener(changed);
        currentChanges.removeListener(changed);
        removeListener(changed);
      }
    }

    try {
      // Preserve an automatic higher AAC/Opus job already underway.
      if (higherLossy.busy) {
        await settled(higherLossy, () => higherLossy.preparing);
      }
      if (!current() || activeLabel != null) return outcome();

      // A configured verified lossless candidate is preferred while no
      // upgraded source is active. Failure here is NOT a final UI failure.
      try {
        await runLossless(current);
      } catch (_) {
        // A lossless lookup failure can still leave a valid AAC/Opus route.
        if (current() && lossless.preparing) lossless.cancel();
      }
      await settled(lossless, () => lossless.preparing);
      if (!current() || activeLabel != null) return outcome();

      // Try at most two genuine, higher-bitrate native-compatible formats
      // from this recording. A rejected candidate cannot change the source.
      for (var index = 0; index < 2 && current(); index++) {
        final attempted = await runHigher(current, index);
        await settled(higherLossy, () => higherLossy.preparing);
        if (!current() || activeLabel != null || !attempted) break;
      }
      return outcome();
    } catch (_) {
      // A metadata or route failure is optional and keeps the original stream.
      return outcome();
    } finally {
      deadline.cancel();
      if (revision == _revision) {
        if (!current()) _cancelPending();
        _busy = false;
        notifyListeners();
      }
    }
  }

  void _cancelPending() {
    if (lossless.preparing) lossless.cancel();
    if (higherLossy.preparing) higherLossy.cancel();
  }

  /// Invalidates the current request on track/seek/pause/route transitions.
  /// Do not cancel a verified active upgrade just to close the manual request.
  void cancel() {
    if (!_busy) return;
    _revision++;
    _busy = false;
    _cancelPending();
    notifyListeners();
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}
