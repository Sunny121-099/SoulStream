import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/models/weather_mood.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/artwork_palette.dart';
import 'package:soulstream/services/player_manager.dart';
import 'package:soulstream/widgets/expandable_player.dart';
import 'package:soulstream/widgets/samsung_weather_canvas.dart';

void main() {
  testWidgets('render actual docked Home mini-player over day/night shore',
      (tester) async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/shared_preferences'),
      (call) async => call.method == 'getAll'
          ? <String, Object>{'flutter.lyrics_sources_enabled_v1': <String>[]}
          : true,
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
            MethodChannel('com.ryanheise.just_audio.methods.$id'),
            (call) async => call.method == 'load' ? <String,dynamic>{'duration': 180000000} : <String,dynamic>{},
          );
        }
        return <String,dynamic>{};
      },
    );

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 420);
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


    final controller = AnimationController(vsync: tester);
    final prefs = AppPreferences.instance;
    await prefs.init();
    const track = Song(
      id: 'mini_frost_offline_fixture',
      title: 'River Lights', artist: 'Demo library', album: 'Review fixture',
      imageUrl: '', audioUrl: 'https://example.com/frost-fixture.mp3',
      duration: Duration(minutes: 3), sourceName: 'Test Stream',
    );
    final player = _DockedTrack(track);
    debugPrint('Frost: preferences loaded and compact track fixture seeded');
    const before = bool.fromEnvironment('MINI_FROST_BEFORE');
    final directory = Directory('build/home-frost')..createSync(recursive: true);
    final boundary = GlobalKey();
    for (final day in [true, false]) {
      final date = DateTime.utc(2026, 12, 18, day ? 6 : 15).toLocal();
      final weather = WeatherData.fromWmoCode(
        temperature: day ? 26 : 18, code: day ? 0 : 3, cityName: '',
        now: date, cloudCover: day ? 8 : 91, isDay: day,
        placeType: WeatherPlaceType.lake,
      );
      Widget host({bool highContrast = false}) => MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: Scaffold(
          backgroundColor: const Color(0xff263e36),
          body: MediaQuery(
            data: MediaQueryData(size: const Size(390, 420),
              disableAnimations: true, highContrast: highContrast),
            child: RepaintBoundary(
              key: boundary,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned(left: 0, right: 0, bottom: 78,
                    child: SamsungWeatherBanner(
                      compactHomeHeader: true,
                      localLakeScene: true,
                      sceneCoordinates: (latitude: 24.83, longitude: 92.78),
                      sceneWeather: weather, sceneClock: () => date,
                      onSearch: () {},
                    ),
                  ),
                  const Positioned(left: 20, bottom: 47,
                    child: Text('Quick Picks')),
                  ExpandableMusicPlayer(
                    playerManager: player, controller: controller,
                    onExpand: () {}, onCollapse: () {},
                    lightFrostedHome: !before,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      debugPrint('Frost: actuating ${day ? "day" : "night"} miniature');
      await tester.pumpWidget(host());
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('River Lights • Demo library'), findsOneWidget);
      expect(find.byTooltip('Next'), findsOneWidget);
      expect(find.byTooltip('Previous'), findsOneWidget);
      expect(tester.getSize(find.byKey(const ValueKey('morph_mini'))),
        const Size(358, 70));
      expect(find.byType(BackdropFilter), findsNWidgets(4));
      debugPrint('Frost: real compact player mounted, capturing raster');
      final painted = tester.renderObject<RenderRepaintBoundary>(find.byKey(boundary));
      await tester.runAsync(() async {
        final image = await painted.toImage();
        try {
          final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          final suffix = before ? 'Before' : 'After';
          final phase = day ? 'Day' : 'Night';
          File('${directory.path}/SoulStream-Mini-Frost-$phase-$suffix.png')
            .writeAsBytesSync(bytes.buffer.asUint8List());
        } finally { image.dispose(); }
      });
      if (day && !before) {
        await tester.pumpWidget(host(highContrast: true));
        await tester.pump();
        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.text('River Lights • Demo library'), findsOneWidget);
        await tester.pumpWidget(host());
        await prefs.setGlassPerformance(true);
        await tester.pump();
        expect(find.byType(BackdropFilter), findsNWidgets(2));
        await prefs.setGlassPerformance(false);
        await prefs.setLiquidGlass(false);
        await tester.pump();
        expect(find.byType(BackdropFilter), findsOneWidget);
        await prefs.setLiquidGlass(true);
      }
    }
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    player.dispose();
    debugPrint('Frost: finished');
  });
}

class _DockedTrack extends ChangeNotifier implements PlayerManager {
  _DockedTrack(this.currentSong);

  @override
  final Song currentSong;

  @override
  ArtworkColors get artworkColors => ArtworkColors.defaultTheme;

  @override
  final ValueNotifier<Duration> positionListenable =
      ValueNotifier(const Duration(seconds: 22));

  @override
  Duration get duration => currentSong.duration;

  @override
  bool get isPlaying => false;

  @override
  bool isFavorite(Song song) => false;

  @override
  bool get isLoadingTrack => false;

  @override
  bool get isWaitingToRetry => false;

  @override
  double get beatWaveLevel => 0;

  @override
  List<Song> get queue => [currentSong];

  @override
  Future<void> playPrevious() async {}

  @override
  Future<void> togglePlayPause() async {}

  @override
  void dispose() {
    positionListenable.dispose();
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
