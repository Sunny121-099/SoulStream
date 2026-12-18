import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/widgets/samsung_weather_canvas.dart';

void main() {
  test('weather clock defaults to AM/PM and keeps minutes padded', () {
    expect(formatWeatherBannerClock(DateTime(2026, 1, 1, 0, 5)), '12:05 AM');
    expect(formatWeatherBannerClock(DateTime(2026, 1, 1, 1, 2)), '1:02 AM');
    expect(formatWeatherBannerClock(DateTime(2026, 1, 1, 12, 5)), '12:05 PM');
    expect(formatWeatherBannerClock(DateTime(2026, 1, 1, 21, 5)), '9:05 PM');
  });

  test('24-hour weather clock pads hours and minutes and omits AM/PM', () {
    String time(int hours, int minutes) => formatWeatherBannerClock(
      DateTime(2026, 1, 1, hours, minutes), use24Hour: true);
    expect(time(0, 5), '00:05');
    expect(time(1, 2), '01:02');
    expect(time(12, 5), '12:05');
    expect(time(21, 5), '21:05');
  });

  testWidgets('live Home clock updates without changing scene time', (tester) async {
    SharedPreferences.setMockInitialValues({'weather_clock_24_hour_v1': true});
    final atmosphere = WeatherAtmosphere.instance;
    final fixedTime = DateTime(2026, 1, 1, 21, 5);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(
          children: [
            SamsungWeatherBanner(
              onSearch: () {},
              sceneClock: () => fixedTime,
            ),
          ],
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('21:05'), findsOneWidget);

    await atmosphere.setUse24HourClock(false);
    await tester.pump();
    expect(find.text('9:05 PM'), findsOneWidget);
    expect(find.text('21:05'), findsNothing);
    expect(atmosphere.effectiveClock(fixedTime), fixedTime);
    expect(
      (await SharedPreferences.getInstance()).getBool('weather_clock_24_hour_v1'),
      isFalse,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
