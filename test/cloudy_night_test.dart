import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/lake_sky.dart';
import 'package:soulstream/services/app_haptics.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/widgets/cloudy_night.dart';
import 'package:soulstream/widgets/samsung_weather_canvas.dart';
import 'package:soulstream/widgets/soulstream_logo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late WeatherAtmosphere atmosphere;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    atmosphere = WeatherAtmosphere.instance;
    atmosphere.setOnHomeTab(true);
    atmosphere.setOverlayPaused(false);
  });

  Future<void> show(WidgetTester tester,
      {ScrollController? scroll,
      bool reduced = false,
      bool overlay = false,
      bool live = false,
      DateTime Function()? sceneClock,
      VoidCallback? search}) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final page = Scaffold(
        body: ListView(controller: scroll, padding: EdgeInsets.zero, children: [
      SamsungWeatherBanner(
          onSearch: search ?? () {},
          compactHomeHeader: true,
          cloudyNightPreview: !live,
          localLakeScene: live,
          sceneClock: sceneClock),
      const SizedBox(height: 1600),
    ]));
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
      data: MediaQueryData(
          size: const Size(360, 800), disableAnimations: reduced),
      child: overlay ? WeatherAtmosphereOverlay(child: page) : page,
    )));
    await tester.pump();
  }

  Animation<double> clock(WidgetTester tester) =>
      tester.widget<CloudyNightScene>(find.byType(CloudyNightScene)).phase;

  test('weather clock formats midnight, noon and PM without changing scene time', () {
    expect(formatWeatherBannerClock(DateTime(2026, 3, 20)), '12:00 AM');
    expect(formatWeatherBannerClock(DateTime(2026, 3, 20, 12)), '12:00 PM');
    expect(formatWeatherBannerClock(DateTime(2026, 3, 20, 17, 5)), '5:05 PM');
    expect(formatWeatherBannerClock(DateTime(2026, 3, 20, 6, 9)), '6:09 AM');
  });

  testWidgets('Home lake uses the local clock without inventing weather or bodies',
      (tester) async {
    atmosphere.setPreset(WeatherScenePreset.live);
    await show(tester, live: true, reduced: true,
      sceneClock: () => DateTime(2026, 3, 20, 12));
    final day = tester.widget<CloudyNightScene>(find.byType(CloudyNightScene));
    expect(day.sky.phase, LakeDayPhase.day);
    expect(day.sky.sun, isNull);
    expect(day.cloudDrift, isA<AlwaysStoppedAnimation<double>>());
    expect(find.text('12:00 PM'), findsOneWidget);
    expect(find.text('Cloudy night'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Preview is local to the header, including during a live storm',
      (tester) async {
    final preset = atmosphere.preset;
    addTearDown(() => atmosphere.setPreset(preset));
    atmosphere.setPreset(WeatherScenePreset.thunderstorm);
    var searches = 0;
    await show(tester, overlay: true, search: () => searches++);
    expect(atmosphere.preset, WeatherScenePreset.thunderstorm);
    expect(find.text('Cloudy night'), findsOneWidget);
    expect(find.byType(SoulStreamLogo), findsOneWidget);
    final header = tester.getRect(find.byType(SamsungWeatherBanner));
    final logo = tester.getRect(find.byType(SoulStreamLogo));
    expect(header.contains(logo.center), isTrue);
    final search = find.byTooltip('Search songs or artists');
    expect(
        tester.getRect(search).overlaps(Rect.fromCenter(
            center: logo.center,
            width: logo.width * .55,
            height: logo.height * .55)),
        isFalse);
    final clip = tester
        .widgetList<ClipPath>(find.byType(ClipPath))
        .map((w) => w.clipper?.getClip(const Size(360, 800)))
        .whereType<Path>();
    expect(
        clip.any((p) =>
            !p.contains(header.center) && p.contains(const Offset(150, 520))),
        isTrue);
    await tester.tap(search);
    await tester.pump();
    expect(searches, 1);
    atmosphere.setPreset(WeatherScenePreset.hotNoon);
    await tester.pump();
    expect(find.text('Cloudy night'), findsOneWidget);
    expect(atmosphere.preset, WeatherScenePreset.hotNoon);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Drift loops, pauses when scrolled away or covered, then resumes',
      (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await show(tester, scroll: scroll);
    final animation = clock(tester);
    final clouds = tester.widget<CloudyNightScene>(find.byType(CloudyNightScene)).cloudDrift;
    await tester.pump(const Duration(seconds: 6));
    expect(clouds.value, closeTo(.01, .001));
    expect(animation.value, closeTo(.25, .001));
    await tester.pump(const Duration(seconds: 18));
    expect(animation.value, closeTo(0, .001));
    scroll.jumpTo(190);
    await tester.pump();
    final hidden = animation.value;
    final hiddenClouds = clouds.value;
    await tester.pump(const Duration(seconds: 4));
    expect(animation.value, hidden);
    expect(clouds.value, hiddenClouds);
    scroll.jumpTo(0);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(animation.value, greaterThan(hidden));
    atmosphere.setOnHomeTab(false);
    await tester.pump();
    final paused = animation.value;
    await tester.pump(const Duration(seconds: 4));
    expect(animation.value, paused);
    atmosphere.setOnHomeTab(true);
    atmosphere.setOverlayPaused(true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(animation.value, paused);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'OS and SoulStream reduced motion keep the same complete still scene',
      (tester) async {
    await show(tester, reduced: true);
    expect(clock(tester), isA<AlwaysStoppedAnimation<double>>());
    await tester.pump(const Duration(seconds: 3));
    expect(clock(tester).value, 0);
    expect(find.byType(SoulStreamLogo), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await AppHaptics().setFluidMotion(false);
    addTearDown(() => AppHaptics().setFluidMotion(true));
    await show(tester);
    expect(clock(tester), isA<AlwaysStoppedAnimation<double>>());
    await tester.pumpWidget(const SizedBox());
  });
}
