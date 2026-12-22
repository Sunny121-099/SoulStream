import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/soulmate_room_controller.dart';
import 'glass_overlays.dart';

/// App-level, foreground host prompt. UID deduplication is scoped to an
/// active room, and a request that disappears can be presented again later.
class SoulmateApprovalPrompt extends StatefulWidget {
  const SoulmateApprovalPrompt({super.key, required this.navigatorKey,
    required this.controller, required this.child});
  final GlobalKey<NavigatorState> navigatorKey;
  final SoulmateRoomController? controller;
  final Widget child;
  @override
  State<SoulmateApprovalPrompt> createState() => _SoulmateApprovalPromptState();
}

class _SoulmateApprovalPromptState extends State<SoulmateApprovalPrompt>
    with WidgetsBindingObserver {
  final Set<String> _seen = <String>{};
  SoulmateRoomController? _roomController;
  String? _roomToken;
  DialogRoute<bool>? _route;
  SoulmateRoomController? _activeController;
  String? _activeToken;
  String? _activeUid;
  bool _queued = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller?.addListener(_schedule);
    _schedule();
  }

  @override
  void didUpdateWidget(covariant SoulmateApprovalPrompt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller?.removeListener(_schedule);
      widget.controller?.addListener(_schedule);
    }
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _schedule();
  }

  void _schedule() {
    if (!mounted || _queued) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted) _refresh();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _valid(SoulmateRoomController controller, String token, String uid) =>
      identical(widget.controller, controller) && !controller.disposing &&
      controller.host && controller.connected && controller.token == token &&
      (controller.room?.pendingParticipants.containsKey(uid) ?? false);

  void _refresh() {
    final controller = widget.controller;
    final token = controller != null && !controller.disposing &&
        controller.host && controller.connected ? controller.token : null;
    final pending = token != null
        ? controller!.room?.pendingParticipants ?? const <String, String>{}
        : const <String, String>{};
    if (!identical(_roomController, controller) || _roomToken != token) {
      _seen.clear();
      _roomController = controller;
      _roomToken = token;
    }
    _seen.retainAll(pending.keys);
    final route = _route;
    if (route != null) {
      if (!identical(_activeController, controller) || _activeToken != token ||
          !pending.containsKey(_activeUid)) {
        final navigator = route.navigator;
        if (route.isActive && navigator != null && navigator.mounted) {
          navigator.removeRoute(route);
        }
      }
      return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (controller == null || controller.busy || token == null ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) return;
    final navigator = widget.navigatorKey.currentState;
    if (navigator == null || !navigator.mounted) return;
    for (final request in pending.entries) {
      if (_seen.add(request.key)) {
        unawaited(_present(navigator, controller, token, request.key, request.value));
        break;
      }
    }
  }

  Future<void> _playSound() async {
    try {
      await const MethodChannel('com.soulstream.app/local_audio')
          .invokeMethod<void>('playSoulmateApprovalTone');
    } catch (_) {
      // The visual prompt remains available even without a native sound.
    }
  }

  Future<void> _present(NavigatorState navigator, SoulmateRoomController controller,
      String token, String uid, String name) async {
    final route = DialogRoute<bool>(context: navigator.context,
      barrierColor: const Color(0x66000000),
      builder: (dialog) => ListenableBuilder(listenable: controller,
        builder: (_, __) {
          final enabled = !controller.busy && _valid(controller, token, uid);
          return SoulGlassAlertDialog(
            title: const Text('Soulmate join request'),
            content: Text('$name wants to join. Approve only if you shared the code.'),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialog).pop(), child: const Text('Later')),
              OutlinedButton(onPressed: enabled ? () => Navigator.of(dialog).pop(false) : null,
                child: const Text('Decline')),
              FilledButton(onPressed: enabled ? () => Navigator.of(dialog).pop(true) : null,
                child: const Text('Approve')),
            ],
          );
        }),
    );
    _route = route;
    _activeController = controller;
    _activeToken = token;
    _activeUid = uid;
    bool? result;
    try {
      final future = navigator.push<bool>(route);
      unawaited(_playSound());
      result = await future;
    } finally {
      if (identical(_route, route)) {
        _route = null;
        _activeController = null;
        _activeToken = null;
        _activeUid = null;
      }
    }
    if (!mounted) return;
    if (result != null && _valid(controller, token, uid) && !controller.busy) {
      await controller.approve(uid, result);
    }
    _schedule();
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_schedule);
    WidgetsBinding.instance.removeObserver(this);
    final route = _route;
    _route = null;
    if (route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final navigator = route.navigator;
        if (route.isActive && navigator != null && navigator.mounted) {
          navigator.removeRoute(route);
        }
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
