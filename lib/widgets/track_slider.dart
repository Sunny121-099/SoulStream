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
    with TickerProviderStateMixin {
  late final _phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3400),
  );
  late final _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 90),
    reverseDuration: const Duration(milliseconds: 175),
  );
  double? _dragPosition;
  int? _pointer;
  bool _released = false;
  bool _reduceMotion = false;

  @override
  void dispose() {
    _phase.dispose();
    _press.dispose();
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

  void _preview(double value) {
    if (_dragPosition == null) {
      if (_reduceMotion) {
        _press.value = 1;
      } else {
        _press.forward();
      }
    }
    setState(() => _dragPosition = value);
    widget.onScrub?.call(value);
  }

  void _finish(double? target) {
    _pointer = null;
    if (_dragPosition == null) return;
    setState(() => _dragPosition = null);
    if (_reduceMotion) {
      _press.value = 0;
    } else if (target != null && _press.value < .45) {
      // Give even a very quick tap a small pulse, without delaying the seek.
      _press.animateTo(.55).then((_) {
        if (mounted && _dragPosition == null) _press.reverse();
      });
    } else {
      _press.reverse();
    }
    widget.onScrub?.call(null);
    if (target != null) widget.onSeek(target);
  }

  @override
  Widget build(BuildContext context) {
    final maximum = math.max(1.0, widget.maximum);
    final enabled = widget.enabled && widget.maximum > 0;
    _reduceMotion =
        !AppHaptics().fluidMotion || MediaQuery.disableAnimationsOf(context);
    final wave = enabled && !_reduceMotion && widget.playing;
    if (wave && !_phase.isAnimating) _phase.repeat();
    if (!wave && _phase.isAnimating) _phase.stop();
    if (_reduceMotion && _press.isAnimating) {
      _press.value = _dragPosition == null ? 0 : 1;
    }

    final position = (_dragPosition ?? widget.position).clamp(0.0, maximum);
    final direction = Directionality.of(context);
    final multiWave = WeatherAtmosphere.instance.multiWaveSlider;
    final accent = _vibrantAccent();

    return Semantics(
      label: 'Playback position',
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          padding: EdgeInsets.zero,
          activeTrackColor: Colors.transparent,
          inactiveTrackColor: Colors.transparent,
          disabledActiveTrackColor: Colors.transparent,
          disabledInactiveTrackColor: Colors.transparent,
          overlayColor: Colors.transparent,
          trackHeight: _WaveTrack.thickness,
          thumbShape: SliderComponentShape.noThumb,
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 24),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: SizedBox(
            height: 54,
            child: LayoutBuilder(builder: (context, bounds) {
              // Use the absolute pointer location even before Flutter's drag
              // threshold. The Slider still arbitrates gestures and semantics.
              double at(PointerEvent e) {
                final x =
                    (e.localPosition.dx / bounds.maxWidth).clamp(0.0, 1.0);
                return maximum * (direction == TextDirection.rtl ? 1 - x : x);
              }

              return Stack(fit: StackFit.expand, children: [
                RepaintBoundary(
                  key: const ValueKey('playback_wave'),
                  child: CustomPaint(
                    painter: _WaveTrack(
                      position / maximum,
                      widget.buffered / maximum,
                      wave,
                      direction,
                      _phase,
                      _press,
                      accent: accent,
                      multiWave: multiWave,
                      readPulse: widget.readPulse,
                    ),
                  ),
                ),
                Listener(
                  onPointerDown: enabled
                      ? (e) {
                          if (_pointer != null || e.buttons != 1) return;
                          _pointer = e.pointer;
                          _released = false;
                          _preview(at(e));
                        }
                      : null,
                  onPointerMove: (e) {
                    if (e.pointer == _pointer) _preview(at(e));
                  },
                  onPointerCancel: (e) {
                    if (e.pointer == _pointer) _finish(null);
                  },
                  onPointerUp: (e) {
                    if (e.pointer != _pointer) return;
                    _released = true;
                    _dragPosition = at(e);
                    // A vertical parent may have won before Slider started.
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && e.pointer == _pointer) _finish(null);
                    });
                  },
                  child: Slider(
                    value: position,
                    max: maximum,
                    semanticFormatterCallback: (value) {
                      final seconds = (value / 1000).round();
                      return '${seconds ~/ 60} minutes ${seconds % 60} seconds';
                    },
                    onChangeStart: enabled
                        ? (value) {
                            if (_pointer == null) _preview(value);
                          }
                        : null,
                    onChanged: enabled
                        ? (value) {
                            if (_pointer != null) return;
                            if (_dragPosition == null) {
                              widget.onSeek(value);
                            } else {
                              _preview(value);
                            }
                          }
                        : null,
                    onChangeEnd: enabled
                        ? (value) {
                            _finish(_pointer == null
                                ? value
                                : _released
                                    ? _dragPosition
                                    : null);
                          }
                        : null,
                  ),
                ),
              ]);
            }),
          ),
        ),
      ),
    );
  }
}

class _WaveTrack extends CustomPainter {
  _WaveTrack(
    this.progress,
    this.buffered,
    this.wave,
    this.direction,
    this.phase,
    this.press, {
    required this.accent,
    required this.multiWave,
    this.readPulse,
  }) : super(repaint: Listenable.merge([phase, press]));

  static const thickness = 7.5;
  final double progress;
  final double buffered;
  final bool wave;
  final TextDirection direction;
  final Animation<double> phase;
  final Animation<double> press;
  final Color accent;
  final bool multiWave;
  final double Function()? readPulse;

  // Smoothstep gives both edges a horizontal tangent. The two tapers
  // multiply so short fills never form a spike in the middle.
  static double _taper(double distance) {
    final t = (distance / 22).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  // Joined quadratic arcs share the tangent at every midpoint. Both ends
  // meet the base of the ribbon exactly, including fractional playheads.
  static void _edge(Path path, double start, double end, double base,
      double Function(double) offset) {
    final count = math.max(2, ((end - start).abs() / 4).ceil());
    final step = (end - start) / count;
    var x = start + step * .5;
    var y = base;
    for (var i = 1; i <= count; ++i) {
      final next = i == count ? end - step * .5 : start + i * step;
      final height = i == count ? base : base + offset(next);
      path.quadraticBezierTo(x, y, (x + next) / 2, (y + height) / 2);
      x = next;
      y = height;
    }
    path.quadraticBezierTo(x, base, end, base);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (direction == TextDirection.rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final center = size.height / 2;
    final end = size.width * progress.clamp(0.0, 1.0);
    final loaded = size.width * buffered.clamp(0.0, 1.0);
    final radius =
        thickness / 2 + 1.45 * Curves.easeOutCubic.transform(press.value);
    final top = center - radius;
    final bottom = center + radius;
    final paint = Paint();
    void bar(double width, Color color) {
      if (width <= 0) return;
      canvas.drawRRect(
        RRect.fromLTRBR(0, top, width, bottom, Radius.circular(radius)),
        paint..color = color,
      );
    }

    bar(size.width, Colors.white24);
    if (loaded > end) bar(loaded, Colors.white38);
    final phaseAngle = phase.value * 2 * math.pi;
    final tail = end + radius;
    if (size.width > tail + radius) {
      final shadow = Path()..moveTo(tail, top);
      _edge(shadow, tail, size.width - radius, top, (x) {
        final t = (x - tail) / (size.width - tail);
        final envelope = math.sin(math.pi * t);
        return -5.2 *
            envelope *
            envelope *
            _taper(x - tail) *
            _taper(size.width - x - radius) *
            (.6 + .4 * math.sin(x * math.pi / 26 - phaseAngle));
      });
      canvas.drawPath(
          shadow..close(), paint..color = Colors.white.withValues(alpha: .16));
      canvas.save();
      canvas.translate(0, center * 2);
      canvas.scale(1, -1);
      canvas.drawPath(shadow, paint);
      canvas.restore();
    }
    if (end <= 0) return;
    if (end <= radius * 2) {
      bar(end, accent);
      return;
    }
    final strength =
        wave ? .86 + (readPulse?.call() ?? 0).clamp(0.0, 1.0) * .55 : .55;
    final soft = Color.lerp(accent, Colors.white, .42)!;
    final pastel = Color.lerp(accent, const Color(0xFFFFD6DE), .55)!;
    // Integer cycles per phase keep the ribbons and shadow continuous at wrap.
    void ribbon(double wavelength, int cycles, double amplitude, double offset,
        Color color) {
      final stop = end - radius;
      final angle = offset - phaseAngle * cycles;
      double height(double x) =>
          _taper(x - radius) * _taper(stop - x) * amplitude * strength;
      double theta(double x) => x / wavelength * math.pi * 2 + angle;
      final path = Path()..moveTo(radius, top);
      _edge(path, radius, stop, top,
          (x) => -height(x) * (.55 + .45 * math.sin(theta(x))));
      path.lineTo(stop, bottom);
      _edge(path, stop, radius, bottom,
          (x) => height(x) * (.53 + .43 * math.sin(theta(x) + .72)));
      canvas.drawPath(path..close(), paint..color = color);
    }

    if (multiWave) {
      ribbon(86, 1, 12.5, .2, pastel.withValues(alpha: .40));
      ribbon(62, 2, 10.1, 1.9, soft.withValues(alpha: .52));
      ribbon(48, 3, 8.5, 3.6, accent.withValues(alpha: .66));
    } else {
      ribbon(56, 1, 10.0, 0, accent.withValues(alpha: .60));
    }
    // The solid core covers the ribbon closures at the playhead.
    bar(end, accent);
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
