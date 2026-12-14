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
    this.accentColor = const Color(0xFFFF526D),
    this.readPulse,
  });

  final double position;
  final double maximum;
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
  bool _motionEnabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motionEnabled = TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    _syncPhase();
  }

  @override
  void didUpdateWidget(TrackSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPhase();
  }

  void _syncPhase() {
    // The full player stays mounted under a disabled TickerMode when collapsed.
    // Playback can also start before the stream reports a seekable duration.
    final animate = _motionEnabled && widget.playing && _dragPosition == null;
    if (animate == _phase.isAnimating) return;
    if (animate) {
      _phase.repeat();
    } else {
      _phase.stop();
    }
  }

  void _setDragPosition(double? position) {
    setState(() => _dragPosition = position);
    _syncPhase();
  }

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
    final position = _dragPosition ?? widget.position;
    final direction = Directionality.of(context);
    final accent = _vibrantAccent();

    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        activeTrackColor: Colors.transparent,
        inactiveTrackColor: Colors.transparent,
        disabledActiveTrackColor: Colors.transparent,
        disabledInactiveTrackColor: Colors.transparent,
        overlayColor: accent.withValues(alpha: 0.16),
        trackHeight: 4,
        thumbShape: _SamsungWaveThumbShape(accentColor: accent),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            left: 14,
            right: 14,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: ListenableBuilder(
                  listenable: WeatherAtmosphere.instance,
                  builder: (context, _) => CustomPaint(
                    painter: _WaveTrack(
                      widget.maximum > 0 ? position / widget.maximum : 0,
                      _phase.isAnimating,
                      direction,
                      _phase,
                      accent: accent,
                      multiWave: WeatherAtmosphere.instance.multiWaveSlider,
                      readPulse: widget.readPulse,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Slider(
            value: position.clamp(0, widget.maximum),
            max: widget.maximum,
            thumbColor: accent,
            semanticFormatterCallback: (value) {
              final seconds = (value / 1000).round();
              return '${seconds ~/ 60} minutes ${seconds % 60} seconds';
            },
            onChangeStart: widget.enabled ? _setDragPosition : null,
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
                    _setDragPosition(null);
                    widget.onSeek(value);
                  }
                : null,
          ),
        ],
      ),
    );
  }
}

class _SamsungWaveThumbShape extends SliderComponentShape {
  const _SamsungWaveThumbShape({required this.accentColor});

  final Color accentColor;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(18, 18);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final r = 7.4 + activationAnimation.value * 1.6;
    canvas.drawCircle(
      center,
      r + 3.0,
      Paint()
        ..color = accentColor.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()..color = accentColor,
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );
  }
}

class _WaveTrack extends CustomPainter {
  _WaveTrack(
    this.progress,
    this.wave,
    this.direction,
    this.phase, {
    required this.accent,
    this.multiWave = true,
    this.readPulse,
  }) : super(repaint: phase);

  final double progress;
  final bool wave;
  final TextDirection direction;
  final Animation<double> phase;
  final Color accent;
  final bool multiWave;
  final double Function()? readPulse;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (direction == TextDirection.rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final center = size.height / 2;
    final fraction = progress.clamp(0.0, 1.0);
    final end = size.width * fraction;

    // Keep the same moving profile on both sides of the thumb, even at 0:00.
    // The optional beat sample boosts a visible, permission-free base wave.
    final pulse = wave ? (readPulse?.call() ?? 0.0).clamp(0.0, 1.0) : 0.0;
    final height = math.min(center - 1, wave ? 12.0 + pulse * 6 : 3.0);
    final layers = multiWave
        ? const [
            (width: 92.0, speed: 1, scale: 1.0, offset: 0.2, tint: 0.56),
            (width: 68.0, speed: 2, scale: 0.8, offset: 1.9, tint: 0.30),
            (width: 50.0, speed: 3, scale: 0.6, offset: 3.6, tint: 0.0),
          ]
        : const [
            (width: 68.0, speed: 2, scale: 1.0, offset: 0.0, tint: 0.12),
          ];

    for (final layer in layers) {
      final path = Path()..moveTo(0, center);
      final shift = layer.offset - phase.value * layer.speed * 2 * math.pi;
      for (double x = 0; x < size.width; x += 3) {
        final envelope = math.min(1.0, math.min(x, size.width - x) / 12);
        final angle = x * 2 * math.pi / layer.width + shift;
        final ridge = 0.55 + 0.45 * math.sin(angle);
        path.lineTo(x, center - envelope * height * layer.scale * ridge);
      }
      path
        ..lineTo(size.width, center)
        ..close();
      final color = Color.lerp(accent, Colors.white, layer.tint)!;
      final fill = LinearGradient(
        colors: [
          color.withValues(alpha: 0.76 - layer.tint * 0.55),
          Color.lerp(color, Colors.white, 0.48)!.withValues(alpha: 0.27),
        ],
        stops: [fraction, fraction],
      );
      canvas.drawPath(path, Paint()..shader = fill.createShader(Offset.zero & size));
    }

    final line = Paint()
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..color = Colors.white24;
    canvas.drawLine(Offset(0, center), Offset(size.width, center), line);
    if (end > 0) {
      canvas.drawLine(Offset(0, center), Offset(end, center), line..color = accent);
    }
  }

  @override
  bool shouldRepaint(_WaveTrack oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.wave != wave ||
      oldDelegate.phase != phase ||
      oldDelegate.direction != direction ||
      oldDelegate.accent != accent ||
      oldDelegate.multiWave != multiWave;
}
