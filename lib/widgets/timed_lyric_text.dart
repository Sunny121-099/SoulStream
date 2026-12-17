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
  });

  final LyricLine line;
  final Duration position;
  final TextAlign? align;
  final Color? underline;
  final bool reduceMotion;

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

    final current = line.words.lastIndexWhere((w) => w.timestamp <= position);
    Widget text(double emphasis) => Text.rich(
          TextSpan(
            children: [
              for (var i = 0; i < line.words.length; i++)
                TextSpan(
                  text: line.words[i].text,
                  style: i > current
                      ? const TextStyle(color: Colors.white54)
                      : i == current && color != null
                          ? TextStyle(
                              decoration: TextDecoration.underline,
                              decorationColor:
                                  color.withValues(alpha: .55 + emphasis * .45),
                              decorationThickness: 1.2 + emphasis,
                            )
                          : null,
                ),
            ],
          ),
          semanticsLabel: line.text,
          textAlign: align,
        );

    if (color == null || reduceMotion || current < 0) return text(1);
    // Animate emphasis only. Seeking jumps directly to the matching word.
    return TweenAnimationBuilder<double>(
      key: ValueKey((line, current)),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 130),
      curve: Curves.easeOutCubic,
      builder: (_, value, __) => text(value),
    );
  }
}
