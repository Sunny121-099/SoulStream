import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Arms the existing Android device-volume bridge only while the settled full
/// player occupies the active route. The native activity independently checks
/// window focus, resume state, key gesture ownership and the audio route.
class FullPlayerVolumeKeys extends StatefulWidget {
  const FullPlayerVolumeKeys({
    super.key,
    required this.active,
    required this.child,
    this.prototype = const bool.fromEnvironment(
      'SOULSTREAM_VOLUME_KEYS_PROTOTYPE',
    ),
  });

  final bool active;
  final bool prototype;
  final Widget child;

  @override
  State<FullPlayerVolumeKeys> createState() => _FullPlayerVolumeKeysState();
}

class _FullPlayerVolumeKeysState extends State<FullPlayerVolumeKeys>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('com.soulstream.app/local_audio');

  bool _visibleRoute = false;
  bool _armed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? false;
    _visibleRoute = current && TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(covariant FullPlayerVolumeKeys oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _sync(state);

  void _sync([AppLifecycleState? phase]) => _set(
        !kIsWeb &&
            defaultTargetPlatform == TargetPlatform.android &&
            widget.prototype &&
            widget.active &&
            _visibleRoute &&
            (phase ?? WidgetsBinding.instance.lifecycleState) ==
                AppLifecycleState.resumed,
      );

  void _set(bool enabled) {
    if (_armed == enabled) return;
    _armed = enabled;
    unawaited(_send(enabled));
  }

  Future<void> _send(bool enabled) async {
    try {
      await _channel.invokeMethod<void>(
        'setFullPlayerVolumeKeys',
        {'enabled': enabled},
      );
    } on PlatformException {
      // Normal volume-key dispatch is the default when the bridge is missing.
    } on MissingPluginException {
      // Normal volume-key dispatch is the default when the bridge is missing.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _set(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
