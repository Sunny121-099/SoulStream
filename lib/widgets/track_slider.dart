import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/weather_atmosphere.dart';

class TrackSlider extends StatefulWidget {
  const TrackSlider({
    super.key,
    required this.position,
    required this.maximum,
    required this.playing,
    required this.enabled,
    required this.onSeek,
  });

  final double position;
  final double maximum;
  final bool playing;
  final bool enabled;
  final ValueChanged<double> onSeek;

  @override
  State<TrackSlider> createState() => _TrackSliderState();
}

class _TrackSliderState extends State<TrackSlider>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );
  double? _dragPosition;

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wave = widget.enabled &&
        widget.playing &&
        !MediaQuery.disableAnimationsOf(context) &&
        _dragPosition == null;
    if (wave && !_phase.isAnimating) _phase.repeat();
    if (!wave && _phase.isAnimating) _phase.stop();

    final position = _dragPosition ?? widget.position;
    final direction = Directionality.of(context);
    final multiWave = WeatherAtmosphere.instance.multiWaveSlider;
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        activeTrackColor: Colors.transparent,
        inactiveTrackColor: Colors.transparent,
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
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
                    position / widget.maximum,
                    wave,
                    direction,
                    _phase,
                    multiWave: multiWave,
                  ),
                ),
              ),
            ),
          ),
          Slider(
            value: position.clamp(0, widget.maximum),
            max: widget.maximum,
            thumbColor: const Color(0xFFFF526D),
            semanticFormatterCallback: (value) {
              final seconds = (value / 1000).round();
              return '${seconds ~/ 60} minutes ${seconds % 60} seconds';
            },
            onChangeStart: widget.enabled
                ? (value) => setState(() => _dragPosition = value)
                : null,
            onChanged: widget.enabled
                ? (value) {
                    if (_dragPosition == null) {
                      widget.onSeek(value);
                    } else {
                      setState(() => _dragPosition = value);
                    }
                  }
                : null,
            onChangeEnd: widget.enabled
                ? (value) {
                    setState(() => _dragPosition = null);
                    widget.onSeek(value);
                  }
                : null,
          ),
        ],
      ),
    );
  }
}

class _WaveTrack extends CustomPainter {
  _WaveTrack(this.progress, this.wave, this.direction, this.phase,
      {this.multiWave = true})
      : super(repaint: phase);

  final double progress;
  final bool wave;
  final TextDirection direction;
  final Animation<double> phase;
  final bool multiWave;

  static const _layers = [
    (
      wavelength: 66.0,
      speed: 1.0,
      amp: 6.2,
      stroke: 1.8,
      color: Color(0x52FF8FA3),
      phaseOffset: 0.4,
    ),
    (
      wavelength: 44.0,
      speed: 2.0,
      amp: 4.4,
      stroke: 1.6,
      color: Color(0x47FFFFFF),
      phaseOffset: 1.9,
    ),
    (
      wavelength: 82.0,
      speed: 1.0,
      amp: 5.0,
      stroke: 1.5,
      color: Color(0x40FFC2CC),
      phaseOffset: 3.4,
    ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (direction == TextDirection.rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final center = size.height / 2;
    final end = size.width * progress.clamp(0.0, 1.0);
    final paint = Paint()
      ..color = Colors.white24
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(end, center), Offset(size.width, center), paint);
    if (end <= 0) return;

    const accent = Color(0xFFFF526D);
    if (wave && multiWave) {
      for (final layer in _layers) {
        final ribbon = Path()..moveTo(0, center);
        for (double x = 2; x < end; x += 2.5) {
          final envelope = math.min(1.0, math.min(x, end - x) / 14);
          final angle =
              (x / layer.wavelength - phase.value * layer.speed) * 2 * math.pi +
                  layer.phaseOffset;
          ribbon.lineTo(x, center + envelope * layer.amp * math.sin(angle));
        }
        ribbon.lineTo(end, center);
        canvas.drawPath(
          ribbon,
          paint
            ..color = layer.color
            ..strokeWidth = layer.stroke,
        );
      }
    }

    final visibleTrack = Path()..moveTo(0, center);
    final wash = Path()..moveTo(0, center);
    for (double x = 2; wave && x < end; x += 2) {
      final envelope = math.min(1.0, math.min(x, end - x) / 12);
      final angle = (x / 54 - phase.value) * 2 * math.pi;
      final crest = 5 + 4 * math.sin(angle) + 2 * math.sin(angle * 2.0);
      wash.lineTo(x, center - envelope * crest);
      visibleTrack.lineTo(
        x,
        center + (multiWave ? 2.2 : 1.4) * envelope * math.sin(angle),
      );
    }
    if (wave) {
      wash
        ..lineTo(end, center)
        ..close();
      canvas.drawPath(
          wash,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                accent.withValues(alpha: multiWave ? 0.72 : 0.8),
                accent.withValues(alpha: 0.05)
              ],
            ).createShader(Rect.fromLTRB(0, center - 12, end, center)));
    }
    visibleTrack.lineTo(end, center);
    canvas.drawPath(
      visibleTrack,
      paint
        ..color = accent
        ..strokeWidth = 3.2,
    );
  }

  @override
  bool shouldRepaint(_WaveTrack oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.wave != wave ||
      oldDelegate.direction != direction ||
      oldDelegate.multiWave != multiWave;
}
