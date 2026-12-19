import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/lake_sky.dart';
import 'package:soulstream/models/lake_weather.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/models/weather_mood.dart';
import 'package:soulstream/widgets/home_lake_backdrop.dart';
import 'package:soulstream/widgets/cloudy_night.dart' show LakeSkyContinuation, lakeSceneSkyColors;
import 'package:soulstream/widgets/soul_refresh_stage.dart';
import 'package:soulstream/widgets/home_recommendations.dart';
import 'package:soulstream/widgets/music_shelves.dart';
import 'package:soulstream/widgets/samsung_weather_canvas.dart';

void main() {
  testWidgets('render the same real Home banner and music widgets before and after',
      (tester) async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/shared_preferences'),
      (call) async => call.method == 'getAll' ? <String, Object>{} : true,
    );
    for (final channel in ['call_mode', 'audio_route', 'media_volume']) {
      messenger.setMockStreamHandler(
        EventChannel('com.soulstream.app/$channel'),
        MockStreamHandler.inline(onListen: (_, __) {}),
      );
    }
    for (final channel in [
      'com.ryanheise.audio_service.methods',
      'com.ryanheise.audio_session',
      'com.soulstream.app/local_audio',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(channel), (call) async => call.method == 'setActive' ? true : null,
      );
    }
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.just_audio.methods'),
      (call) async {
        if (call.method == 'init') {
          final id = (call.arguments as Map)['id'] as String;
          for (final channel in ['events', 'data']) {
            messenger.setMockStreamHandler(
              EventChannel('com.ryanheise.just_audio.$channel.$id'),
              MockStreamHandler.inline(onListen: (_, __) {}),
            );
          }
          messenger.setMockMethodCallHandler(
            MethodChannel('com.ryanheise.just_audio.methods.$id'), (_) async => null,
          );
        }
        return null;
      },
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(810, 940);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      final root = Platform.environment['FLUTTER_ROOT'];
      if (root == null) return;
      final assets = '$root/bin/cache/artifacts/material_fonts';
      for (final family in ['Roboto', 'MaterialIcons']) {
        final loader = FontLoader(family);
        final names = family == 'Roboto'
            ? ['Roboto-Regular.ttf', 'Roboto-Bold.ttf'] : ['MaterialIcons-Regular.otf'];
        for (final name in names) {
          final file = File('$assets/$name');
          if (file.existsSync()) {
            loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
          }
        }
        await loader.load();
      }
    });

    const position = (latitude: 24.83, longitude: 92.78);
    const labels = ['River Lights', 'Quiet Corners', 'First Light', 'Slow Motion',
      'Open Windows', 'Northern Shore', 'Rain on Glass', 'Evening Trail', 'Still Water'];
    final tracks = [
      for (var i = 0; i < labels.length; i++)
        Song(id: 'preview-$i', title: labels[i], artist: 'Demo library',
          album: 'Home preview', imageUrl: '', audioUrl: '',
          duration: const Duration(minutes: 4)),
    ];
    const moments = [
      (key: 'Dawn', hour: 5, minute: 58, code: 0, temp: 17.0, clouds: 10),
      (key: 'Clear-Day', hour: 11, minute: 30, code: 0, temp: 26.0, clouds: 8),
      (key: 'Rainy-Night', hour: 20, minute: 30, code: 63, temp: 17.0, clouds: 98),
      (key: 'Cold-Morning', hour: 8, minute: 5, code: 1, temp: 5.0, clouds: 12),
    ];

    for (final scene in moments) {
      final localTime = DateTime.utc(2026, 12, 18, scene.hour, scene.minute)
          .subtract(const Duration(hours: 5, minutes: 30)).toLocal();
      final weather = WeatherData.fromWmoCode(temperature: scene.temp,
        code: scene.code, cityName: '', now: localTime,
        cloudCover: scene.clouds, isDay: scene.hour < 19, placeType: WeatherPlaceType.lake);
      final sky = LakeSky.at(localTime, coordinates: position);
      final conditions = LakeWeather.forReport(weather);
      final palette = HomeLakePalette.fromScene(sky, conditions);
      final skyContinuation = LakeSkyContinuation();
      final refreshes = [Completer<void>(), Completer<void>()];
      final scroll = [ScrollController(), ScrollController()];
      final imageKey = GlobalKey();
      final search = find.byTooltip('Search songs or artists');
      final theme = ThemeData.dark(useMaterial3: true);
      await tester.pumpWidget(MaterialApp(
        theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: 'Roboto')),
        home: Scaffold(body: MediaQuery(
          data: const MediaQueryData(size: Size(810, 940), disableAnimations: true),
          child: Center(child: RepaintBoundary(key: imageKey, child: ColoredBox(
            color: const Color(0xff10131a),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${scene.key.replaceAll('-', ' ')} | Same Home layout, different backdrop',
                  style: const TextStyle(fontSize: 18)),
                const SizedBox(height: 3),
                const Text('Silchar reference · 18 December 2026 · Offline sample tracks'),
                const SizedBox(height: 8),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final before in [true, false]) ...[
                    if (!before) const SizedBox(width: 10),
                    SizedBox(
                      width: 390,
                      child: Column(children: [
                        Text(before ? 'Before' : 'Weather-tinted Home'),
                        const SizedBox(height: 6),
                        SizedBox(height: 820,
                          child: SoulRefreshWrapper(
                            musicNotes: true,
                            onRefresh: () => refreshes[before ? 0 : 1].future,
                            homeSkyEdgeColor: lakeSceneSkyColors(sky, conditions, conditions.haze).first,
                            homeSkyContinuation: before ? null : skyContinuation,
                            child: HomeLakeFeedView(
                            controller: scroll[before ? 0 : 1],
                            palette: palette,
                            banner: SamsungWeatherBanner(
                              onSearch: () {},
                              compactHomeHeader: true,
                              localLakeScene: true,
                              sceneWeather: weather,
                              sceneCoordinates: position,
                              sceneClock: () => localTime,
                              homeEdgeColor: palette.edge,
                              skyContinuation: before ? null : skyContinuation,
                            ),
                            feed: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 175),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                HomeLakeSection(palette: palette,
                                  child: HomeRecommendations(
                                    picks: tracks, refreshCount: 0,
                                    loadMood: (_) async => tracks,
                                    onPlay: (_, __, ___, ____) {}, onMore: (_) {},
                                  )),
                                HomeLakeSection(palette: before ? palette : null,
                                  child: MusicShelves(tracks: tracks)),
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 18),
                                  child: OutlinedButton.icon(onPressed: () {},
                                    icon: const Icon(Icons.auto_awesome_rounded),
                                    label: const Text('Find music for your mood')),
                                ),
                              ]),
                            ),
                          ),
                          ),
                        ),
                      ]),
                    ),
                  ],
                ]),
              ]),
            ),
          ))),
        )),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      expect(search, findsNWidgets(2));
      expect(find.byType(HomeRecommendations), findsNWidgets(2));
      expect(tester.getSize(find.byType(HomeRecommendations).first),
        tester.getSize(find.byType(HomeRecommendations).last));
      Future<void> capture(String suffix) async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(imageKey));
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
            Directory('build/home-lake').createSync(recursive: true);
            File('build/home-lake/SoulStream-Home-$suffix.png')
                .writeAsBytesSync(bytes.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }
      await capture(scene.key);
      if (scene.key == 'Clear-Day') {
        for (final controller in scroll) {
          controller.jumpTo(controller.position.maxScrollExtent.clamp(0, 420).toDouble());
        }
        await tester.pump();
        await capture('Songs-Deep-Day');
        for (final controller in scroll) {
          controller.jumpTo(0);
        }
        await tester.pump();
        for (final x in [176.0, 601.0]) {
          final pull = await tester.startGesture(Offset(x, 175));
          for (var i = 0; i < 8; i++) {
            await pull.moveBy(const Offset(0, 41));
            await tester.pump(const Duration(milliseconds: 16));
          }
          await pull.up();
          await tester.pump(const Duration(milliseconds: 450));
        }
        expect(find.byKey(const ValueKey('home-refresh-sky')), findsNWidgets(2));
        expect(find.byKey(const ValueKey('home-refresh-cloud-sky')), findsOneWidget);
        expect(find.text('Gathering your picks'), findsNWidgets(2));
        final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(imageKey));
        final strips = find.byKey(const ValueKey('home-refresh-sky'));
        final beforeEdge = boundary.globalToLocal(tester.getBottomLeft(strips.first));
        final afterEdge = boundary.globalToLocal(tester.getBottomLeft(strips.last));
        final distances = await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
            int distance(Offset a, Offset b) {
              final xa = a.dx.round(), ya = a.dy.round();
              final xb = b.dx.round(), yb = b.dy.round();
              final i = 4 * (ya * image.width + xa);
              final j = 4 * (yb * image.width + xb);
              return [0, 1, 2].fold(0, (sum, k) =>
                sum + (rgba.getUint8(i + k) - rgba.getUint8(j + k)).abs());
            }
            var seam = 0;
            var above = 0;
            for (final x in [18.0, 36.0, 56.0, 80.0, 102.0, 124.0, 275.0, 292.0]) {
              seam += distance(afterEdge + Offset(x, -2), afterEdge + Offset(x, 2));
              above += distance(afterEdge + Offset(x, -15), beforeEdge + Offset(x, -15));
            }
            return (seam: seam / 8, above: above / 8);
          } finally { image.dispose(); }
        });
        expect(distances!.seam, lessThan(26),
          reason: 'Cloud and halo edges carry across the actual pull seam without a hard color cut.');
        expect(distances.above, greaterThan(9),
          reason: 'The actual sky structure is painted above the old flat strip.');
        await capture('Pull-Sky-Day');
        for (final refresh in refreshes) {
          refresh.complete();
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 240));
      }
      await tester.pumpWidget(const SizedBox());
      skyContinuation.dispose();
      for (final controller in scroll) { controller.dispose(); }
    }
  });
}
