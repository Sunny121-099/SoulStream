import 'package:flutter/material.dart';
import '../services/lyrics_service.dart';

class TimedLyricText extends StatelessWidget {
  const TimedLyricText({
    super.key,
    required this.line,
    required this.position,
    this.align,
    this.underline,
    this.reduceMotion = false,
    this.progressive = false,
  });

  final LyricLine line;
  final Duration position;
  final TextAlign? align;
  final Color? underline;
  final bool reduceMotion;
  final bool progressive;

  @override
  Widget build(BuildContext context) {
    final color = underline;
    if (!line.hasWordTiming) {
      // The whole line is active. No subdivision of a line timestamp.
      return Text(line.text,
          textAlign: align,
          style: color == null
              ? null
              : TextStyle(
                  decoration: TextDecoration.underline,
                  decorationThickness: 1.8,
                  decorationColor: color,
                ));
    }

    final words = line.words;
    final current = words.lastIndexWhere((w) => w.timestamp <= position);
    final defaults = DefaultTextStyle.of(context);
    final alignment = align ?? defaults.textAlign ?? TextAlign.start;
    final muted = progressive ? Colors.white38 : Colors.white54;
    Widget text(double progress) {
      final span = TextSpan(
        children: [
          for (var i = 0; i < words.length; i++)
            TextSpan(
              text: words[i].text,
              style: i > current
                  ? TextStyle(color: muted)
                  : progressive && i == current
                      ? TextStyle(
                          color: Color.lerp(
                              Colors.white60, Colors.white, progress))
                      : null,
            ),
        ],
      );
      final label =
          Text.rich(span, semanticsLabel: line.text, textAlign: alignment);
      if (current < 0 || color == null) return label;
      final start =
          words.take(current).fold<int>(0, (n, word) => n + word.text.length);
      final word = words[current].text;
      return CustomPaint(
        key: const ValueKey('word_underline'),
        foregroundPainter: LyricUnderline(
          text: TextSpan(style: defaults.style, children: [span]),
          direction: Directionality.of(context),
          scaler: MediaQuery.textScalerOf(context),
          align: alignment,
          color: color,
          progress: progress,
          start: start + word.length - word.trimLeft().length,
          end: start + word.trimRight().length,
        ),
        child: label,
      );
    }

    // Only sweep between two known offsets. A word without an end lights
    // immediately, as does a seek to the final word or reduced motion.
    if (reduceMotion ||
        current < 0 ||
        current + 1 >= words.length ||
        (!progressive && color == null)) {
      return text(1);
    }
    final begin = words[current].timestamp;
    final span = (words[current + 1].timestamp - begin).inMicroseconds;
    if (span <= 0) return text(1);
    final progress = ((position - begin).inMicroseconds / span).clamp(0.0, 1.0);
    return TweenAnimationBuilder<double>(
      key: ValueKey((line, current)),
      tween: Tween(begin: progress, end: progress),
      duration: const Duration(milliseconds: 70),
      builder: (_, value, __) => text(value),
    );
  }
}

/// Follow actual glyph bounds, including wrapping and right-to-left text.
class LyricUnderline extends CustomPainter {
  const LyricUnderline(
      {required this.text,
      required this.direction,
      required this.scaler,
      required this.align,
      required this.color,
      required this.progress,
      required this.start,
      required this.end});
  final TextSpan text;
  final TextDirection direction;
  final TextScaler scaler;
  final TextAlign align;
  final Color color;
  final double progress;
  final int start;
  final int end;

  @override
  void paint(Canvas canvas, Size size) {
    if (start >= end || progress <= 0 || size.isEmpty) return;
    final layout = TextPainter(
        text: text,
        textAlign: align,
        textDirection: direction,
        textScaler: scaler)
      ..layout(minWidth: size.width, maxWidth: size.width);
    final boxes = layout.getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: end));
    layout.dispose();
    var left =
        boxes.fold<double>(0, (n, box) => n + box.right - box.left) * progress;
    final paint = Paint()
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = color;
    for (final box in boxes) {
      if (left <= 0) break;
      final width = box.right - box.left;
      final portion = left.clamp(0.0, width);
      final y = box.bottom - 1.5;
      canvas.drawLine(
          Offset(box.start, y),
          Offset(
              box.start +
                  (box.direction == TextDirection.rtl ? -portion : portion),
              y),
          paint);
      left -= width;
    }
  }

  @override
  bool shouldRepaint(LyricUnderline old) =>
      old.progress != progress ||
      old.text != text ||
      old.start != start ||
      old.end != end ||
      old.direction != direction ||
      old.scaler != scaler ||
      old.align != align ||
      old.color != color;
}
