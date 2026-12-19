import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/lake_weather.dart';
import 'package:soulstream/models/weather_mood.dart';
import 'package:soulstream/services/app_logo_service.dart';
import 'package:soulstream/widgets/soulstream_logo.dart';
import 'package:soulstream/widgets/cloudy_night.dart';
import 'package:soulstream/widgets/samsung_weather_canvas.dart';

WeatherData report(int code, {double temperature = 18, int clouds = 0,
  double wind = 0, bool fallback = false}) => WeatherData.fromWmoCode(
    code: code, temperature: temperature, cityName: '', windSpeed: wind,
    cloudCover: clouds, isFallback: fallback, isDay: true,
    placeType: WeatherPlaceType.lake,
  );

void main() {
  test('Snow is limited to explicit WMO snow and snow shower codes', () {
    const allowed = [71, 73, 75, 77, 85, 86];
    for (var code = 0; code < 100; code++) {
      final w = report(code, temperature: 0);
      expect(LakeWeather.forReport(w).snowing, allowed.contains(code), reason: 'WMO $code');
      expect(w.effectType() == WeatherEffectType.snow, allowed.contains(code), reason: 'WMO $code');
    }
    expect(LakeWeather.forReport(report(63, temperature: -1)).raining, isTrue);
    expect(LakeWeather.forReport(report(67, temperature: -2)).raining, isTrue);
  });

  test('Cold, wind, thunder, fog and unavailable have distinct states', () {
    expect(LakeWeather.forReport(null), LakeWeather.neutral);
    expect(LakeWeather.forReport(report(73, fallback: true)), LakeWeather.neutral);
    final cold = LakeWeather.forReport(report(1, temperature: 3));
    expect(cold.conditions, LakeConditions.cold);
    expect(cold.sweater, isTrue);
    expect(cold.snowing, isFalse);
    final wind = LakeWeather.forReport(report(2, wind: 40));
    expect(wind.conditions, LakeConditions.wind);
    expect(wind.umbrella, isTrue);
    final thunder = LakeWeather.forReport(report(99, wind: 50));
    expect(thunder.thunder, isTrue);
    expect(thunder.umbrella, isTrue);
    final haze = LakeWeather.forReport(report(45, clouds: 90));
    expect(haze.conditions, LakeConditions.fog);
    expect(haze.raining, isFalse);
    expect(LakeWeather.forReport(report(3, clouds: 91)).conditions, LakeConditions.overcast);
    expect(report(3, clouds: 91).conditionName, 'Overcast');
    expect(report(2).conditionName, 'Partly Cloudy');
  });

  testWidgets('Home hero uses the actual weather profile and can hold motion still',
      (tester) async {
    final fixtures = [
      (report(0), LakeConditions.clear, SoulFace.sunny),
      (report(63), LakeConditions.rain, SoulFace.sheltered),
      (report(73, temperature: -2), LakeConditions.snow, SoulFace.chilly),
      (report(0, temperature: 4), LakeConditions.cold, SoulFace.chilly),
      (report(2, wind: 46), LakeConditions.wind, SoulFace.squint),
      (report(95, wind: 46), LakeConditions.thunder, SoulFace.squint),
    ];
    for (final (weather, expected, face) in fixtures) {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(400, 800), disableAnimations: true),
          child: Scaffold(body: SamsungWeatherBanner(
            onSearch: () {}, localLakeScene: true, compactHomeHeader: true,
            sceneWeather: weather, sceneClock: () => DateTime(2026, 12, 18, 11, 30),
          )),
        ),
      ));
      await tester.pump();
      final scene = tester.widget<CloudyNightScene>(find.byType(CloudyNightScene));
      expect(scene.weather.conditions, expected);
      expect(weather.placeType, WeatherPlaceType.lake);
      expect(find.text('Feels ${weather.temperature.round()}°C'), findsOneWidget);
      expect(find.textContaining('°C •'), findsNothing);
      expect(tester.widget<SoulStreamLogo>(find.byType(SoulStreamLogo)).face, face);
      expect(scene.phase, isA<AlwaysStoppedAnimation<double>>());
      expect(scene.cloudDrift, isA<AlwaysStoppedAnimation<double>>());
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
  });
}
