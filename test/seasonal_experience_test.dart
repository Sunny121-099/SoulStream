import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/lake_weather.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/seasonal_experience.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  SeasonalExperience at(int year, int month, int day, [int hour = 0]) =>
      SeasonalExperience.at(DateTime(year, month, day, hour));

  test('annually repeats, explicit local-day transitions and opt-out', () {
    for (final year in [2026, 2027, 2032]) {
      expect(at(year, 12, 19).active, isFalse);
      final christmas = at(year, 12, 20);
      expect(christmas.shelf, SeasonalShelfKind.christmas);
      expect(christmas.christmasWeight, 1);
      expect(at(year, 12, 25, 23), christmas);
      final start = at(year, 12, 26);
      expect(start.shelf, SeasonalShelfKind.christmas);
      expect(start.newYearWeight, 0);
      final middle = at(year, 12, 29);
      expect(middle.shelf, SeasonalShelfKind.newYear);
      expect(middle.christmasWeight, .5);
      expect(middle.newYearWeight, .5);
      expect(at(year, 12, 31, 23).newYearWeight, greaterThan(.99));
      expect(at(year + 1, 1, 1).newYearWeight, 1);
      expect(at(year + 1, 1, 2, 12).newYearWeight, .75);
      expect(at(year + 1, 1, 3, 12).newYearWeight, .25);
      expect(at(year + 1, 1, 4), SeasonalExperience.normal);
      expect(at(year + 1, 7, 1).active, isFalse);
      expect(SeasonalExperience.at(DateTime(year, 12, 25), enabled: false),
          SeasonalExperience.normal);
      expect(SeasonalExperience.at(DateTime(year, 12, 19),
        christmasStartDay: 18).active, isTrue);
    }
  });

  test('weather-aware intensity is decorative; static mode keeps snow', () {
    final season = at(2026, 12, 25);
    const clear = LakeWeather(conditions: LakeConditions.clear);
    const cloudy = LakeWeather(conditions: LakeConditions.overcast);
    SeasonalVisualInputs frame(LakeWeather weather,
        {bool day = true, bool reduce = false,
        bool foreground = true, bool low = false}) =>
        SeasonalVisualInputs.fromSeason(season, weather: weather,
          daytime: day, reducedMotion: reduce,
          foreground: foreground, lowPower: low);
    expect(frame(clear).fallingSnow, lessThan(.1));
    expect(frame(clear).settledSnow, greaterThan(.7));
    expect(frame(cloudy).fallingSnow, greaterThan(frame(clear).fallingSnow));
    expect(frame(clear, day: false).fallingSnow, greaterThan(frame(clear).fallingSnow));
    expect(frame(cloudy, low: true).fallingSnow, lessThan(frame(cloudy).fallingSnow));
    expect(frame(cloudy, reduce: true).motionScale, 0);
    expect(frame(cloudy, reduce: true).settledSnow, greaterThan(0));
    expect(frame(cloudy, foreground: false).fallingSnow, 0);
    expect(clear.conditions, LakeConditions.clear);
    final celebration = SeasonalVisualInputs.fromSeason(at(2027, 1, 1),
      weather: clear, daytime: false, reducedMotion: false, foreground: true);
    expect(celebration.fallingSnow, 0);
    expect(celebration.confetti, greaterThan(0));
    expect(celebration.fireworks, greaterThan(0));
    final off = SeasonalVisualInputs.fromSeason(SeasonalExperience.normal,
      weather: clear, daytime: false, reducedMotion: false, foreground: true);
    expect(off.motionScale, 0);
    expect(off.fireworks, 0);
  });

  testWidgets('minute boundary and resume recompute; no live clock after unsubscribe',
      (tester) async {
    var now = DateTime(2026, 12, 26, 23, 59, 59);
    final clock = SeasonalExperienceClock(now: () => now);
    var changes = 0;
    void changed() { changes++; }
    clock.addListener(changed);
    clock.didChangeAppLifecycleState(AppLifecycleState.resumed);
    final before = changes;
    expect(clock.current.shelf, SeasonalShelfKind.christmas);
    now = DateTime(2026, 12, 27);
    await tester.pump(const Duration(seconds: 1));
    expect(changes, greaterThan(before));
    expect(clock.current.shelf, SeasonalShelfKind.newYear);
    clock.didChangeAppLifecycleState(AppLifecycleState.paused);
    final pausedChanges = changes;
    now = DateTime(2027, 1, 4);
    await tester.pump(const Duration(minutes: 2));
    expect(changes, pausedChanges);
    clock.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(changes, greaterThan(pausedChanges));
    expect(clock.current.active, isFalse);
    clock.removeListener(changed);
    clock.dispose();
  });

  test('seasonal experience defaults on and persists opt-out', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences.instance;
    await prefs.init();
    expect(prefs.seasonalExperience, isTrue);
    await prefs.setSeasonalExperience(false);
    await prefs.init();
    expect(prefs.seasonalExperience, isFalse);
    await prefs.setSeasonalExperience(true);
    await prefs.init();
    expect(prefs.seasonalExperience, isTrue);
  });
}
