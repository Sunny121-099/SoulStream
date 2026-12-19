import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_logo_service.dart';

/// Motion moods for the Soul-with-headphones mascot.
enum SoulMascotMood { calm, listening, gathering, excited, cold, sunny, rainy }

/// Uses the same vector mark as the launcher icon picker, without the tile by
/// default. Motion changes the position of the mark, not the design.
class SoulStreamLogo extends StatelessWidget {
  const SoulStreamLogo({
    super.key,
    this.size = 36,
    this.mood = SoulMascotMood.listening,
    this.phase = 0,
    this.showBackdrop = false,
    this.face = SoulFace.original,
  });

  final double size;
  final SoulMascotMood mood;
  final double phase;
  final bool showBackdrop;
  final SoulFace face;

  @override
  Widget build(BuildContext context) {
    final idle = mood == SoulMascotMood.calm;
    final animate = !idle && !MediaQuery.disableAnimationsOf(context);
    final angle = phase * math.pi * 2;
    final amplitude = mood == SoulMascotMood.gathering ? 0.027 : 0.012;
    final dy = animate ? math.sin(angle) * size * amplitude : 0.0;
    final dx = animate && mood == SoulMascotMood.cold
        ? math.sin(angle * 5) * size * 0.008
        : 0.0;
    return Transform.translate(
      offset: Offset(dx, dy),
      child: ValueListenableBuilder<SoulStreamLogoOption>(
        valueListenable: AppLogoService.currentLogo,
        builder: (context, option, child) => SoulStreamLogoIcon(
          option: option,
          size: size,
          showBackdrop: showBackdrop,
          face: face,
        ),
      ),
    );
  }
}
