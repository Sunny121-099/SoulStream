import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/lake_sky.dart';

void main() {
  const greenwich = (latitude: 51.48, longitude: 0.0);
  const calcutta = (latitude: 22.57, longitude: 88.36);

  test('real location and instant determine dawn and the solar arc', () {
    LakeSky at(int hour, [int minute = 0]) => LakeSky.at(
      DateTime.utc(2026, 3, 20, hour, minute), coordinates: greenwich);
    expect(at(4).phase, LakeDayPhase.night);
    expect(at(4).sun, isNull);
    expect(at(5, 45).phase, LakeDayPhase.dawn);
    expect(at(5, 45).sun, isNull);
    expect(at(5, 45).twilight, greaterThan(at(4).twilight));
    expect(at(9).sun, isNotNull);
    expect(at(12).sun!.altitude, greaterThan(at(9).sun!.altitude));
    expect(at(9).sun!.azimuth, lessThan(at(12).sun!.azimuth));
    expect(at(16).sun!.azimuth, greaterThan(at(12).sun!.azimuth));
    expect(at(18, 30).phase, LakeDayPhase.dusk);
    expect(at(22).sun, isNull);
    final sameInstant = DateTime.utc(2026, 3, 20, 4);
    expect(LakeSky.at(sameInstant, coordinates: calcutta).sun, isNotNull);
  });

  test('real coordinates produce changing hourly sky and independent moon', () {
    final samples = [
      for (var h = 0; h < 24; h++)
        LakeSky.at(DateTime.utc(2026, 3, 3, h), coordinates: greenwich),
    ];
    final signatures = samples.map((s) => [
      s.daylight.toStringAsFixed(5), s.ambient.toStringAsFixed(5),
      s.warmthTone.toStringAsFixed(5), s.sun?.azimuth, s.moon?.azimuth,
    ].join(':')).toSet();
    expect(signatures, hasLength(24));
    final seen = samples.where((s) => s.moon != null).toList();
    expect(seen.length, greaterThan(2));
    expect(seen.first.moon, isNot(seen.last.moon));
    // At the next new moon it need not be above the horizon at night.
    expect(
      LakeSky.at(DateTime.utc(2026, 3, 19, 23), coordinates: greenwich).moon,
      isNull,
    );
  });

  test('missing location uses available same-day solar times or a clock palette', () {
    final generic = LakeSky.at(DateTime(2026, 3, 20, 6));
    expect(generic.phase, LakeDayPhase.dawn);
    expect(generic.sun, isNull);
    expect(generic.moon, isNull);
    final lateRise = LakeSky.at(DateTime(2026, 3, 20, 6),
      sunrise: DateTime(2026, 3, 20, 8),
      sunset: DateTime(2026, 3, 20, 20));
    expect(lateRise.phase, LakeDayPhase.night);
    final outdated = LakeSky.at(DateTime(2026, 3, 20, 6),
      sunrise: DateTime(2026, 3, 19, 8),
      sunset: DateTime(2026, 3, 19, 20));
    expect(outdated.phase, generic.phase);
    expect(LakeSky.at(DateTime(2026, 3, 20, 12)).phase, LakeDayPhase.day);
    expect(LakeSky.at(DateTime(2026, 3, 20, 18)).phase, LakeDayPhase.dusk);
  });

  test('overcast keeps ambient light but suppresses the hard disc', () {
    expect(lakeCloudHaze(weatherCode: 0, cloudCover: 0), 0);
    expect(lakeDirectLight(lakeCloudHaze(weatherCode: 0, cloudCover: 0)), 1);
    expect(lakeCloudHaze(weatherCode: 2), .25);
    expect(lakeDirectLight(lakeCloudHaze(weatherCode: 3)), lessThan(.02));
    expect(lakeDirectLight(lakeCloudHaze(cloudCover: 100)), 0);
  });

  test('solar light progresses smoothly across successive dawn minutes', () {
    const location = (latitude: 24.83, longitude: 92.78);
    final morning = DateTime.utc(2026, 12, 18);
    DateTime? rise;
    var below = false;
    for (var minute = 0; minute < 1440; minute++) {
      final clock = morning.add(Duration(minutes: minute));
      final altitude = LakeSky.at(clock, coordinates: location).solarAltitude!;
      if (below && altitude >= -.833) {
        rise = clock;
        break;
      }
      below = altitude < -.833;
    }
    expect(rise, isNotNull);
    final sunrise = rise!;
    final lights = [
      for (var difference = -10; difference <= 5; difference++)
        LakeSky.at(sunrise.add(Duration(minutes: difference)), coordinates: location),
    ];
    for (var i = 1; i < lights.length; i++) {
      expect(lights[i].solarAltitude!, greaterThan(lights[i - 1].solarAltitude!));
      expect(lights[i].twilight, greaterThan(lights[i - 1].twilight));
      expect(lights[i].twilight - lights[i - 1].twilight, lessThan(.055));
      expect(lights[i].ambient, greaterThan(lights[i - 1].ambient));
    }
    expect(lights.last.twilight - lights.first.twilight, greaterThan(.08));
  });

  test('cloud travels left to right and wraps only offscreen', () {
    const width = .48;
    double left(double t, [int turns = 1]) =>
        lakeCloudOffset(initial: .04, width: width, turns: turns, elapsed: t);
    expect(left(0), closeTo(.04, 1e-9));
    expect(left(.27), greaterThan(left(.26)));
    expect(left(.53), greaterThan(left(.52)));
    expect(left(.12, 2) - left(.10, 2), greaterThan(left(.12) - left(.10)));
    var wraps = 0;
    for (var i = 1; i <= 1000; i++) {
      final previous = left((i - 1) / 1000);
      final next = left(i / 1000);
      if (next < previous) {
        expect(previous, greaterThan(1));
        expect(next + width, lessThan(0));
        wraps++;
      }
    }
    expect(wraps, 1);
    expect(left(1), closeTo(left(0), 1e-9));
  });
}
