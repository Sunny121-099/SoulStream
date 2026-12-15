import 'package:flutter/material.dart';
import '../services/lyrics_service.dart';

class TimedLyricText extends StatelessWidget {
  const TimedLyricText({
    super.key,
    required this.line,
    required this.position,
    this.align,
  });

  final LyricLine line;
  final Duration position;
  final TextAlign? align;

  @override
  Widget build(BuildContext context) {
    if (line.words.isEmpty) return Text(line.text, textAlign: align);
    return Text.rich(
      TextSpan(
        children: [
          for (final word in line.words)
            TextSpan(
              text: word.text,
              style: position < word.timestamp
                  ? const TextStyle(color: Colors.white54)
                  : null,
            ),
        ],
      ),
      semanticsLabel: line.text,
      textAlign: align,
    );
  }
}
