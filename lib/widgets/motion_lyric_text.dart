import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/lyrics_service.dart';

/// The two opt-in motion styles. The renderer is a pure function of the
/// playback position; an optional bounded bridge smooths the samples of that
/// clock, without ever advancing to a word not confirmed by the player.
enum LyricMotionMode { kinetic, cinematicFlow }

@immutable
class LyricMotionFrame {
  const LyricMotionFrame({
    required this.firstActive,
    required this.lastActive,
    required this.progress,
    required this.hasEnd,
  });

  final int firstActive;
  final int lastActive;
  final double progress;
  final bool hasEnd;

  bool get hasActive => firstActive >= 0;

  static LyricMotionFrame at(LyricLine line, Duration position) {
    if (!line.hasWordTiming) {
      return const LyricMotionFrame(
          firstActive: -1, lastActive: -1, progress: 1, hasEnd: false);
    }
    final words = line.words;
    final active = words.lastIndexWhere((word) => word.timestamp <= position);
    if (active < 0) {
      return const LyricMotionFrame(
          firstActive: -1, lastActive: -1, progress: 0, hasEnd: false);
    }
    var first = active;
    while (first > 0 && words[first - 1].timestamp == words[active].timestamp) {
      first--;
    }
    if (active + 1 == words.length) {
      // A terminal word has no independently supplied finish time. Light it
      // immediately rather than inventing a syllable duration.
      return LyricMotionFrame(
          firstActive: first, lastActive: active, progress: 1, hasEnd: false);
    }
    final start = words[active].timestamp;
    final micros = (words[active + 1].timestamp - start).inMicroseconds;
    final progress =
        ((position - start).inMicroseconds / micros).clamp(0.0, 1.0);
    return LyricMotionFrame(
        firstActive: first,
        lastActive: active,
        progress: progress,
        hasEnd: true);
  }
}

/// Paints one active lyrics row without changing its text metrics. All glyphs
/// are shaped and wrapped as a full line, not as individual word widgets.
/// Animation of a word/syllable group overlays that same layout, preserving
/// Arabic/Indic shaping, text scaling, wrapping and scroll/seek row geometry.
class MotionLyricText extends StatefulWidget {
  const MotionLyricText({
    super.key,
    required this.line,
    required this.position,
    required this.mode,
    required this.accent,
    this.align,
    this.reduceMotion = false,
    this.playing = false,
    this.playbackSpeed = 1,
  });

  final LyricLine line;
  final Duration position;
  final LyricMotionMode mode;
  final Color accent;
  final TextAlign? align;
  final bool reduceMotion;

  /// Use true only while audio is actually playing and not buffering.
  final bool playing;
  final double playbackSpeed;

  @override
  State<MotionLyricText> createState() => _MotionLyricTextState();
}

class _MotionLyricTextState extends State<MotionLyricText>
    with SingleTickerProviderStateMixin {
  // just_audio's position stream can report at 200ms intervals on long
  // songs. A short, single bridge keeps the active word smooth without
  // creating a free-running lyric animation clock. We never cross its next
  // supplied timestamp until a real position sample confirms it.
  static const bridgeDuration = Duration(milliseconds: 170);
  late final AnimationController _bridge = AnimationController(
    vsync: this,
    duration: bridgeDuration,
  );
  bool _platformReduced = false;

  void _resetBridge() {
    _bridge.stop();
    _bridge.value = 0;
    final frame = LyricMotionFrame.at(widget.line, widget.position);
    if (widget.playing &&
        !widget.reduceMotion &&
        !_platformReduced &&
        TickerMode.valuesOf(context).enabled &&
        frame.hasEnd) {
      _bridge.forward();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _platformReduced = MediaQuery.disableAnimationsOf(context);
    _resetBridge();
  }

  @override
  void didUpdateWidget(covariant MotionLyricText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.line != widget.line ||
        oldWidget.position != widget.position ||
        oldWidget.playing != widget.playing ||
        oldWidget.playbackSpeed != widget.playbackSpeed ||
        oldWidget.reduceMotion != widget.reduceMotion ||
        oldWidget.mode != widget.mode) {
      _resetBridge();
    }
  }

  Duration get _visualPosition {
    if (!widget.playing || widget.reduceMotion || _platformReduced) {
      return widget.position;
    }
    final frame = LyricMotionFrame.at(widget.line, widget.position);
    if (!frame.hasEnd) return widget.position;
    final speed = widget.playbackSpeed.isFinite && widget.playbackSpeed > 0
        ? widget.playbackSpeed.clamp(.1, 5.0)
        : 1.0;
    final advance = (_bridge.value * bridgeDuration.inMicroseconds * speed).round();
    final next = widget.line.words[frame.lastActive + 1].timestamp.inMicroseconds;
    final microseconds = math.min(
        widget.position.inMicroseconds + advance, next - 1);
    return Duration(microseconds: microseconds);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _bridge,
        builder: (context, _) => _MotionLyricFrameText(
          line: widget.line,
          position: _visualPosition,
          mode: widget.mode,
          accent: widget.accent,
          align: widget.align,
          reduceMotion: widget.reduceMotion || _platformReduced,
        ),
      );

  @override
  void dispose() {
    _bridge.dispose();
    super.dispose();
  }
}

// Some providers preserve boundary whitespace in timed fragments while the
// display line is trim()'d. Normalize only those edges, never insert or split
// characters between timestamps.
LyricLine? _matchingTimedLine(LyricLine line) {
  if (!line.hasWordTiming) return null;
  final joined = line.words.map((word) => word.text).join();
  if (joined == line.text) return line;
  if (joined.trim() != line.text) return null;
  final beginning = joined.length - joined.trimLeft().length;
  final ending = joined.trimRight().length;
  var offset = 0;
  final words = <LyricWord>[];
  for (final word in line.words) {
    final from = math.max(0, beginning - offset);
    final to = math.min(word.text.length, ending - offset);
    words.add(LyricWord(
      timestamp: word.timestamp,
      text: from < to ? word.text.substring(from, to) : '',
    ));
    offset += word.text.length;
  }
  return LyricLine(timestamp: line.timestamp, text: line.text, words: words);
}

class _MotionLyricFrameText extends StatelessWidget {
  const _MotionLyricFrameText({
    required this.line,
    required this.position,
    required this.mode,
    required this.accent,
    required this.align,
    required this.reduceMotion,
  });

  final LyricLine line;
  final Duration position;
  final LyricMotionMode mode;
  final Color accent;
  final TextAlign? align;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final defaults = DefaultTextStyle.of(context);
    final alignment = align ?? defaults.textAlign ?? TextAlign.start;
    final disabled = reduceMotion || MediaQuery.disableAnimationsOf(context);
    final font = defaults.style.copyWith(
      color: defaults.style.color ?? Colors.white,
      // The player supplies weight, height and size. Neither style changes
      // layout as a word becomes active.
    );
    // If a transform/transliteration changed the text without changing its
    // word fragments, prefer the complete readable line over dropping text.
    final timed = _matchingTimedLine(line);
    if (timed == null) {
      return Text(line.text, textAlign: alignment, style: font);
    }

    final frame = LyricMotionFrame.at(timed, position);
    final words = timed.words;
    final bright = font.color!;
    final muted = bright.withValues(alpha: bright.a * .5);
    final activeColor = Color.lerp(bright, accent, .16)!;
    final animate = !disabled && frame.hasActive && frame.hasEnd;

    final label = Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < words.length; i++)
            TextSpan(
              text: words[i].text,
              style: TextStyle(
                color: i < frame.firstActive
                    ? bright
                    : i >= frame.firstActive && i <= frame.lastActive
                        ? animate
                            ? Colors.transparent
                            : activeColor
                        : muted,
              ),
            ),
        ],
      ),
      semanticsLabel: line.text,
      style: font,
      textAlign: alignment,
      // All visual layers share exactly these layout inputs.
      textWidthBasis: defaults.textWidthBasis,
      textHeightBehavior: defaults.textHeightBehavior,
    );
    if (!animate) return label;

    return CustomPaint(
      key: const ValueKey('motion_lyric_overlay'),
      foregroundPainter: MotionLyricPainter(
        line: timed,
        frame: frame,
        mode: mode,
        style: font,
        color: bright,
        accent: accent,
        direction: Directionality.of(context),
        align: alignment,
        scaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
        widthBasis: defaults.textWidthBasis,
        heightBehavior: defaults.textHeightBehavior,
      ),
      child: label,
    );
  }
}

/// Overlay for a single timed group. The base layer remains "as typeset";
/// this paints the active group as shaped glyphs at its original word bounds.
/// No whole-screen blur, backdrop read, per-word ticker or video assets.
class MotionLyricPainter extends CustomPainter {
  const MotionLyricPainter({
    required this.line,
    required this.frame,
    required this.mode,
    required this.style,
    required this.color,
    required this.accent,
    required this.direction,
    required this.align,
    required this.scaler,
    required this.locale,
    required this.widthBasis,
    required this.heightBehavior,
  });

  final LyricLine line;
  final LyricMotionFrame frame;
  final LyricMotionMode mode;
  final TextStyle style;
  final Color color;
  final Color accent;
  final TextDirection direction;
  final TextAlign align;
  final TextScaler scaler;
  final Locale? locale;
  final TextWidthBasis widthBasis;
  final TextHeightBehavior? heightBehavior;

  TextPainter _layout(Size size, TextStyle current) => TextPainter(
        text: TextSpan(
          style: style,
          children: [
            for (var i = 0; i < line.words.length; i++)
              TextSpan(
                text: line.words[i].text,
                style: i >= frame.firstActive && i <= frame.lastActive
                    ? current
                    : const TextStyle(color: Colors.transparent),
              ),
          ],
        ),
        textDirection: direction,
        textAlign: align,
        textScaler: scaler,
        locale: locale,
        textWidthBasis: widthBasis,
        textHeightBehavior: heightBehavior,
      )..layout(minWidth: size.width, maxWidth: size.width);

  Rect? _activeBounds(TextPainter layout) {
    var start = 0;
    for (var i = 0; i < frame.firstActive; i++) {
      start += line.words[i].text.length;
    }
    final visibleStart = start + line.words[frame.firstActive].text.length -
        line.words[frame.firstActive].text.trimLeft().length;
    var end = start;
    for (var i = frame.firstActive; i <= frame.lastActive; i++) {
      end += line.words[i].text.length;
    }
    final tail = line.words[frame.lastActive].text;
    end -= tail.length - tail.trimRight().length;
    if (visibleStart >= end) return null;
    Rect? result;
    for (final box in layout.getBoxesForSelection(
        TextSelection(baseOffset: visibleStart, extentOffset: end))) {
      final rect = box.toRect();
      result = result == null ? rect : result.expandToInclude(rect);
    }
    return result;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || !frame.hasActive) return;
    final tint = Color.lerp(color, accent, .19)!;
    final plain = _layout(size, TextStyle(color: tint));
    try {
      final bounds = _activeBounds(plain);
      if (bounds == null || bounds.isEmpty) {
        plain.paint(canvas, Offset.zero);
        return;
      }
      final p = frame.progress;
      // Never move more than a fraction of the measured font height. This
      // also keeps a large accessibility text size from overflowing wildly.
      final em = (style.fontSize ?? 28).clamp(12.0, 36.0);
      if (mode == LyricMotionMode.kinetic) {
        final entrance = (p / .62).clamp(0.0, 1.0);
        final remaining = 1 - entrance;
        final spring = math.sin(entrance * 2 * math.pi) *
            remaining * remaining;
        final sign = frame.firstActive.isEven ? 1.0 : -1.0;
        // Four choreographed entrances keep sequential words from moving
        // identically. They remain deterministic when rewinding a line.
        final direction = switch (frame.firstActive % 4) {
          0 => const Offset(-.18, .33),
          1 => const Offset(.22, -.21),
          2 => const Offset(0, .36),
          _ => const Offset(-.25, -.15),
        };
        final offset = direction * (em * remaining * remaining) +
            Offset(0, em * .14 * spring);
        final scale = 1 + .09 * remaining + .05 * spring;
        final rotation = sign * .064 * remaining * remaining;
        if (remaining > 0.02) {
          // A single low-alpha trailing silhouette gives a brief controlled
          // motion blur/echo rather than repeatedly blurring all the lyrics.
          final echo = _layout(
              size,
              TextStyle(
                color: Color.lerp(color, accent, .5)!
                    .withValues(alpha: .16 * remaining),
                shadows: [
                  Shadow(
                    color: accent.withValues(alpha: .24 * remaining),
                    blurRadius: 4,
                  ),
                ],
              ));
          try {
            echo.paint(canvas, offset * 1.8);
          } finally {
            echo.dispose();
          }
        }
        canvas.save();
        canvas.translate(bounds.center.dx + offset.dx,
            bounds.center.dy + offset.dy);
        canvas.rotate(rotation);
        canvas.scale(scale, scale);
        canvas.translate(-bounds.center.dx, -bounds.center.dy);
        plain.paint(canvas, Offset.zero);
        canvas.restore();
      } else {
        // Smooth flow: a luminous sweep follows real word progress, plus
        // gentle vertical depth. Reversing for RTL keeps the leading edge
        // consistent with the text's direction.
        final rtl = direction == TextDirection.rtl;
        final sweepWidth = math.max(bounds.width * .42, 12.0);
        final center = rtl
            ? bounds.right - bounds.width * p
            : bounds.left + bounds.width * p;
        final sweep = LinearGradient(
          colors: [tint, color, Color.lerp(color, accent, .28)!, tint],
          stops: const [0, .4, .6, 1],
        ).createShader(Rect.fromLTWH(
            center - sweepWidth / 2, bounds.top, sweepWidth, bounds.height));
        final flow = _layout(
            size,
            TextStyle(
              foreground: Paint()..shader = sweep,
              shadows: [
                Shadow(
                    color: accent.withValues(alpha: .20),
                    blurRadius: 5),
              ],
            ));
        try {
          final remaining = 1 - Curves.easeOutCubic.transform(p);
          final lift = -em * .10 * remaining;
          flow.paint(canvas, Offset(0, lift));
        } finally {
          flow.dispose();
        }
      }
    } finally {
      plain.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant MotionLyricPainter oldDelegate) =>
      oldDelegate.line != line ||
      oldDelegate.frame.firstActive != frame.firstActive ||
      oldDelegate.frame.lastActive != frame.lastActive ||
      oldDelegate.frame.progress != frame.progress ||
      oldDelegate.mode != mode ||
      oldDelegate.style != style ||
      oldDelegate.color != color ||
      oldDelegate.accent != accent ||
      oldDelegate.direction != direction ||
      oldDelegate.align != align ||
      oldDelegate.scaler != scaler ||
      oldDelegate.locale != locale ||
      oldDelegate.widthBasis != widthBasis ||
      oldDelegate.heightBehavior != heightBehavior;
}
