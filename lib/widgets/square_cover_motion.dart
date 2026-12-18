import 'package:flutter/material.dart';

/// Motion and light only: the cover retains its layout size and own radius.
class SquareCoverMotion extends StatelessWidget {
  const SquareCoverMotion({
    super.key,
    required this.playing,
    required this.reduceMotion,
    required this.accent,
    required this.child,
  });

  final bool playing;
  final bool reduceMotion;
  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 440),
      curve: Curves.easeInOutCubic,
      tween: Tween<double>(begin: 0, end: playing && !reduceMotion ? 1 : 0),
      builder: (_, amount, art) => Transform.scale(
        key: const ValueKey('square_player_cover_scale'),
        scale: 1 + .085 * amount,
        child: DecoratedBox(
          key: const ValueKey('square_player_cover_glow'),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: .28),
                blurRadius: 26,
                offset: const Offset(0, 10),
              ),
              if (amount > 0) BoxShadow(
                color: accent.withValues(alpha: .20 * amount),
                blurRadius: 34,
                spreadRadius: 7 * amount,
              ),
            ],
          ),
          child: art,
        ),
      ),
      child: child,
    );
  }
}
