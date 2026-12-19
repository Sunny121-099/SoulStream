import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/lake_sky.dart';
import 'package:soulstream/models/lake_weather.dart';
import 'package:soulstream/models/weather_mood.dart';
import 'package:soulstream/widgets/home_lake_backdrop.dart';

void main() {
  test('Home feed keeps distinct dark palettes at dawn, day and rainy night', () {
    final clear = LakeWeather.forReport(WeatherData.fromWmoCode(
      temperature: 25, code: 0, cityName: '',
    ));
    final wet = LakeWeather.forReport(WeatherData.fromWmoCode(
      temperature: 17, code: 63, cityName: '', cloudCover: 98,
    ));
    HomeLakePalette palette(int hour, LakeWeather weather) =>
      HomeLakePalette.fromScene(LakeSky.at(DateTime(2026, 12, 18, hour)), weather);
    final dawn = palette(6, clear), noon = palette(12, clear), night = palette(21, wet);
    expect({dawn.feed, noon.feed, night.feed}, hasLength(3));
    expect({dawn.surface, noon.surface, night.surface}, hasLength(3));
    for (final result in [dawn, noon, night]) {
      expect(result.feed, isNot(Colors.black));
      expect(result.feed.computeLuminance(), lessThan(.09));
      expect(result.surface.computeLuminance(), lessThan(.12));
      expect(result.feedGradient.colors.first, result.edge);
      expect(result.feedGradient.colors.last, result.feed);
    }
  });

  testWidgets('Home seam introduces no space or changed scroll geometry', (tester) async {
    const header = ValueKey('fixture-header');
    const section = ValueKey('fixture-first-music');
    final palette = HomeLakePalette.fromScene(
      LakeSky.at(DateTime(2026, 12, 18, 12)), LakeWeather.neutral);
    Future<(Rect, Rect)> layout(HomeLakePalette? colors) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: HomeLakeFeedView(
        palette: colors,
        banner: const SizedBox(key: header, height: 147),
        feed: HomeLakeSection(palette: colors, child: const Padding(
          padding: EdgeInsets.only(top: 4),
          child: SizedBox(key: section, height: 1350),
        )),
      ))));
      final headerRect = tester.getRect(find.byKey(header));
      final feedRect = tester.getRect(find.byKey(const ValueKey('home-weather-feed')));
      expect(feedRect.top, headerRect.bottom);
      expect(tester.getTopLeft(find.byKey(section)).dy, feedRect.top + 4);
      return (headerRect, feedRect);
    }
    expect(await layout(palette), await layout(null));
    await tester.pumpWidget(const SizedBox());
  });
}
