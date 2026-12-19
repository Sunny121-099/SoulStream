import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/weather_mood.dart';
import 'package:soulstream/models/lake_sky.dart';
import 'package:soulstream/widgets/samsung_weather_canvas.dart';

typedef _Moment = ({String label, int hour, int minute});
typedef _LightSample = ({double red, double green, double blue});

void main() {
  testWidgets('render 24 hourly views and four key moments using the Home banner',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      final root = Platform.environment['FLUTTER_ROOT'];
      if (root == null) return;
      final assets = '$root/bin/cache/artifacts/material_fonts';
      for (final family in ['Roboto', 'MaterialIcons']) {
        final loader = FontLoader(family);
        final names = family == 'Roboto' ? ['Roboto-Regular.ttf', 'Roboto-Bold.ttf',
          'Roboto-Thin.ttf', 'Roboto-Black.ttf'] : ['MaterialIcons-Regular.otf'];
        for (final name in names) {
          final file = File('$assets/$name');
          if (file.existsSync()) {
            loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
          }
        }
        await loader.load();
      }
    });

    const moments = <_Moment>[
      (label: 'Dawn', hour: 5, minute: 55),
      (label: 'Midday', hour: 11, minute: 30),
      (label: 'Dusk', hour: 16, minute: 35),
      (label: 'Night', hour: 20, minute: 30),
    ];
    const offset = Duration(hours: 5, minutes: 30);
    // The CI render step runs with TZ=Asia/Kolkata so displayed clock and
    // actual astronomical instant both match the sample fixture.
    DateTime clock(_Moment m) => DateTime.utc(2026, 12, 18, m.hour, m.minute)
        .subtract(offset).toLocal();
    expect(clock(moments.first).timeZoneOffset, offset);
    const reference = (latitude: 24.83, longitude: 92.78);
    final sampleKeys = [for (final _ in moments) GlobalKey()];

    Future<_LightSample> sample(GlobalKey key, {double x0 = .68,
        double x1 = .91, double y0 = .30, double y1 = .52}) async {
      final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage();
      try {
        final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        var r = 0, g = 0, b = 0, n = 0;
        for (var y = (image.height * y0).round(); y < image.height * y1; y++) {
          for (var x = (image.width * x0).round(); x < image.width * x1; x++) {
            final i = (y * image.width + x) * 4;
            r += rgba.getUint8(i);
            g += rgba.getUint8(i + 1);
            b += rgba.getUint8(i + 2);
            n++;
          }
        }
        return (red: r / n, green: g / n, blue: b / n);
      } finally {
        image.dispose();
      }
    }

    Future<void> render(List<_Moment> points, int columns, String filename,
        {List<GlobalKey>? keys, List<int>? cloudCovers,
        List<WeatherData>? reports}) async {
      final key = GlobalKey();
      final theme = ThemeData.dark(useMaterial3: true);
      await tester.pumpWidget(MaterialApp(
        theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: 'Roboto')),
        home: MediaQuery(
          data: MediaQueryData(size: tester.view.physicalSize, disableAnimations: true),
          child: Scaffold(body: SingleChildScrollView(
            child: RepaintBoundary(
              key: key,
              child: ColoredBox(
                color: const Color(0xff0c111a),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(children: [
                    const Text('SoulStream  |  Local sky design reference',
                        style: TextStyle(fontSize: 22)),
                    const Text('Silchar area sample • 18 December 2026 • IST • Illustrative landscape'),
                    for (var row = 0; row < points.length ~/ columns; row++)
                      Row(children: [
                        for (var column = 0; column < columns; column++)
                          Expanded(child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (points[row * columns + column].label.isNotEmpty)
                                  Text(points[row * columns + column].label),
                                RepaintBoundary(
                                  key: keys?[row * columns + column],
                                  child: SamsungWeatherBanner(
                                    onSearch: () {},
                                    compactHomeHeader: true,
                                    localLakeScene: true,
                                    sceneCoordinates: reference,
                                    sceneCloudCover: cloudCovers?[row * columns + column],
                                    sceneWeather: reports?[row * columns + column],
                                    sceneClock: () => clock(points[row * columns + column]),
                                  ),
                                ),
                              ],
                            ),
                          )),
                      ]),
                  ]),
                ),
              ),
            ),
          )),
        ),
      ));
      await tester.pump();
      final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
      await tester.runAsync(() async {
        final image = await box.toImage();
        try {
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          Directory('build/lake-day').createSync(recursive: true);
          File('build/lake-day/$filename.png')
              .writeAsBytesSync(png!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
    }

    await render(moments, 2, 'SoulStream-Four-Key-Moments', keys: sampleKeys);
    final samples = (await tester.runAsync(() async =>
        Future.wait(sampleKeys.map(sample))))!;
    double luma(_LightSample s) => .2126 * s.red + .7152 * s.green + .0722 * s.blue;
    expect(luma(samples[1]) - luma(samples[3]), greaterThan(45),
      reason: 'The actual midday illustration must be much brighter than night.');
    final dawnDusk = (samples[0].red - samples[2].red).abs() +
        (samples[0].green - samples[2].green).abs() +
        (samples[0].blue - samples[2].blue).abs();
    expect(dawnDusk, greaterThan(27),
      reason: 'The actual dawn and dusk palettes must differ in the sky region.');

    await render([
      for (var hour = 0; hour < 24; hour++) (label: '', hour: hour, minute: 0),
    ], 4, 'SoulStream-24-Hour-Sky');
    await render(const [
      (label: 'Clear midday', hour: 11, minute: 30),
      (label: 'Overcast midday', hour: 11, minute: 30),
    ], 2, 'SoulStream-Clear-and-Cloudy', cloudCovers: [0, 95]);
    await tester.pumpWidget(const SizedBox());
    tester.view.physicalSize = const Size(780, 830);
    await render(moments, 2, 'SoulStream-Near-Shore-Phone-Width');

    final weatherKeys = [for (var i = 0; i < 8; i++) GlobalKey()];
    final cases = [
      (label: 'Clear sun', code: 0, temperature: 26.0, clouds: 8, wind: 8.0),
      (label: 'Overcast', code: 3, temperature: 20.0, clouds: 95, wind: 10.0),
      (label: 'Rain', code: 63, temperature: 17.0, clouds: 98, wind: 17.0),
      (label: 'Thunderstorm', code: 95, temperature: 19.0, clouds: 99, wind: 46.0),
      (label: 'Cold and dry', code: 1, temperature: 5.0, clouds: 28, wind: 8.0),
      (label: 'Snow report', code: 73, temperature: -2.0, clouds: 91, wind: 12.0),
      (label: 'Wind', code: 2, temperature: 16.0, clouds: 44, wind: 42.0),
      (label: 'Fog', code: 45, temperature: 10.0, clouds: 91, wind: 7.0),
    ];
    await render([
      for (final row in cases) (label: row.label, hour: 11, minute: 30),
    ], 2, 'SoulStream-Weather-Conditions-Review', keys: weatherKeys, reports: [
      for (final row in cases) WeatherData.fromWmoCode(
        temperature: row.temperature, apparentTemperature: row.temperature,
        code: row.code, cityName: '',
        now: clock((label: row.label, hour: 11, minute: 30)),
        cloudCover: row.clouds, windSpeed: row.wind, isDay: true,
        placeType: WeatherPlaceType.lake,
      ),
    ]);
    final weatherColors = (await tester.runAsync(() async =>
        Future.wait(weatherKeys.map(sample))))!;
    expect(luma(weatherColors[1]) - luma(weatherColors[3]), greaterThan(20),
      reason: 'Actual overcast art should read brighter than thunderstorm art.');
    expect(luma(weatherColors[2]) - luma(weatherColors[3]), greaterThan(8),
      reason: 'Storm cloud tone should not reuse the exact ordinary-rain brightness.');

    // Compute the visible horizon crossing for the fixture's coordinates and
    // instant. This is not a global or production hard-coded sunrise time.
    final dayStart = clock((label: '', hour: 0, minute: 0));
    DateTime? sunrise;
    var below = false;
    for (var minute = 0; minute < 1440; minute++) {
      final moment = dayStart.add(Duration(minutes: minute));
      final altitude = LakeSky.at(moment, coordinates: reference).solarAltitude!;
      if (below && altitude >= -.833) {
        sunrise = moment;
        break;
      }
      below = altitude < -.833;
    }
    expect(sunrise, isNotNull);
    final sunriseInstant = sunrise!;
    final offsets = [-10, -5, 0, 5];
    final dawnKeys = [for (final _ in offsets) GlobalKey()];
    tester.view.physicalSize = const Size(780, 830);
    await render([
      for (final offset in offsets)
        (
          label: offset == 0 ? 'Approx. sunrise' : '${offset > 0 ? '+' : ''}$offset minutes',
          hour: sunriseInstant.add(Duration(minutes: offset)).hour,
          minute: sunriseInstant.add(Duration(minutes: offset)).minute,
        ),
    ], 2, 'SoulStream-Dawn-Minutes', keys: dawnKeys);
    Future<List<_LightSample>> dawnRegion(double x0, double x1, double y0, double y1) async =>
        (await tester.runAsync(() async => Future.wait(dawnKeys.map((key) =>
          sample(key, x0: x0, x1: x1, y0: y0, y1: y1)))))!;
    double difference(_LightSample a, _LightSample b) =>
        (a.red - b.red).abs() + (a.green - b.green).abs() + (a.blue - b.blue).abs();
    final skyReadings = await dawnRegion(.19, .35, .33, .51);
    final waterReadings = await dawnRegion(.43, .66, .62, .73);
    final grassReadings = await dawnRegion(.18, .38, .86, .94);
    expect(difference(skyReadings.first, skyReadings.last), greaterThan(7));
    expect(difference(waterReadings.first, waterReadings.last), greaterThan(4));
    expect(difference(grassReadings.first, grassReadings.last), greaterThan(2));
    for (var i = 1; i < skyReadings.length; i++) {
      expect(difference(skyReadings[i - 1], skyReadings[i]), greaterThan(.75));
    }

    // Subset of the actual Home layouts at narrow phone size, without
    // claiming installation or physical-device verification.
    final reviewKeys = [for (var i = 0; i < 4; i++) GlobalKey()];
    final clearReport = WeatherData.fromWmoCode(
      temperature: 26, code: 0, cityName: '', placeType: WeatherPlaceType.lake);
    final rainReport = WeatherData.fromWmoCode(
      temperature: 17, code: 63, cityName: '', cloudCover: 98,
      windSpeed: 17, placeType: WeatherPlaceType.lake);
    final stormReport = WeatherData.fromWmoCode(
      temperature: 19, code: 95, cityName: '', cloudCover: 99,
      windSpeed: 46, placeType: WeatherPlaceType.lake);
    await render(const [
      (label: '11:30 AM · clear', hour: 11, minute: 30),
      (label: 'Rain', hour: 11, minute: 30),
      (label: 'Thunderstorm', hour: 11, minute: 30),
      (label: '8:30 PM · clear', hour: 20, minute: 30),
    ], 2, 'SoulStream-Foreground-Phone-Review', keys: reviewKeys,
      reports: [clearReport, rainReport, stormReport, clearReport]);
    final bank = (await tester.runAsync(() async => Future.wait(reviewKeys.map((key) =>
      sample(key, x0: .21, x1: .38, y0: .89, y1: .96)))))!;
    expect(luma(bank.first), greaterThan(26),
      reason: 'The day bank must be visible in the real compact Home banner.');
    expect(luma(bank[2]), greaterThan(10),
      reason: 'Dark storm foreground must still show the shore.');
    expect(luma(bank[3]), greaterThan(10),
      reason: 'Night foreground must preserve dim but readable shapes.');
    await tester.pumpWidget(const SizedBox());


  });
}
