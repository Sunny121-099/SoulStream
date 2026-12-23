import 'dart:async';

import 'package:flutter/material.dart';

import '../services/manual_quality_upgrade.dart';

/// A small, transient status attached to the action that requested quality.
class LosslessUpgradeNotice extends StatelessWidget {
  const LosslessUpgradeNotice(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(message,
      key: const ValueKey('lossless_upgrade_notice'),
      style: const TextStyle(fontSize: 11),
    ),
  );
}

/// Keep the menu open and the title stable; only a deliberate request adds
/// a temporary status immediately below this particular entry.
class LosslessUpgradeMenuTile extends StatelessWidget {
  const LosslessUpgradeMenuTile({
    super.key,
    required this.quality,
    required this.feedback,
    required this.onTap,
  });

  final ManualQualityUpgrade quality;
  final LosslessUpgradeFeedback feedback;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([quality.changes, feedback]),
    builder: (context, _) {
      final busy = quality.busy || feedback.pending;
      final message = feedback.message;
      return ListTile(
        key: const ValueKey('lossless_upgrade_menu_tile'),
        leading: busy
            ? const SizedBox.square(
                dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.high_quality_outlined),
        title: const Text('Upgrade quality'),
        subtitle: message == null ? null : LosslessUpgradeNotice(message),
        onTap: busy || quality.activeLabel != null ? null : onTap,
      );
    },
  );
}

/// Own just the feedback for one action surface. Closing that surface
/// discards its notice, without cancelling the requested playback operation.
class LosslessUpgradeFeedback extends ChangeNotifier {
  String? _message;
  String? get message => _message;
  bool _pending = false;
  bool get pending => _pending;
  Timer? _dismissTimer;
  Listenable? _currentChanges;
  VoidCallback? _listener;
  int _revision = 0;

  void request({
    required ManualQualityUpgrade quality,
    required Listenable currentChanges,
    required bool Function() isCurrent,
    required Future<QualityUpgradeResult> Function() run,
  }) {
    if (!isCurrent() || quality.activeLabel != null ||
        quality.busy || _pending) return;
    _reset();
    final revision = _revision;
    _pending = true;
    _currentChanges = currentChanges;
    void changed() {
      if (revision == _revision && !isCurrent()) clear();
    }
    _listener = changed;
    currentChanges.addListener(changed);
    _message = 'Checking…';
    notifyListeners();

    void finish(String message) {
      _pending = false;
      _message = message;
      _dismissTimer = Timer(const Duration(milliseconds: 2500), clear);
      notifyListeners();
    }
    void failed() {
      // A stricter route, buffer or recording-verification gate can reject
      // the switch even when better metadata exists. Never claim otherwise.
      finish('Higher quality unavailable · Current quality kept');
    }
    unawaited(Future<QualityUpgradeResult>.sync(run).then((result) {
      if (revision != _revision || !isCurrent()) return;
      final active = quality.activeLabel;
      if ((result == QualityUpgradeResult.upgraded ||
          result == QualityUpgradeResult.alreadyActive) && active != null) {
        finish('Upgraded to $active');
      } else if (result == QualityUpgradeResult.cancelled) {
        clear();
      } else {
        failed();
      }
    }, onError: (Object _) {
      if (revision == _revision && isCurrent()) failed();
    }));
  }

  void _reset() {
    _revision++;
    _dismissTimer?.cancel();
    _dismissTimer = null;
    final listener = _listener;
    if (listener != null) _currentChanges?.removeListener(listener);
    _currentChanges = null;
    _listener = null;
    _message = null;
    _pending = false;
  }

  /// Forget this surface's notice and ignore a late completion.
  void clear() {
    final changed = _message != null || _pending;
    _reset();
    if (changed) notifyListeners();
  }

  @override
  void dispose() {
    _reset();
    super.dispose();
  }
}
