import 'dart:async';

import 'package:flutter/material.dart';

import '../services/lossless_upgrade.dart';

/// The full-player overflow entry. Its pending state listens to the actual
/// upgrade, not the playhead, so a paused recording requires no interaction.
class LosslessUpgradeMenuTile extends StatelessWidget {
  const LosslessUpgradeMenuTile({
    super.key,
    required this.upgrade,
    required this.onTap,
  });

  final LosslessUpgrade upgrade;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: upgrade,
    builder: (context, _) => ListTile(
      key: const ValueKey('lossless_upgrade_menu_tile'),
      leading: upgrade.preparing
          ? const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.high_quality_outlined),
      title: Text(upgrade.preparing
          ? 'Checking…'
          : upgrade.active ? 'Lossless' : 'Upgrade quality'),
      subtitle: Text(upgrade.active
          ? 'Playing this song in lossless'
          : 'This song only · Saved quality stays unchanged'),
      onTap: upgrade.preparing || upgrade.active ? null : onTap,
    ),
  );
}

/// One transient, non-interactive notice for a deliberate tap. The root overlay
/// sits above the full-player sheet, without consuming space in either the
/// lyrics area or the menu. Track changes and disposal revoke the listener.
class LosslessUpgradeFeedback {
  OverlayEntry? _notice;
  Timer? _dismissTimer;
  LosslessUpgrade? _upgrade;
  Listenable? _currentChanges;
  VoidCallback? _listener;
  int _revision = 0;
  bool Function()? _isCurrent;

  void request(
    BuildContext context, {
    required LosslessUpgrade upgrade,
    required Listenable currentChanges,
    required bool Function() isCurrent,
    required Future<void> Function() run,
  }) {
    if (!isCurrent() || upgrade.active || upgrade.preparing) return;
    dispose();
    final revision = _revision;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    _isCurrent = isCurrent;
    _upgrade = upgrade;
    _currentChanges = currentChanges;

    void changed() {
      if (revision != _revision) return;
      if (!isCurrent()) {
        dispose();
        return;
      }
      // The player may continue publishing state after failure. A consumed
      // result must never restart the toast timer.
      if (_upgrade == null) return;
      if (upgrade.manualAttempt && upgrade.reason != null) {
        _stopListeningToUpgrade();
        _show(overlay, upgrade.reason == LosslessUpgrade.noDirectSourceReason
            ? 'No direct lossless source configured\nSettings → Playback → Sources'
            : 'Lossless not available');
      } else if (upgrade.active || (!upgrade.manualAttempt &&
          !upgrade.preparing && !upgrade.probing && !upgrade.available)) {
        dispose();
      }
    }

    _listener = changed;
    upgrade.addListener(changed);
    currentChanges.addListener(changed);
    _show(overlay, 'Checking…');
    // The initiating service future may return before native decoding. Keep
    // the listener until the terminal notification, not just Future completion.
    unawaited(Future<void>.sync(run).then((_) {
      if (revision == _revision && _upgrade != null) changed();
    }, onError: (Object _) {
      if (revision != _revision || !isCurrent()) return;
      _stopListeningToUpgrade();
      _show(overlay, 'Lossless not available');
    }));
  }

  void _show(OverlayState? overlay, String message) {
    _removeNotice();
    if (overlay == null || !overlay.mounted || _isCurrent?.call() != true) return;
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
      if (_upgrade == null) _stopListening();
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

  void _stopListeningToUpgrade() {
    final listener = _listener;
    if (listener != null) _upgrade?.removeListener(listener);
    _upgrade = null;
  }

  void _stopListening() {
    _stopListeningToUpgrade();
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
