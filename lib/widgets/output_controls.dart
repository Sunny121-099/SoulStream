import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/player_manager.dart';
import '../services/app_haptics.dart';

const playerChannel = MethodChannel('com.soulstream.app/local_audio');
const _volumeChannel = EventChannel('com.soulstream.app/media_volume');
final _volumeEvents = _volumeChannel.receiveBroadcastStream();

class OutputControls extends StatefulWidget {
  const OutputControls({super.key, required this.onPipeline, this.sheet = false, this.leading, this.trailing, this.accentOverride});
  final Color? accentOverride;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback onPipeline;
  final bool sheet;
  @override
  State<OutputControls> createState() => _OutputControlsState();
}

class _OutputControlsState extends State<OutputControls> with WidgetsBindingObserver {
  String route = 'Audio output';
  int limit = 1;
  double level = 0;
  bool fixed = true;
  bool dragging = false;
  int request = 0;
  int? _sent;
  bool _visible = false;
  Timer? _poll;
  Timer? _volumeHapticCooldown;
  StreamSubscription<dynamic>? _volumeSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _poll?.cancel();
    _volumeHapticCooldown?.cancel();
    _cancelVolumeSubscription();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _poll?.cancel();
    _visible = TickerMode.valuesOf(context).enabled;
    if (_visible) {
      _listenForVolume();
      update();
      _poll = Timer.periodic(const Duration(seconds: 2), (_) {
        if (!dragging && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
          update();
        }
      });
    } else {
      _stopListeningForVolume();
    }
  }

  void _listenForVolume() {
    _volumeSubscription ??= _volumeEvents.listen((_) {
      if (!dragging) unawaited(update());
    }, onError: (Object _) {
      // Keep the periodic snapshot as a fallback on unsupported devices.
    });
  }

  void _stopListeningForVolume() {
    request++;
    dragging = false;
    _sent = null;
    _volumeHapticCooldown?.cancel();
    _volumeHapticCooldown = null;
    _cancelVolumeSubscription();
  }
  void _cancelVolumeSubscription() {
    final sub = _volumeSubscription;
    _volumeSubscription = null;
    if (sub != null) {
      unawaited(sub.cancel().catchError((Object _) {}));
    }
  }
  
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _visible) {
      _listenForVolume();
      unawaited(update());
    } else {
      _stopListeningForVolume();
    }
  }

  Future<void> update([int? value]) async {
    final ticket = ++request;
    try {
      final result = await playerChannel.invokeMapMethod<String, dynamic>(
          'mediaOutput', {'level': value});
      if (result == null || !mounted || ticket != request || dragging) return;
      if (result['max'] == limit && result['level'] == level &&
          (result['route'] ?? 'Audio output') == route && result['fixed'] == fixed) {
        return;
      }
      setState(() {
        limit = result['max'] as int;
        level = (result['level'] as int).toDouble().clamp(0.0, limit.toDouble());
        fixed = result['fixed'] == true;
        route = result['route'] as String? ?? 'Audio output';
      });
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = PlayerManager();
    final accent = widget.accentOverride ?? player.artworkColors.primary;
    final slider = Row(children: [
      Icon(Icons.volume_down_rounded, size: 19,
        color: widget.accentOverride?.withValues(alpha: .72) ?? Colors.white60),
      Expanded(child: Semantics(
        label: 'Media volume',
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: Color.lerp(accent, Colors.white, .22),
            inactiveTrackColor: widget.accentOverride?.withValues(alpha: .28) ?? Colors.white24,
            thumbColor: accent,
            thumbShape: widget.sheet ? const RoundSliderThumbShape(enabledThumbRadius: 6)
                : SliderComponentShape.noThumb,
            overlayShape: widget.sheet ? null : const RoundSliderOverlayShape(overlayRadius: 24),
            overlayColor: widget.sheet ? accent.withValues(alpha: .14) : Colors.transparent,
            tickMarkShape: SliderTickMarkShape.noTickMark,
            trackHeight: 4,
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          child: SizedBox(
            height: widget.sheet ? null : 48,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: level.clamp(0.0, limit.toDouble())),
              duration: dragging || MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 170),
              curve: Curves.easeOutCubic,
              builder: (context, animatedLevel, _) => Slider(
                semanticFormatterCallback: (value) => '${(100 * value / limit).round()}%',
                value: (dragging ? level : animatedLevel).clamp(0.0, limit.toDouble()),
                max: limit.toDouble(),
                onChangeStart: (_) {
                  request++;
                  dragging = true;
                  _sent = level.round();
                },
                onChanged: fixed ? null : (v) {
                  final changedStep = level.round() != v.round();
                  setState(() => level = v);
                  // Pulse only for an interactive full-player slider crossing
                  // a real device-volume step. Hardware events and passive
                  // slider animation never enter this callback.
                  if (!widget.sheet && changedStep &&
                      _volumeHapticCooldown == null) {
                    AppHaptics().volumeStep();
                    _volumeHapticCooldown = Timer(
                      const Duration(milliseconds: 80),
                      () => _volumeHapticCooldown = null,
                    );
                  }
                  if (!dragging || _sent != v.round()) {
                    _sent = v.round();
                    unawaited(update(_sent));
                  }
                },
                onChangeEnd: (v) {
                  dragging = false;
                  // The Android channel delivers calls in order. Read back the
                  // accepted level after the last write, including volume caps.
                  unawaited(update(_sent == v.round() ? null : v.round()));
                  _sent = null;
                },
              ),
            ),
          ),
        ),
      )),
      Icon(Icons.volume_up_rounded, size: 19,
        color: widget.accentOverride?.withValues(alpha: .82) ?? Colors.white70),
    ]);
    if (!widget.sheet) {
      // Compact players have their own utility row and no volume slider.
      if (widget.leading == null || widget.trailing == null) {
        return const SizedBox.shrink();
      }
      return Column(mainAxisSize: MainAxisSize.min, children: [
        if (limit > 1) slider,
        Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
          widget.leading!,
          widget.trailing!,
        ]),
      ]);
    }
    final info = [if (player.lossless.active) player.lossless.codec! else if (player.streamCodec != null) player.streamCodec!,
      if (player.lossless.active && player.lossless.bitDepth != null) '${player.lossless.bitDepth}-bit',
      if ((player.lossless.active ? player.lossless.rate : player.streamSampleRate) case final rate?) '${rate / 1000} kHz'];
    return SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Audio output', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        ListTile(leading: const Icon(Icons.headphones), title: Text(route),
          subtitle: const Text('Choose playback device'), trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            try {
              await playerChannel.invokeMethod<void>('switchOutput');
            } on MissingPluginException {
              if (context.mounted) { ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Use your system audio settings.'))); }
            }
          }),
        if (limit > 1) slider,
        ListTile(leading: const Icon(Icons.multitrack_audio), title: const Text('Audio Pipeline'),
          subtitle: Text(info.isEmpty ? 'Track details' : info.join(' • ')),
          onTap: widget.onPipeline, trailing: const Icon(Icons.chevron_right)),
      ]));
  }
}
