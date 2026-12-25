import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/weather_mood.dart';
import 'package:soulstream/screens/auto_tab_screen.dart';
import 'package:soulstream/screens/india_music_screen.dart';
import 'package:soulstream/screens/library_screen.dart';
import 'package:soulstream/screens/listening_dashboard_screen.dart';
import 'package:soulstream/services/soul_ai_service.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/widgets/design_effects.dart';
import 'package:soulstream/widgets/samsung_weather_canvas.dart';
import 'package:soulstream/widgets/soul_refresh_stage.dart';
import 'package:soulstream/widgets/soulstream_logo.dart';
import 'package:soulstream/widgets/track_slider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WeatherData & Samsung Weather greetings', () {
    test('round-trips optional local conditions without inventing readings',
        () {
      final metrics = WeatherMetric.read({
        'us_aqi': 156,
        'uv_index': 4.5,
        'relative_humidity_2m': 85,
        'wind_speed_10m': 32.1,
        'dew_point_2m': 25,
        'pressure_msl': 1012,
        'visibility': 8100,
        'unused': 50,
      });
      final weather = WeatherData.fromWmoCode(
        temperature: 27,
        code: 1,
        cityName: 'Example',
        metrics: metrics,
      );
      expect(WeatherData.fromJson(weather.toJson()).metrics, metrics);
      expect(metrics.length, 7);
      expect(WeatherMetric.listeningHint(metrics), 'indoor chill');
      expect(
          WeatherMetric.visibility.format(metrics[WeatherMetric.visibility]!),
          '8.1 km');
      expect(WeatherData.fromJson(weather.toJson()..remove('metrics')).metrics,
          isEmpty);
    });
    test('generates cold, hot noon, rain, snow, and night greetings', () {
      final cold = WeatherData.fromWmoCode(
        temperature: 9.0,
        code: 0,
        cityName: 'Shillong',
        isDay: true,
        now: DateTime(2026, 12, 2, 13),
      );
      expect(cold.effectType(DateTime(2026, 12, 2, 13)),
          WeatherEffectType.coldFrost);
      expect(
          cold.smartGreeting(DateTime(2026, 12, 2, 13)), "It's cold out there");
      expect(
          cold.weatherFeeling(DateTime(2026, 12, 2, 13)), contains('Shillong'));

      final hot = WeatherData.fromWmoCode(
        temperature: 38.0,
        code: 0,
        cityName: 'Delhi',
        isDay: true,
        now: DateTime(2026, 12, 2, 13),
      );
      expect(
          hot.effectType(DateTime(2026, 12, 2, 13)), WeatherEffectType.hotSun);
      expect(hot.smartGreeting(DateTime(2026, 12, 2, 13)), 'Blazing hot noon');

      final snow = WeatherData.fromWmoCode(
        temperature: -2.0,
        code: 73,
        cityName: 'Gulmarg',
        isDay: true,
        now: DateTime(2026, 12, 2, 10),
      );
      expect(
          snow.effectType(DateTime(2026, 12, 2, 10)), WeatherEffectType.snow);
      expect(snow.smartGreeting(DateTime(2026, 12, 2, 10)),
          "It's snowing out there");

      final rain = WeatherData.fromWmoCode(
        temperature: 20.0,
        code: 63,
        cityName: 'Mumbai',
        isDay: true,
        now: DateTime(2026, 12, 2, 15),
      );
      expect(
          rain.effectType(DateTime(2026, 12, 2, 15)), WeatherEffectType.rain);
      expect(rain.smartGreeting(DateTime(2026, 12, 2, 15)),
          "It's raining out there");
    });

    test('celestialProgress advances smoothly across day and night', () {
      final data = WeatherData.fromWmoCode(
        temperature: 26.0,
        code: 0,
        cityName: 'Silchar',
        sunrise: DateTime(2026, 12, 2, 6, 0),
        sunset: DateTime(2026, 12, 2, 18, 0),
      );
      final morning = data.celestialProgress(DateTime(2026, 12, 2, 9, 0));
      final noon = data.celestialProgress(DateTime(2026, 12, 2, 12, 0));
      final afternoon = data.celestialProgress(DateTime(2026, 12, 2, 16, 0));
      expect(morning, closeTo(0.25, 0.02));
      expect(noon, closeTo(0.50, 0.02));
      expect(afternoon, greaterThan(noon));
    });

    testWidgets(
        'SamsungWeatherBanner and WeatherAtmosphereOverlay render cleanly',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      WeatherAtmosphere.instance.setPreset(WeatherScenePreset.snowy);
      addTearDown(
          () => WeatherAtmosphere.instance.setPreset(WeatherScenePreset.live));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: WeatherAtmosphereOverlay(
              child: ListView(
                children: [
                  SamsungWeatherBanner(onSearch: () {}),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('snow'), findsWidgets);
    });

    testWidgets('SoulTabScreen renders Mix, Time, Location, and Weather x Time',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: SoulTabScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Soul'), findsOneWidget);
      final verticalList = find.byType(Scrollable).first;
      expect(find.byKey(const Key('soul_section_mix')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('soul_section_time')),
        250,
        scrollable: verticalList,
      );
      expect(find.byKey(const Key('soul_section_time')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('soul_section_location')),
        250,
        scrollable: verticalList,
      );
      expect(find.byKey(const Key('soul_section_location')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('soul_section_weather')),
        250,
        scrollable: verticalList,
      );
      expect(find.byKey(const Key('soul_section_weather')), findsOneWidget);
    });

    test('SoulAiService differentiates rainy night from rainy day queries', () {
      final nightRain = WeatherData.fromWmoCode(
        temperature: 21,
        code: 63,
        cityName: 'Silchar',
        isDay: false,
        placeType: WeatherPlaceType.lake,
        now: DateTime(2026, 12, 2, 22, 30),
      );
      final dayRain = WeatherData.fromWmoCode(
        temperature: 24,
        code: 63,
        cityName: 'Silchar',
        isDay: true,
        placeType: WeatherPlaceType.cafe,
        now: DateTime(2026, 12, 2, 10, 0),
      );
      final ai = SoulAiService.instance;
      final nightPlan = ai.buildContextualPlan(
        weather: nightRain,
        clock: DateTime(2026, 12, 2, 22, 30),
        effect: WeatherEffectType.rain,
        favoriteArtists: const ['Arijit Singh'],
        topTrackTitles: const ['Kesariya'],
      );
      final dayPlan = ai.buildContextualPlan(
        weather: dayRain,
        clock: DateTime(2026, 12, 2, 10, 0),
        effect: WeatherEffectType.rain,
        favoriteArtists: const ['Arijit Singh'],
        topTrackTitles: const ['Kesariya'],
      );
      expect(nightPlan.weatherTimeSection.query,
          isNot(dayPlan.weatherTimeSection.query));
      expect(nightPlan.locationSection.title, contains('Lakeside'));
      expect(dayPlan.locationSection.title, contains('Cafe'));
    });

    testWidgets(
        'LibraryScreen shows experience cards, Downloads, Local Music, Playlists',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: LibraryScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Library'), findsOneWidget);
      final minutes = find.byKey(const Key('exp_card_minutes'));
      expect(find.descendant(of: minutes, matching: find.byType(SoulStreamLogo)),
          findsOneWidget);
      await tester.tap(minutes);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ListeningDashboardScreen), findsOneWidget);
      expect(find.text('Your listening experience'), findsOneWidget);
      expect(find.text('Listening time'), findsWidgets);
      expect(find.byType(DraggableScrollableSheet), findsNothing);
      Navigator.of(tester.element(find.byType(ListeningDashboardScreen))).pop();
      await tester.pump();
      // Material route reverse transition may exceed 400 ms. Wait until
      // the dashboard overlay no longer absorbs the Library tap.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(ListeningDashboardScreen, skipOffstage: false), findsNothing);
      final history = find.byTooltip('Listening history');
      await tester.ensureVisible(history);
      await tester.tap(history.hitTestable());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(DraggableScrollableSheet), findsOneWidget);
      Navigator.of(tester.element(find.byType(DraggableScrollableSheet))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Downloads'), findsOneWidget);
      expect(find.text('Local Music'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Playlists'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Playlists'), findsOneWidget);
      expect(find.text('New playlist'), findsOneWidget);
      expect(find.text('Liked Songs'), findsOneWidget);
    });

    testWidgets(
        'ErrorHumor, HomeSkeletonView, and multi-wave TrackSlider render cleanly',
        (tester) async {
      final lineA = ErrorHumor.nextFeedLine();
      final lineB = ErrorHumor.nextFeedLine();
      expect(lineA, isNotEmpty);
      expect(lineA, isNot(lineB));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Column(
              children: [
                const Expanded(child: HomeSkeletonView()),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TrackSlider(
                    position: 45,
                    maximum: 180,
                    playing: true,
                    enabled: true,
                    accentColor: const Color(0xFFE53935),
                    onSeek: (_) {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(HomeSkeletonView), findsOneWidget);
      expect(find.byType(TrackSlider), findsOneWidget);
    });
  });

  group('Soul mascot logo, interactive Home mascot & SoulRefreshWrapper', () {
    testWidgets('SoulStreamLogo renders every mascot mood cleanly',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Wrap(
              spacing: 8,
              children: [
                for (final mood in SoulMascotMood.values)
                  SoulStreamLogo(
                    size: 44,
                    mood: mood,
                    phase: 0.35,
                  ),
              ],
            ),
          ),
        ),
      );
      expect(find.byType(SoulStreamLogo), findsNWidgets(SoulMascotMood.values.length));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'SamsungWeatherBanner keeps the search control visible',
        (tester) async {
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: ListView(
              children: [
                SamsungWeatherBanner(
                  onSearch: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byType(SoulStreamLogo), findsNothing);
      expect(find.byIcon(Icons.location_searching_rounded), findsNothing);
      expect(find.byTooltip('Search songs or artists'), findsOneWidget);
    });

    testWidgets('Home places Quick Picks above the mood shortcut',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'home_shelves_cache_v6': jsonEncode({
          'signedIn': false,
          'savedAt': DateTime.now().millisecondsSinceEpoch,
          'quickPicks': [
            {'id': 'quick', 'youtubeVideoId': 'quick', 'title': 'Quick song', 'artist': 'Quick Artist', 'artistId': 'UC_quick_artist', 'album': 'Quick Album'},
          ],
        }),
      });
      await tester.pumpWidget(MaterialApp(
        home: IndiaMusicScreen(onSearch: () {}),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      final quickPicks = find.text('Quick Picks');
      final mood = find.text('Find music for your mood');
      expect(tester.getTopLeft(quickPicks).dy, lessThan(tester.getTopLeft(mood).dy));
    });

    testWidgets(
        'SoulRefreshWrapper opens story stage on elastic pull, catches orbs & springs closed',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = SoulRefreshController();
      addTearDown(controller.dispose);
      final completer = Completer<void>();
      var refreshed = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: SoulRefreshWrapper(
              controller: controller,
              dockMascotOnStart: true,
              storySubject: 'your Home mix',
              onRefresh: () {
                refreshed++;
                return completer.future;
              },
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: 8,
                itemBuilder: (_, i) => SizedBox(
                  height: 80,
                  child: Text('Track $i',
                      style: const TextStyle(color: Colors.white)),
                ),
              ),
            ),
          ),
        ),
      );

      final gesture = await tester.startGesture(const Offset(200, 120));
      await gesture.moveBy(const Offset(0, 180));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));

      expect(find.byKey(const ValueKey('soul-refresh-stage')), findsOneWidget);
      expect(controller.hideDockedMascot, isTrue);

      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(refreshed, 1);

      // Tap across Orb 0 trajectory to catch a collectible orb while refreshing.
      await tester.tapAt(const Offset(132, 64));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tapAt(const Offset(164, 64));
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.textContaining('♪ +'), findsOneWidget);

      completer.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('soul-refresh-stage')), findsNothing);
      expect(controller.hideDockedMascot, isFalse);
    });
  });
}
