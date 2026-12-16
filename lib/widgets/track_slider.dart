import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/weather_atmosphere.dart';
import '../services/app_haptics.dart';

class TrackSlider extends StatefulWidget {
  const TrackSlider({
    super.key,
    required this.position,
    required this.maximum,
    required this.playing,
    required this.enabled,
    required this.onSeek,
    this.accentColor = const Color(0xFFFF526D),
    this.readPulse,
    this.buffered = 0,
    this.onScrub,
  });

  final double position;
  final double maximum;
  final double buffered;
  final ValueChanged<double?>? onScrub;
  final bool playing;
  final bool enabled;
  final ValueChanged<double> onSeek;
  final Color accentColor;
  final double Function()? readPulse;

  @override
  State<TrackSlider> createState() => _TrackSliderState();
}

class _TrackSliderState extends State<TrackSlider>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3400),
  );
  double? _dragPosition;

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  Color _vibrantAccent() {
    final hsl = HSLColor.fromColor(widget.accentColor);
    if (hsl.saturation < 0.2) {
      return const Color(0xFFFF5E7E);
    }
    return hsl
        .withSaturation(hsl.saturation.clamp(0.55, 0.92))
        .withLightness(hsl.lightness.clamp(0.56, 0.68))
        .toColor();
  }

  @override
  Widget build(BuildContext context) {
    final maximum = math.max(1.0, widget.maximum);
    final enabled = widget.enabled && widget.maximum > 0;
    final wave = enabled &&
        AppHaptics().fluidMotion &&
        widget.playing &&
        !MediaQuery.disableAnimationsOf(context) &&
        _dragPosition == null;
    if (wave && !_phase.isAnimating) _phase.repeat();
    if (!wave && _phase.isAnimating) _phase.stop();

    final position = (_dragPosition ?? widget.position).clamp(0.0, maximum);
    final direction = Directionality.of(context);
    final multiWave = WeatherAtmosphere.instance.multiWaveSlider;
    final accent = _vibrantAccent();

    return Semantics(label: 'Playback position', child: SliderTheme(
      data: SliderTheme.of(context).copyWith(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        activeTrackColor: Colors.transparent,
        inactiveTrackColor: Colors.transparent,
        overlayColor: Colors.transparent,
        trackHeight: 4,
        thumbShape: SliderComponentShape.noThumb,
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 24),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            left: 14,
            right: 14,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _WaveTrack(
                    position / maximum,
                    widget.buffered / maximum,
                    wave,
                    direction,
                    _phase,
                    accent: accent,
                    multiWave: multiWave,
                    readPulse: widget.readPulse,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: 54, child: Slider(
            value: position,
            max: maximum,
            thumbColor: accent,
            semanticFormatterCallback: (value) {
              final seconds = (value / 1000).round();
              return '${seconds ~/ 60} minutes ${seconds % 60} seconds';
            },
            onChangeStart: enabled
                ? (value) => setState(() => _dragPosition = value)
                : null,
            onChanged: enabled
                ? (value) {
                    if (_dragPosition == null) {
                      widget.onSeek(value);
                    } else {
                      setState(() => _dragPosition = value);
                      widget.onScrub?.call(value);
                    }
                  }
                : null,
            onChangeEnd: enabled
                ? (value) {
                    setState(() => _dragPosition = null);
                    widget.onScrub?.call(null);
                    widget.onSeek(value);
                  }
                : null,
          )),
        ],
      ),
    ));
  }
}

class _WaveTrack extends CustomPainter {
  _WaveTrack(
    this.progress,
    this.buffered,
    this.wave,
    this.direction,
    this.phase, {
    required this.accent,
    this.multiWave = true,
    this.readPulse,
  }) : super(repaint: phase);

  final double progress;
  final double buffered;
  final bool wave;
  final TextDirection direction;
  final Animation<double> phase;
  final Color accent;
  final bool multiWave;
  final double Function()? readPulse;

  @override
  void paint(Canvas canvas, Size size) {
    if (direction == TextDirection.rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final center = size.height / 2;
    final clampedProgress = progress.clamp(0.0, 1.0);
    final end = size.width * clampedProgress;

    // Inactive track + soft translucent mountain shadow ridge on unplayed section
    if (size.width - end > 8) {
      final unplayedStart = end;
      final unplayedHill = Path()..moveTo(unplayedStart, center);
      for (double x = unplayedStart; x <= size.width; x += 5.0) {
        final rel = (x - unplayedStart) / math.max(1.0, size.width - unplayedStart);
        final env = math.sin(rel * math.pi);
        final h = 6.2 *
            env *
            (0.6 + 0.4 * math.sin((x / 52.0 - phase.value * 0.5) * math.pi * 2));
        unplayedHill.lineTo(x, center - h.abs());
      }
      unplayedHill
        ..lineTo(size.width, center)
        ..close();
      canvas.drawPath(
        unplayedHill,
        Paint()..color = Colors.white.withValues(alpha: 0.16),
      );
    }

    final linePaint = Paint()
      ..color = Colors.white24
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(end, center), Offset(size.width, center), linePaint);
    final loaded = size.width * buffered.clamp(0.0, 1.0);
    if (loaded > end) {
      canvas.drawLine(Offset(end, center), Offset(loaded, center),
          linePaint..color = Colors.white54);
    }
    if (end <= 0) return;

    // Samsung Music layered overlapping translucent mountain ribbon waves
    final softLight = Color.lerp(accent, Colors.white, 0.42)!;
    final pastelPeak = Color.lerp(accent, const Color(0xFFFFD6DE), 0.55)!;
    final ampScale = wave ? 0.86 + (readPulse?.call() ?? 0) * 0.67 : 0.35;

    final ribbonSpecs = multiWave
        ? [
            (wl: 86.0, sp: 1.0, amp: 14.5 * ampScale, phaseOff: 0.2, color: pastelPeak.withValues(alpha: 0.40)),
            (wl: 62.0, sp: 2.0, amp: 11.8 * ampScale, phaseOff: 1.9, color: softLight.withValues(alpha: 0.52)),
            (wl: 48.0, sp: 3.0, amp: 9.5 * ampScale, phaseOff: 3.6, color: accent.withValues(alpha: 0.66)),
          ]
        : [
            (wl: 56.0, sp: 1.0, amp: 11.0 * ampScale, phaseOff: 0.0, color: accent.withValues(alpha: 0.60)),
          ];

    for (final layer in ribbonSpecs) {
      final path = Path()..moveTo(0, center);
      for (double x = 0; x <= end; x += 4.0) {
        final env = math.min(1.0, math.min(x, end - x) / 14.0).clamp(0.0, 1.0);
        final angle = (x / layer.wl - phase.value * layer.sp) * 2 * math.pi +
            layer.phaseOff;
        final ridge = 0.55 + 0.45 * math.sin(angle);
        path.lineTo(x, center - env * layer.amp * ridge);
      }
      for (double x = end; x >= 0; x -= 4.0) {
        final env = math.min(1.0, math.min(x, end - x) / 14.0).clamp(0.0, 1.0);
        final angle = (x / layer.wl - phase.value * layer.sp) * 2 * math.pi +
            layer.phaseOff +
            0.9;
        final dip = 0.35 + 0.35 * math.cos(angle);
        path.lineTo(x, center + env * (layer.amp * 0.45) * dip);
      }
      path.close();
      canvas.drawPath(path, Paint()..color = layer.color);
    }

    // Bright active progress bar
    canvas.drawLine(
      Offset(0, center),
      Offset(end, center),
      linePaint
        ..color = accent
        ..strokeWidth = 3.6,
    );
  }

  @override
  bool shouldRepaint(_WaveTrack oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.buffered != buffered ||
      oldDelegate.wave != wave ||
      oldDelegate.direction != direction ||
      oldDelegate.accent != accent ||
      oldDelegate.multiWave != multiWave;
}
