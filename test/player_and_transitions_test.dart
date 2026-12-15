import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart'
    show AudioProcessingState, MediaControl;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/app.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/screens/india_music_screen.dart';
import 'package:soulstream/screens/settings_screen.dart';
import 'package:soulstream/screens/soul_chat_screen.dart';
import 'package:soulstream/services/audio_sources.dart';
import 'package:soulstream/services/download_service.dart';
import 'package:soulstream/services/playback_cache.dart';
import 'package:soulstream/services/player_manager.dart';
import 'package:soulstream/services/player_sheet_controller.dart';
import 'package:soulstream/services/soulstream_media_handler.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/services/youtube_music_auth.dart';
import 'package:soulstream/services/youtube_public_client.dart';
import 'package:soulstream/widgets/design_effects.dart';
import 'package:soulstream/widgets/expandable_player.dart';
import 'package:soulstream/widgets/humming_search_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const localAudioChannel = MethodChannel('com.soulstream.app/local_audio');
  const audioServiceChannel = MethodChannel('com.ryanheise.audio_service.methods');
  const audioSessionChannel = MethodChannel('com.ryanheise.audio_session');
  const justAudioChannel = MethodChannel('com.ryanheise.just_audio.methods');
  const callModeChannel = EventChannel('com.soulstream.app/call_mode');
  const resumedSong = Song(
    id: 'resume-track',
    title: 'Saved position',
    artist: 'SoulStream',
    album: '',
    imageUrl: '',
    audioUrl: 'https://example.test/resume.mp3',
    duration: Duration(seconds: 12),
  );
  const queuedSong = Song(
    id: 'resume-queue',
    title: 'Next song',
    artist: 'SoulStream',
    album: '',
    imageUrl: '',
    audioUrl: 'https://example.test/next.mp3',
    duration: Duration(seconds: 12),
  );
  MockStreamHandlerEventSink? callModeEvents;
  Directory? cacheDirectory;
  Duration? lastLoadPosition;
  Duration? lastSeekPosition;
  var trackDuration = const Duration(seconds: 12);
  late SoulStreamMediaHandler handler;
  Uri? lastLoadUri;
  var failJustAudioLoad = false;

  void registerPlatformMocks() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(localAudioChannel, (call) async {
      return switch (call.method) {
        'getDownloadsDir' => '',
        'getPlaybackCacheDir' => cacheDirectory?.path,
        'scanLocalAudio' => const <Map<String, dynamic>>[],
        _ => null,
      };
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(audioServiceChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(audioSessionChannel, (call) async {
      if (call.method == 'setActive') return true;
      return null;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(justAudioChannel, (call) async {
      if (call.method == 'init') {
        final id = (call.arguments as Map)['id'] as String;
        MockStreamHandler? eventHandler;
        MockStreamHandlerEventSink? events;
        eventHandler = MockStreamHandler.inline(
          onListen: (_, sink) {
            events = sink;
          },
          onCancel: (_) {
            events = null;
          },
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockStreamHandler(
                EventChannel('com.ryanheise.just_audio.events.$id'),
                eventHandler);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockStreamHandler(
                EventChannel('com.ryanheise.just_audio.data.$id'),
                MockStreamHandler.inline(onListen: (_, __) {}));
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
                MethodChannel('com.ryanheise.just_audio.methods.$id'),
                (inner) async {
          if (inner.method == 'load' || inner.method == 'seek') {
            final args = inner.arguments as Map;
            final loading = inner.method == 'load';
            final failed = loading && failJustAudioLoad;
            final position = (args[loading ? 'initialPosition' : 'position'] as int?) ?? 0;
            if (loading) {
              lastLoadPosition = Duration(microseconds: position);
              lastLoadUri = Uri.tryParse((args['audioSource'] as Map)['uri'] as String? ?? '');
            } else {
              lastSeekPosition = Duration(microseconds: position);
            }
            events?.success(<String, dynamic>{
              'processingState': failed ? 2 : 3,
              'updateTime': DateTime.now().millisecondsSinceEpoch,
              'updatePosition': position,
              'bufferedPosition': 0,
              'duration': trackDuration.inMicroseconds,
              'icyMetadata': null,
              'currentIndex': 0,
              'androidAudioSessionId': 0,
            });
            if (failed) {
              throw PlatformException(code: 'abort', message: 'Network failed');
            }
          }
          return <String, dynamic>{};
        });
      }
      return <String, dynamic>{};
    });
  }

  setUpAll(() async {
    cacheDirectory = await Directory.systemTemp.createTemp('soulstream-playback-');
    SharedPreferences.setMockInitialValues({
      'last_played_song_v1': jsonEncode({
        'song': resumedSong.toJson(),
        'position': 4200,
        'duration': 12000,
        'queue': [resumedSong.toJson(), queuedSong.toJson()],
        'queueTitle': 'Saved queue',
      }),
    });
    registerPlatformMocks();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
          callModeChannel,
          MockStreamHandler.inline(onListen: (_, sink) => callModeEvents = sink),
        );
    handler = SoulStreamMediaHandler(PlayerManager());
    final cache = PlaybackCache.instance;
    await http.runWithClient(
      () => cache.remember(resumedSong, 'stream', (
        uri: Uri.parse(resumedSong.audioUrl),
        source: 'Test stream',
        codec: 'MP3',
        bitrate: null,
        bitDepth: null,
        sampleRate: null,
      )),
      () => MockClient((_) async => http.Response.bytes(
        [0xff, 0xfb, 0x90, 0x64], 200,
        headers: {'content-type': 'audio/mpeg'},
      )),
    );
    await DownloadService().ready;
    await WeatherAtmosphere.instance.ready;
    await YouTubeMusicAuth().ensureLoaded();
    await AudioSources.instance.ready;
  });

  tearDownAll(() async {
    await cacheDirectory?.delete(recursive: true);
  });

  setUp(() {
    lastSeekPosition = null;
    trackDuration = const Duration(seconds: 12);
    SharedPreferences.setMockInitialValues({});
    registerPlatformMocks();
  });

  test('Restores the saved queue and resumes the cached track at its position',
      () async {
    final player = PlayerManager();
    expect(player.currentSong?.id, resumedSong.id);
    expect(player.positionListenable.value, const Duration(milliseconds: 4200));
    expect(player.queue.map((song) => song.id), [resumedSong.id, queuedSong.id]);
    expect(player.queueTitle, 'Saved queue');
    expect(player.isPlaying, isFalse);

    await player.togglePlayPause();
    expect(lastLoadPosition, const Duration(milliseconds: 4200));
    expect(lastLoadUri?.scheme, 'file');
    await player.pausePlayback();
    await player.seek(const Duration(milliseconds: 7350));
    await player.stopPlayback(keepSelection: true);
    expect(player.currentSong?.id, resumedSong.id);
    expect(player.positionListenable.value, const Duration(milliseconds: 7350));

    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('last_played_song_v1')!) as Map;
    expect(saved['position'], 7350);
    await player.togglePlayPause();
    expect(lastLoadPosition, const Duration(milliseconds: 7350));
    expect(lastLoadUri?.scheme, 'file');
    await player.stopPlayback();
    await PlaybackCache.instance.setLimitMb(0);
  });

  test('Previous at 2:30 restarts in place, then goes back near the start',
      () async {
    final player = PlayerManager();
    trackDuration = const Duration(minutes: 4);
    await player.playSong(queuedSong, queue: const [resumedSong, queuedSong]);
    await player.seek(const Duration(minutes: 2, seconds: 30));
    final plays = player.playCountFor(queuedSong);

    await handler.skipToPrevious();
    expect(lastSeekPosition, Duration.zero);
    expect(player.currentIndex, 1);
    expect(player.currentSong, queuedSong);
    expect(player.playCountFor(queuedSong), plays);
    expect(player.audioPlayer.playing, isTrue);

    await player.playPrevious();
    expect(player.currentIndex, 0);
    expect(player.currentSong, resumedSong);
    expect(handler.playbackState.value.controls, contains(MediaControl.skipToPrevious));

    await player.pausePlayback();
    await player.seek(const Duration(seconds: 1));
    await player.playPrevious();
    expect(player.audioPlayer.position, Duration.zero);
    expect(player.audioPlayer.playing, isFalse);
    await player.stopPlayback();
  });

  test('Previous respects the three-second boundary and restored position',
      () async {
    final player = PlayerManager();
    await player.playSong(queuedSong, queue: const [resumedSong, queuedSong]);
    await player.pausePlayback();
    await player.seek(const Duration(seconds: 3));
    await player.stopPlayback(keepSelection: true);
    await player.playPrevious();
    expect(player.currentSong, queuedSong);
    expect(player.positionListenable.value, Duration.zero);
    expect(player.audioPlayer.playing, isFalse);

    await player.seek(const Duration(milliseconds: 2999));
    await player.playPrevious();
    expect(player.currentSong, resumedSong);
    await player.stopPlayback();
  });

  test('Locking the screen keeps playback active across source changes',
      () async {
    final player = PlayerManager();
    Future<void> lifecycle(AppLifecycleState state) async {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      await messenger.handlePlatformMessage(
        SystemChannels.lifecycle.name,
        SystemChannels.lifecycle.codec.encodeMessage(state.toString()),
        null,
      );
    }

    await lifecycle(AppLifecycleState.resumed);
    await player.playSong(resumedSong, queue: const [resumedSong, queuedSong]);
    await lifecycle(AppLifecycleState.paused);
    try {
      expect(player.audioPlayer.playing, isTrue);
      final next = handler.skipToNext();
      expect(handler.playbackState.value.processingState, AudioProcessingState.loading);
      expect(handler.playbackState.value.playing, isTrue);
      await next;
      expect(handler.playbackState.value.playing, isTrue);
      expect(player.currentSong, queuedSong);
      await handler.pause();
      await Future<void>.delayed(Duration.zero);
      expect(handler.playbackState.value.playing, isFalse);
    } finally {
      await lifecycle(AppLifecycleState.resumed);
    }
    expect(player.audioPlayer.playing, isFalse);
    await handler.stop();
  });

  test('Pausing from the notification while loading cancels auto-start',
      () async {
    final player = PlayerManager();
    final loading = player.playSong(resumedSong);
    expect(handler.playbackState.value.playing, isTrue);
    expect(handler.playbackState.value.controls, contains(MediaControl.pause));
    await handler.pause();
    await loading;
    expect(player.audioPlayer.playing, isFalse);
    expect(handler.playbackState.value.playing, isFalse);
    await handler.stop();
  });

  testWidgets('Short outages keep the session active, permanent failures release it',
      (tester) async {
    const offline = Song(
      id: 'offline',
      title: 'Offline',
      artist: 'SoulStream',
      album: '',
      imageUrl: '',
      audioUrl: 'https://music.youtube.com/watch?v=offline',
      youtubeVideoId: 'offline',
      duration: Duration(minutes: 3),
    );
    final player = PlayerManager();
    try {
      await http.runWithClient(() async {
        unawaited(player.playSong(offline, queue: const [offline]));
        await tester.pump();
        for (final seconds in [2, 4, 8, 16, 30]) {
          expect(player.isWaitingToRetry, isTrue);
          expect(handler.playbackState.value.playing, isTrue);
          expect(handler.playbackState.value.processingState,
              AudioProcessingState.buffering);
          await tester.pump(Duration(seconds: seconds));
        }
        expect(player.isWaitingToRetry, isFalse);
        expect(handler.playbackState.value.playing, isFalse);
        expect(player.lastFailedSong, offline);
      }, () => MockClient((_) async => http.Response('', 503)));
    } finally {
      await tester.runAsync(() => player.stopPlayback());
    }
  });

  testWidgets('Humming opens Google Song Search when Soul matching is unavailable',
      (tester) async {
    var opened = false;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(localAudioChannel, (call) async {
      if (call.method == 'openGoogleSongSearch') {
        opened = true;
        return true;
      }
      return null;
    });
    await http.runWithClient(
      () async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => HummingSearchDialog(player: PlayerManager()),
                ),
                child: const Text('Hum a song'),
              ),
            ),
          ),
        ));
        await tester.tap(find.text('Hum a song'));
        await tester.pumpAndSettle();
        expect(find.text('Start recording'), findsNothing);
        await tester.tap(find.text('Open Google Song Search'));
        await tester.pumpAndSettle();
        expect(opened, isTrue);
        expect(find.byType(HummingSearchDialog), findsNothing);
      },
      () => MockClient((_) async => http.Response('{}', 404)),
    );
  });

  test('Pauses for a call and resumes only if playback was active', () async {
    final player = PlayerManager();
    const song = Song(
      id: 'call-test',
      title: 'Rainy Window',
      artist: 'SoulStream',
      album: '',
      imageUrl: '',
      audioUrl: 'https://example.com/rain.mp3',
      duration: Duration(seconds: 12),
      sourceName: 'Test Stream',
    );
    await player.playSong(song, queue: const [song]);
    expect(player.audioPlayer.playing, isTrue);

    callModeEvents!.success(true);
    await Future<void>.delayed(Duration.zero);
    expect(player.audioPlayer.playing, isFalse);
    callModeEvents!.success(false);
    await Future<void>.delayed(Duration.zero);
    expect(player.audioPlayer.playing, isTrue);
    expect(player.currentSong?.id, song.id);

    await player.pausePlayback();
    callModeEvents!.success(true);
    await Future<void>.delayed(Duration.zero);
    callModeEvents!.success(false);
    await Future<void>.delayed(Duration.zero);
    expect(player.audioPlayer.playing, isFalse);
    await player.stopPlayback();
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
      expect(find.textContaining('Rainy Window'), findsWidgets);
      expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
      expect(find.byTooltip('Minimize player'), findsNothing);

      // Tap mini player to expand -> pump intermediate morph frames (t in (0, 1))
      await tester.tap(find.textContaining('Rainy Window').first);
      await tester.pump();
      for (final ms in [40, 80, 120, 160, 220, 300]) {
        await tester.pump(Duration(milliseconds: ms));
        expect(tester.takeException(), isNull);
      }

      expect(ctrl.value, closeTo(1.0, 0.001));
      expect(find.byTooltip('Minimize player'), findsNothing);
      expect(find.text('This phone'), findsNothing);
      expect(find.text('Lyrics'), findsOneWidget);

      await tester.tap(find.text('Quality'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Low · <120 kbps'), findsOneWidget);
      expect(find.text('High · >120 kbps'), findsOneWidget);
      expect(find.text('Lossless'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      await tester.tap(find.text('Info'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Music information'), findsOneWidget);
      expect(find.text('Offline Vibe Pack'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Toggle Lyrics inside expanded player and confirm lyrics panel actually mounts
      await tester.tap(find.text('Lyrics'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('No lyrics available for this track.'), findsOneWidget);

      // Perform a small downward drag (~4%) that snaps back to 1.0:
      // Lyrics state MUST remain intact (no mid-morph parent/Stack teardown).
      await tester.drag(find.byKey(const ValueKey('player_drag_handle')), const Offset(0, 28));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(ctrl.value, closeTo(1.0, 0.001));
      expect(find.text('No lyrics available for this track.'), findsOneWidget);

      // Toggle Lyrics back off
      await tester.tap(find.text('Lyrics'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('No lyrics available for this track.'), findsNothing);

      await tester.drag(find.byKey(const ValueKey('player_drag_handle')), const Offset(0, 320));
      await tester.pump();
      for (final ms in [40, 80, 120, 160, 220, 300]) {
        await tester.pump(Duration(milliseconds: ms));
        expect(tester.takeException(), isNull);
      }

      expect(ctrl.value, closeTo(0.0, 0.001));

      // Drag up on mini player -> expands to full
      await tester.drag(
        find.textContaining('Rainy Window').first,
        const Offset(0, -320),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(ctrl.value, closeTo(1.0, 0.001));

      // Drag down on full player -> reduces back to mini
      await tester.drag(find.byKey(const ValueKey('player_drag_handle')), const Offset(0, 320));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(ctrl.value, closeTo(0.0, 0.001));

      await tester.runAsync(() => player.stopPlayback());
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    });
  });

  group('MainNavigationScreen dimensional tabs & dock synchronization', () {
    testWidgets(
        'Switches across adjacent & distant tabs preserving tab state without errors',
        (tester) async {
      await tester.pumpWidget(const SoulStreamApp());
      await tester.pump(const Duration(milliseconds: 200));

      final homeElementBefore =
          tester.element(find.byType(IndiaMusicScreen, skipOffstage: false));

      // Switch across adjacent and non-adjacent tabs:
      // Home -> Account -> Explore -> Library -> Soul -> Home
      for (final label in ['Account', 'Explore', 'Library', 'Soul', 'Home']) {
        await tester.tap(find.byTooltip(label));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 110));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
      }

      final homeElementAfter =
          tester.element(find.byType(IndiaMusicScreen, skipOffstage: false));
      expect(identical(homeElementBefore, homeElementAfter), isTrue);

      final drag = await tester.startGesture(const Offset(425, 92));
      await drag.moveBy(const Offset(-90, 0));
      await tester.pump(const Duration(milliseconds: 180));
      expect(find.byType(IndiaMusicScreen), findsOneWidget);
      expect(find.byType(IndiaExploreScreen), findsOneWidget);
      await drag.moveBy(const Offset(-220, 0));
      await drag.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      expect(find.byType(IndiaExploreScreen), findsOneWidget);

      final dock = await tester.startGesture(
        tester.getCenter(find.byTooltip('Home')),
      );
      await dock.moveTo(tester.getCenter(find.byTooltip('Soul')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(IndiaExploreScreen), findsOneWidget);
      await dock.moveTo(tester.getCenter(find.byTooltip('Account')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SettingsScreen), findsNothing);
      await dock.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      expect(find.byType(SettingsScreen), findsOneWidget);

      await tester.tap(find.byTooltip('Home'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      await tester.tap(find.byTooltip('Search songs or artists'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.text('Find music for your mood'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SoulChatScreen), findsOneWidget);
      expect(find.text('Ask for music'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 650));
      expect(find.byType(SoulChatScreen, skipOffstage: false), findsNothing);

      await tester.tap(find.byTooltip('Soul'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      await tester.tap(find.text('Chat with Soul AI'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SoulChatScreen), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 650));
      await tester.tap(find.byTooltip('Home'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));

      // Verify PlayerSheetController attached properly and expanding/collapsing
      // the full player preserves background deck state without reparenting.
      expect(PlayerSheetController.instance.isAttached, isTrue);
      final player = PlayerManager();
      const testSong = Song(
        id: 'test_deck_preserve',
        title: 'Skyline Drift',
        artist: 'SoulStream',
        album: '',
        imageUrl: '',
        audioUrl: 'https://example.com/skyline.mp3',
        duration: Duration(seconds: 20),
        sourceName: 'Test Stream',
      );
      unawaited(player.playSong(testSong, queue: const [testSong]));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));

      PlayerSheetController.instance.expand();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byTooltip('Minimize player'), findsNothing);

      await tester.drag(find.byKey(const ValueKey('player_drag_handle')), const Offset(0, 320));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      final homeElementAfterMorph =
          tester.element(find.byType(IndiaMusicScreen, skipOffstage: false));
      expect(identical(homeElementBefore, homeElementAfterMorph), isTrue);

      await tester.runAsync(() => player.stopPlayback());
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    });
  });

  group('Global playback error overlay & queue preservation', () {
    testWidgets(
        'Displays PlaybackErrorToast without YouTube Music, preserves lastFailedSong & auto-dismisses',
        (tester) async {
      await tester.pumpWidget(const SoulStreamApp());
      await tester.pump(const Duration(milliseconds: 150));

      final player = PlayerManager();
      const failingSong = Song(
        id: 'yt_fail_kill_01',
        title: 'Kill (Kaawaa Kaawaa)',
        artist: 'Shashwat Sachdev',
        album: '',
        imageUrl: '',
        audioUrl: 'https://example.com/nonexistent_stream.mp3',
        duration: Duration(minutes: 2, seconds: 50),
        sourceName: 'Test Stream',
      );
      Future<void> failPlayback() async {
        failJustAudioLoad = true;
        try {
          unawaited(player.playSong(
            failingSong,
            queue: const [failingSong],
            queueTitle: 'Chill Mix',
          ));
          for (var frame = 0; frame < 10 && player.lastFailedSong == null; frame++) {
            await tester.pump(const Duration(milliseconds: 40));
            await tester.runAsync(() => Future<void>.delayed(Duration.zero));
          }
          await tester.pump(const Duration(milliseconds: 300));
        } finally {
          failJustAudioLoad = false;
        }
      }

      await failPlayback();
      expect(find.byType(PlaybackErrorToast), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(PlaybackErrorToast),
          matching: find.textContaining('Kill (Kaawaa Kaawaa)'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(PlaybackErrorToast),
          matching: find.textContaining('YouTube Music'),
        ),
        findsNothing,
      );
      expect(player.lastFailedSong?.id, 'yt_fail_kill_01');
      expect(player.queueTitle, 'Chill Mix');

      // Auto-dismisses after 4 seconds (+ 260ms AnimatedSwitcher fade-out)
      await tester.pump(const Duration(seconds: 4, milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(PlaybackErrorToast), findsNothing);

      // Trigger another error and verify tapping Retry clears the toast and
      // replays the failed song with the original queueTitle intact.
      await failPlayback();
      expect(find.byType(PlaybackErrorToast), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(PlaybackErrorToast), findsNothing);
      expect(player.currentSong?.id, 'yt_fail_kill_01');
      expect(player.queueTitle, 'Chill Mix');

      await tester.runAsync(() => player.stopPlayback());
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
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

    test('Falls back to direct adaptiveFormats audio when hlsManifestUrl is absent',
        () async {
      final resolved = await http.runWithClient(
        () => resolveCatalogAudio('directOnly11'),
        () => MockClient((request) async {
          if (request.url.path == '/youtubei/v1/browse' ||
              request.url.path == '/youtubei/v1/search') {
            return http.Response(
              jsonEncode({
                'responseContext': {'visitorData': 'direct_visitor_456'},
              }),
              200,
            );
          }
          if (request.url.path == '/youtubei/v1/player') {
            return http.Response(
              jsonEncode({
                'playabilityStatus': {'status': 'OK'},
                'streamingData': {
                  'adaptiveFormats': [
                    {
                      'itag': 139,
                      'mimeType': 'audio/mp4; codecs="mp4a.40.5"',
                      'averageBitrate': 48000,
                      'url': 'https://rr1---sn-test.googlevideo.com/videoplayback?itag=139',
                    },
                    {
                      'itag': 251,
                      'mimeType': 'audio/webm; codecs="opus"',
                      'averageBitrate': 160000,
                      'url': 'https://rr1---sn-test.googlevideo.com/videoplayback?itag=251',
                    },
                  ],
                },
              }),
              200,
            );
          }
          return http.Response('Not found', 404);
        }),
      );

      expect(resolved.uri.host, 'rr1---sn-test.googlevideo.com');
      expect(resolved.codec, 'opus');
      expect(resolved.bitrate, 160000);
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
