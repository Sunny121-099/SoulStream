import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/lyrics_service.dart';

/// The two opt-in motion styles. No clock or independent animation controller:
/// every visual is a pure function of the playback position supplied by the
/// player, so pause, seeks, repeated lines, and speed changes remain in sync.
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
class MotionLyricText extends StatelessWidget {
  const MotionLyricText({
    super.key,
    required this.line,
    required this.position,
    required this.mode,
    required this.accent,
    this.align,
    this.reduceMotion = false,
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
    if (!line.hasWordTiming ||
        line.words.map((word) => word.text).join() != line.text) {
      return Text(line.text, textAlign: alignment, style: font);
    }

    final frame = LyricMotionFrame.at(line, position);
    final words = line.words;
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
        line: line,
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
