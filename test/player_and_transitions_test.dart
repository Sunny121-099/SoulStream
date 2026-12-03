import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/app.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/audio_sources.dart';
import 'package:soulstream/services/player_manager.dart';
import 'package:soulstream/services/player_sheet_controller.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/services/youtube_music_auth.dart';
import 'package:soulstream/services/youtube_public_client.dart';
import 'package:soulstream/widgets/design_effects.dart';
import 'package:soulstream/widgets/expandable_player.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const localAudioChannel = MethodChannel('com.soulstream.app/local_audio');
  const audioServiceChannel = MethodChannel('com.ryanheise.audio_service.methods');
  const justAudioChannel = MethodChannel('com.ryanheise.just_audio.methods');

  void registerPlatformMocks() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(localAudioChannel, (call) async {
      return switch (call.method) {
        'getDownloadsDir' => '',
        'scanLocalAudio' => const <Map<String, dynamic>>[],
        _ => null,
      };
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(audioServiceChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(justAudioChannel, (call) async {
      if (call.method == 'init') {
        final id = (call.arguments as Map)['id'] as String;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
                MethodChannel('com.ryanheise.just_audio.methods.$id'),
                (inner) async => <String, dynamic>{});
      }
      return <String, dynamic>{};
    });
  }

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    registerPlatformMocks();
    PlayerManager();
    await WeatherAtmosphere.instance.ready;
    await YouTubeMusicAuth().ensureLoaded();
    await AudioSources.instance.ready;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    registerPlatformMocks();
  });

  group('Playback errors omit YouTube Music and match ErrorHumor UX', () {
    test('ErrorHumor lines never mention YouTube Music in either mode', () async {
      final atmosphere = WeatherAtmosphere.instance;
      await atmosphere.ready;
      await atmosphere.setFunnyErrors(true);
      for (var i = 0; i < 8; i++) {
        final playLine = ErrorHumor.nextPlaybackLine('Kill (Kaawaa Kaawaa)');
        final feedLine = ErrorHumor.nextFeedLine();
        expect(playLine.toLowerCase(), isNot(contains('youtube music')));
        expect(feedLine.toLowerCase(), isNot(contains('youtube music')));
      }

      await atmosphere.setFunnyErrors(false);
      final plainPlay = ErrorHumor.nextPlaybackLine('Kill (Kaawaa Kaawaa)');
      final plainFeed = ErrorHumor.nextFeedLine();
      expect(plainPlay, 'Could not load "Kill (Kaawaa Kaawaa)". Tap play to retry.');
      expect(plainPlay.toLowerCase(), isNot(contains('youtube music')));
      expect(plainFeed.toLowerCase(), isNot(contains('youtube music')));

      await atmosphere.setFunnyErrors(true);
    });

    testWidgets('PlaybackErrorToast displays message, Retry, and dismisses cleanly',
        (tester) async {
      var retried = false;
      var dismissed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PlaybackErrorToast(
                message: '"Kill (Kaawaa Kaawaa)" slipped into another dimension. Tap to retry!',
                onRetry: () => retried = true,
                onDismiss: () => dismissed = true,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('Kill (Kaawaa Kaawaa)'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.textContaining('YouTube Music'), findsNothing);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(retried, isTrue);

      await tester.drag(find.byType(PlaybackErrorToast), const Offset(500, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      expect(dismissed, isTrue);
    });
  });

  group('Synchronized ExpandableMusicPlayer Mini <-> Full morph', () {
    testWidgets(
        'Expands mini -> full and collapses full -> mini smoothly with zero overflow',
        (tester) async {
      final player = PlayerManager();
      const testSong = Song(
        id: 'test_morph_track',
        title: 'Rainy Window',
        artist: 'SoulStream Acoustic',
        album: 'Offline Vibe Pack',
        imageUrl: '',
        audioUrl: 'https://example.com/rainy_window.mp3',
        duration: Duration(seconds: 12),
        sourceName: 'Test Stream',
      );
      unawaited(player.playSong(testSong, queue: [testSong]));

      late AnimationController ctrl;

      await tester.pumpWidget(
        MaterialApp(
          home: _PlayerMorphTestHost(
            player: player,
            onControllerCreated: (c) => ctrl = c,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      // Mini state (t = 0.0)
      expect(ctrl.value, 0.0);
      expect(find.text('Rainy Window'), findsWidgets);
      expect(find.byTooltip('Minimize player'), findsNothing);

      // Tap mini player to expand -> pump intermediate morph frames (t in (0, 1))
      await tester.tap(find.text('Rainy Window').first);
      await tester.pump();
      for (final ms in [40, 80, 120, 160, 220, 300]) {
        await tester.pump(Duration(milliseconds: ms));
        expect(tester.takeException(), isNull);
      }

      expect(ctrl.value, closeTo(1.0, 0.001));
      expect(find.byTooltip('Minimize player'), findsOneWidget);
      expect(find.text('Lyrics'), findsOneWidget);

      // Tap minimize button to collapse full -> mini synchronously
      await tester.tap(find.byTooltip('Minimize player'));
      await tester.pump();
      for (final ms in [40, 80, 120, 160, 220, 300]) {
        await tester.pump(Duration(milliseconds: ms));
        expect(tester.takeException(), isNull);
      }

      expect(ctrl.value, closeTo(0.0, 0.001));

      // Drag up on mini player -> expands to full
      await tester.drag(find.text('Rainy Window').first, const Offset(0, -320));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(ctrl.value, closeTo(1.0, 0.001));

      // Drag down on full player -> reduces back to mini
      await tester.drag(find.byTooltip('Minimize player'), const Offset(0, 320));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(ctrl.value, closeTo(0.0, 0.001));

      await player.stopPlayback();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    });
  });

  group('MainNavigationScreen dimensional tabs & dock synchronization', () {
    testWidgets('Switches across tabs with dimensional portal transition without errors',
        (tester) async {
      await tester.pumpWidget(const SoulStreamApp());
      await tester.pump(const Duration(milliseconds: 200));

      // Switch Home -> Explore -> Soul -> Library -> Account
      for (final label in ['Explore', 'Soul', 'Library', 'Account', 'Home']) {
        await tester.tap(find.byTooltip(label));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 90));
        await tester.pump(const Duration(milliseconds: 180));
        await tester.pump(const Duration(milliseconds: 280));
        expect(tester.takeException(), isNull);
      }

      // Verify PlayerSheetController attached properly
      expect(PlayerSheetController.instance.isAttached, isTrue);
    });
  });

  group('Catalog HLS audio resolution fallback & visitor recovery', () {
    test('Recovers visitorData on LOGIN_REQUIRED and resolves valid HLS playlist',
        () async {
      var playerCalls = 0;
      final resolved = await http.runWithClient(
        () => resolveCatalogAudio('0bS3vSo5voY'),
        () => MockClient((request) async {
          if (request.url.path == '/youtubei/v1/browse' ||
              request.url.path == '/youtubei/v1/search') {
            return http.Response(
              jsonEncode({
                'responseContext': {'visitorData': 'fresh_visitor_token_123'},
              }),
              200,
            );
          }
          if (request.url.path == '/youtubei/v1/player') {
            playerCalls++;
            if (playerCalls == 1 &&
                request.headers['X-Goog-Visitor-Id'] != 'fresh_visitor_token_123') {
              return http.Response(
                jsonEncode({
                  'playabilityStatus': {'status': 'LOGIN_REQUIRED'},
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'playabilityStatus': {'status': 'OK'},
                'streamingData': {
                  'hlsManifestUrl':
                      'https://manifest.googlevideo.com/api/manifest/hls_playlist/master.m3u8',
                  'adaptiveFormats': [
                    {
                      'itag': 140,
                      'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                      'averageBitrate': 129585,
                    }
                  ],
                },
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/master.m3u8')) {
            return http.Response(
              '#EXTM3U\n'
              '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="orig",DEFAULT=YES,URI="https://manifest.googlevideo.com/api/manifest/hls_playlist/sgoap/itag=140/index.m3u8"\n',
              200,
            );
          }
          if (request.url.path.endsWith('/index.m3u8')) {
            return http.Response(
              '#EXTM3U\n#EXTINF:5.0,\nhttps://rr1---sn-test.googlevideo.com/seg1.aac\n#EXT-X-ENDLIST\n',
              200,
            );
          }
          return http.Response('Not found', 404);
        }),
      );

      expect(resolved.uri.host, 'manifest.googlevideo.com');
      expect(resolved.codec, 'mp4a.40.2');
      expect(resolved.bitrate, 129585);
    });
  });
}

class _PlayerMorphTestHost extends StatefulWidget {
  const _PlayerMorphTestHost({
    required this.player,
    required this.onControllerCreated,
  });

  final PlayerManager player;
  final ValueChanged<AnimationController> onControllerCreated;

  @override
  State<_PlayerMorphTestHost> createState() => _PlayerMorphTestHostState();
}

class _PlayerMorphTestHostState extends State<_PlayerMorphTestHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );

  @override
  void initState() {
    super.initState();
    widget.onControllerCreated(_ctrl);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const SizedBox.expand(),
          ExpandableMusicPlayer(
            playerManager: widget.player,
            controller: _ctrl,
            onExpand: () => _ctrl.animateTo(1.0, curve: Curves.easeOutExpo),
            onCollapse: () => _ctrl.animateTo(0.0, curve: Curves.easeOutCubic),
          ),
        ],
      ),
    );
  }
}
