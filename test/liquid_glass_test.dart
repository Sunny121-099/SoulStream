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
