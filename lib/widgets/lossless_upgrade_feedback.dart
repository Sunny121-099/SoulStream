import 'dart:async';

import 'package:flutter/material.dart';

import '../services/manual_quality_upgrade.dart';

/// The full-player overflow entry includes all native-verified higher formats.
class LosslessUpgradeMenuTile extends StatelessWidget {
  const LosslessUpgradeMenuTile({
    super.key,
    required this.quality,
    required this.onTap,
  });

  final ManualQualityUpgrade quality;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: quality.changes,
    builder: (context, _) {
      final active = quality.activeLabel;
      return ListTile(
        key: const ValueKey('lossless_upgrade_menu_tile'),
        leading: quality.busy
            ? const SizedBox.square(
                dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.high_quality_outlined),
        title: Text(quality.busy ? 'Checking…' : active ?? 'Upgrade quality'),
        subtitle: Text(active != null
            ? 'Playing this song at upgraded quality'
            : 'This song only · Saved quality stays unchanged'),
        onTap: quality.busy || active != null ? null : onTap,
      );
    },
  );
}

/// One transient, non-interactive notice for a deliberate tap. Keep it
/// independent of playhead changes and the lossless-only preparation result.
class LosslessUpgradeFeedback {
  OverlayEntry? _notice;
  Timer? _dismissTimer;
  Listenable? _currentChanges;
  VoidCallback? _listener;
  int _revision = 0;
  bool Function()? _isCurrent;
  bool _settled = false;

  void request(
    BuildContext context, {
    required ManualQualityUpgrade quality,
    required Listenable currentChanges,
    required bool Function() isCurrent,
    required Future<QualityUpgradeResult> Function() run,
  }) {
    if (!isCurrent() || quality.activeLabel != null || quality.busy) return;
    dispose();
    final revision = _revision;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    _isCurrent = isCurrent;
    _currentChanges = currentChanges;
    _settled = false;
    void changed() {
      if (revision == _revision && !isCurrent()) dispose();
    }
    _listener = changed;
    currentChanges.addListener(changed);
    _show(overlay, 'Checking…');
    void failed() {
      _settled = true;
      // A stricter route, buffer or recording-verification gate can reject
      // the switch even when better metadata exists. Never claim otherwise.
      _show(overlay, 'Higher quality not safely available\nCurrent quality kept');
    }
    unawaited(Future<QualityUpgradeResult>.sync(run).then((result) {
      if (revision != _revision || !isCurrent()) return;
      _settled = true;
      final active = quality.activeLabel;
      if ((result == QualityUpgradeResult.upgraded ||
          result == QualityUpgradeResult.alreadyActive) && active != null) {
        _show(overlay, 'Upgraded to $active');
      } else if (result == QualityUpgradeResult.cancelled) {
        dispose();
      } else {
        failed();
      }
    }, onError: (Object _) {
      if (revision == _revision && isCurrent()) failed();
    }));
  }

  void _show(OverlayState? overlay, String message) {
    _removeNotice();
    if (overlay == null || !overlay.mounted || _isCurrent?.call() != true) {
      if (_settled) _stopListening();
      return;
    }
    final entry = OverlayEntry(builder: (context) => Positioned(
      left: 24,
      right: 24,
      bottom: 24,
      child: IgnorePointer(child: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            color: const Color(0xF029292B),
            borderRadius: BorderRadius.circular(18),
            elevation: 3,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(message,
                  key: const ValueKey('lossless_upgrade_notice'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 13)),
              ),
            ),
          ),
        ),
      )),
    ));
    _notice = entry;
    overlay.insert(entry);
    _dismissTimer = Timer(const Duration(milliseconds: 2500), () {
      _removeNotice();
      if (_settled) _stopListening();
    });
  }

  void _removeNotice() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    final entry = _notice;
    _notice = null;
    if (entry != null) {
      entry.remove();
      entry.dispose();
    }
  }

  void _stopListening() {
    final listener = _listener;
    if (listener != null) _currentChanges?.removeListener(listener);
    _currentChanges = null;
    _listener = null;
    _isCurrent = null;
  }

  void dispose() {
    _revision++;
    _stopListening();
    _removeNotice();
  }
}
