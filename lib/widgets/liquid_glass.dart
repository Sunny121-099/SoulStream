import 'package:flutter/material.dart';

import '../services/app_preferences.dart';

enum LiquidGlassTreatment {
  original,
  glass,
  opaque;

  static LiquidGlassTreatment resolve({
    required bool enabled,
    required bool reducedEffects,
  }) {
    if (!enabled) return original;
    return reducedEffects ? opaque : glass;
  }

  static LiquidGlassTreatment of(BuildContext context) => resolve(
        enabled: AppPreferences.instance.liquidGlass,
        reducedEffects: MediaQuery.highContrastOf(context) ||
            MediaQuery.disableAnimationsOf(context),
      );

  static const dockTint = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xC2394355), Color(0xB0181F2D), Color(0xC51C2433)],
    stops: [0.0, 0.46, 1.0],
  );
}
