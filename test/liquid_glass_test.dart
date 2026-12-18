import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/widgets/liquid_glass.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('glass is opt-in and opaque when accessibility reduces effects', () {
    expect(LiquidGlassTreatment.resolve(enabled: false, reducedEffects: false),
        LiquidGlassTreatment.original);
    expect(LiquidGlassTreatment.resolve(enabled: true, reducedEffects: false),
        LiquidGlassTreatment.glass);
    expect(LiquidGlassTreatment.resolve(enabled: true, reducedEffects: true),
        LiquidGlassTreatment.opaque);
  });

  test('the appearance switch is saved', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences.instance;
    await prefs.init();
    expect(prefs.liquidGlass, isFalse);
    await prefs.setLiquidGlass(true);
    await prefs.init();
    expect(prefs.liquidGlass, isTrue);
    await prefs.setLiquidGlass(false);
    await prefs.init();
    expect(prefs.liquidGlass, isFalse);
  });
}
