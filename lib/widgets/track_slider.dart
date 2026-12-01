import 'dart:math' as math;

import 'package:flutter/material.dart';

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
                      position / widget.maximum, wave, direction, _phase),
                ),
              ),
            ),
          ),
          Slider(
            value: position.clamp(0, widget.maximum),
            max: widget.maximum,
            thumbColor: Colors.white,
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
  _WaveTrack(this.progress, this.wave, this.direction, this.phase)
      : super(repaint: phase);

  final double progress;
  final bool wave;
  final TextDirection direction;
  final Animation<double> phase;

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

    final path = Path()..moveTo(0, center);
    for (double x = 2; wave && x < end; x += 2) {
      final envelope = math.min(1.0, math.min(x, end - x) / 12);
      final offset = math.sin((x / 26 - phase.value) * 2 * math.pi);
      path.lineTo(x, center + 4 * envelope * offset);
    }
    path.lineTo(end, center);
    canvas.drawPath(path, paint..color = Colors.white);
  }

  @override
  bool shouldRepaint(_WaveTrack oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.wave != wave ||
      oldDelegate.direction != direction;
}
