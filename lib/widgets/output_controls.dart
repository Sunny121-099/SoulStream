import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/player_manager.dart';

const playerChannel = MethodChannel('com.soulstream.app/local_audio');
const _volumeChannel = EventChannel('com.soulstream.app/media_volume');
final _volumeEvents = _volumeChannel.receiveBroadcastStream();

class OutputControls extends StatefulWidget {
  const OutputControls({super.key, required this.onPipeline, this.sheet = false, this.leading, this.trailing});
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
  StreamSubscription<dynamic>? _volumeSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _poll?.cancel();
    unawaited(_volumeSubscription?.cancel());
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
    unawaited(_volumeSubscription?.cancel());
    _volumeSubscription = null;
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

  void open() async {
    await showModalBottomSheet<void>(
      context: context, useRootNavigator: true, showDragHandle: true,
      backgroundColor: const Color(0xf5282529), isScrollControlled: true,
      builder: (sheet) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
        child: OutputControls(sheet: true, onPipeline: () {
          Navigator.pop(sheet);
          widget.onPipeline();
        }),
      )),
    );
    if (mounted) update();
  }

  @override
  Widget build(BuildContext context) {
    final player = PlayerManager();
    final accent = player.artworkColors.primary;
    final slider = Row(children: [
      const Icon(Icons.volume_down_rounded, size: 19, color: Colors.white60),
      Expanded(child: Semantics(
        label: 'Media volume',
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: Color.lerp(accent, Colors.white, .22),
            inactiveTrackColor: Colors.white24,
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
                  setState(() => level = v);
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
      const Icon(Icons.volume_up_rounded, size: 19, color: Colors.white70),
    ]);
    if (!widget.sheet) {
      if (widget.leading != null && widget.trailing != null) {
        return Column(mainAxisSize: MainAxisSize.min, children: [
          if (limit > 1) slider,
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            widget.leading!,
            IconButton(
              tooltip: 'Audio output',
              onPressed: open,
              icon: const Icon(Icons.headphones_rounded, size: 26),
            ),
            widget.trailing!,
          ]),
          TextButton(
            onPressed: open,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 32),
              foregroundColor: Colors.white.withValues(alpha: .88),
            ),
            child: Text(route, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        ]);
      }
      return Column(mainAxisSize: MainAxisSize.min, children: [
        TextButton.icon(
          onPressed: open, icon: const Icon(Icons.headphones, size: 18),
          label: Text(route, overflow: TextOverflow.ellipsis, maxLines: 1),
          style: TextButton.styleFrom(foregroundColor: Colors.white70),
        ),
      ]);
    }
    final info = [if (player.lossless.active) player.lossless.codec! else if (player.streamCodec != null) player.streamCodec!,
      if (player.streamSampleRate != null) '${player.streamSampleRate! / 1000} kHz'];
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
