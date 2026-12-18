import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/widgets/liquid_glass.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('glass selection has an opaque high-contrast alternative', () {
    expect(LiquidGlassTreatment.resolve(enabled: false, highContrast: false),
        LiquidGlassTreatment.original);
    expect(LiquidGlassTreatment.resolve(enabled: true, highContrast: false),
        LiquidGlassTreatment.glass);
    expect(LiquidGlassTreatment.resolve(enabled: true, highContrast: true),
        LiquidGlassTreatment.opaque);
  });

  test('performance skips only the optional glass backdrop', () {
    expect(LiquidGlassTreatment.backdropEnabled(
      LiquidGlassTreatment.original, performance: true), isTrue);
    expect(LiquidGlassTreatment.backdropEnabled(
      LiquidGlassTreatment.glass, performance: false), isTrue);
    expect(LiquidGlassTreatment.backdropEnabled(
      LiquidGlassTreatment.glass, performance: true), isFalse);
    expect(LiquidGlassTreatment.backdropEnabled(
      LiquidGlassTreatment.opaque, performance: false), isFalse);
    final standard = LiquidGlassTreatment.dockSurface(
      progressive: false, performance: false);
    final progressive = LiquidGlassTreatment.dockSurface(
      progressive: true, performance: false);
    final fast = LiquidGlassTreatment.dockSurface(
      progressive: true, performance: true);
    expect(progressive.colors, isNot(standard.colors));
    expect(fast.colors, isNot(progressive.colors));
  });

  test('glass sub-options persist independently of the parent', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences.instance;
    await prefs.init();
    expect(prefs.glassPerformance, isFalse);
    expect(prefs.glassProgressiveBlur, isTrue);
    await prefs.setGlassPerformance(true);
    await prefs.setGlassProgressiveBlur(false);
    await prefs.setLiquidGlass(false);
    await prefs.init();
    expect(prefs.liquidGlass, isFalse);
    expect(prefs.glassPerformance, isTrue);
    expect(prefs.glassProgressiveBlur, isFalse);
  });

  test('the appearance switch is saved', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences.instance;
    await prefs.init();
    expect(prefs.liquidGlass, isTrue);
    await prefs.setLiquidGlass(true);
    await prefs.init();
    expect(prefs.liquidGlass, isTrue);
    await prefs.setLiquidGlass(false);
    await prefs.init();
    expect(prefs.liquidGlass, isFalse);
  });
}
