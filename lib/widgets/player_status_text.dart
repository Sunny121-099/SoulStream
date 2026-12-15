import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_haptics.dart';

/// Use measured stream metadata, not the requested quality setting.
String describePlaybackFormat({
  String? codec,
  int? bitrate,
  int? bitDepth,
  int? sampleRate,
  bool isLocal = false,
}) {
  final raw = codec?.trim() ?? '';
  final lower = raw.toLowerCase();
  final format = switch (lower) {
    'opus' => 'Opus',
    'mp4a' || 'aac' => 'AAC',
    String s when s.startsWith('mp4a.40.') => 'AAC',
    '' => '',
    _ => raw.toUpperCase(),
  };
  final details = [
    if (format.isNotEmpty) format,
    if (bitDepth != null && bitDepth > 0) '$bitDepth-bit',
    if (sampleRate != null && sampleRate > 0)
      '${sampleRate % 1000 == 0 ? sampleRate ~/ 1000 : (sampleRate / 1000).toStringAsFixed(1)} kHz',
    if (bitrate != null && bitrate > 0) '${(bitrate / 1000).round()} kbps',
  ];
  return details.isEmpty
      ? (isLocal ? 'Local audio' : 'Audio format unavailable')
      : details.join(' · ');
}

/// Fade between updates and use the same shimmer as the player heading.
class PlayerStatusText extends StatelessWidget {
  const PlayerStatusText(
    this.text, {
    super.key,
    required this.style,
    this.waveActive = false,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle style;
  final bool waveActive;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    final child = Text(text, key: ValueKey(text), style: style,
        maxLines: maxLines, overflow: overflow);
    if (MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion) {
      return child;
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 400),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          for (final item in previous)
            Positioned.fill(child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ExcludeSemantics(child: item),
            )),
          if (current != null) current,
        ],
      ),
      transitionBuilder: (item, animation) => FadeTransition(
        opacity: animation,
        child: AnimatedBuilder(
          animation: animation,
          child: item,
          builder: (_, child) {
            final progress = animation.value;
            final lift = 3 * math.sin(progress * 2 * math.pi) * (1 - progress);
            return Transform.translate(offset: Offset(0, lift), child: child);
          },
        ),
      ),
      child: PlayerTextWave(
        key: ValueKey(text),
        active: waveActive,
        child: child,
      ),
    );
  }
}

/// The original Quick Picks text shimmer, shared without moving the text.
class PlayerTextWave extends StatefulWidget {
  const PlayerTextWave({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<PlayerTextWave> createState() => _PlayerTextWaveState();
}

class _PlayerTextWaveState extends State<PlayerTextWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this, duration: const Duration(milliseconds: 1800),
  );

  void _sync() {
    final animate = widget.active &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        AppHaptics().fluidMotion;
    if (animate && !_motion.isAnimating) {
      _motion.repeat();
    } else if (!animate && _motion.isAnimating) {
      _motion.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PlayerTextWave oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_motion.isAnimating) return widget.child;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _motion,
        child: widget.child,
        builder: (context, child) {
          final offset = _motion.value * 2 - 1;
          return ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment(offset, 0),
              end: Alignment(offset + 2, 0),
              colors: const [
                Color(0x83FFFFFF), Color(0x83FFFFFF), Colors.white,
                Color(0x83FFFFFF), Color(0x83FFFFFF),
              ],
              stops: const [0, 0.33, 0.5, 0.67, 1],
              tileMode: TileMode.repeated,
            ).createShader(bounds),
            child: child,
          );
        },
      ),
    );
  }
}
