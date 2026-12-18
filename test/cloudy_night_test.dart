import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/app_haptics.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/widgets/cloudy_night.dart';
import 'package:soulstream/widgets/samsung_weather_canvas.dart';
import 'package:soulstream/widgets/soulstream_logo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('small weather details repeat continuously and never flash', () {
    const turn = math.pi * 2;
    for (final seed in [.13, .77, .93]) {
      final twinkle = CloudyNightMotion.starAlpha(0, seed, .6);
      final glow = CloudyNightMotion.fireflyGlow(0, seed);
      final bend = CloudyNightMotion.grassBend(0, seed, 12);
      expect(CloudyNightMotion.starAlpha(turn, seed, .6), closeTo(twinkle, 1e-9));
      expect(CloudyNightMotion.fireflyGlow(turn, seed), closeTo(glow, 1e-9));
      expect(CloudyNightMotion.grassBend(turn, seed, 12), closeTo(bend, 1e-9));
      for (var i = 0; i < 24; i++) {
        final angle = turn * i / 24;
        expect(CloudyNightMotion.starAlpha(angle, seed, .6), inInclusiveRange(.53, .67));
        expect(CloudyNightMotion.fireflyGlow(angle, seed), inInclusiveRange(.24, .81));
        expect(CloudyNightMotion.grassBend(angle, seed, 12).abs(), lessThanOrEqualTo(1.8));
      }
    }
    expect(CloudyNightMotion.grassBend(0, .8, 12),
        isNot(CloudyNightMotion.grassBend(math.pi / 4, .8, 12)));
  });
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
          cloudyNightPreview: true),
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
    await tester.pump(const Duration(seconds: 6));
    expect(animation.value, closeTo(.25, .001));
    await tester.pump(const Duration(seconds: 18));
    expect(animation.value, closeTo(0, .001));
    scroll.jumpTo(190);
    await tester.pump();
    final hidden = animation.value;
    await tester.pump(const Duration(seconds: 4));
    expect(animation.value, hidden);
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
