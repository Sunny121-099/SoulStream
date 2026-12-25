import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
// The image provider's cache interface is exposed by its transitive package.
// ignore: depend_on_referenced_packages
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/app.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/screens/india_music_screen.dart';
import 'package:soulstream/screens/settings_screen.dart';
import 'package:soulstream/screens/library_screen.dart';
import 'package:soulstream/screens/downloads_screen.dart';
import 'package:soulstream/screens/player_screen.dart';
import 'package:soulstream/screens/catalog_screen.dart';
import 'package:soulstream/services/lyrics_appearance.dart';
import 'package:soulstream/widgets/output_controls.dart';
import 'package:soulstream/screens/soul_chat_screen.dart';
import 'package:soulstream/services/audio_sources.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/download_service.dart';
import 'package:soulstream/services/disliked_tracks.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/services/analytics_consent.dart';
import 'package:soulstream/services/playback_cache.dart';
import 'package:soulstream/services/player_manager.dart';
import 'package:soulstream/services/list_autoplay_session.dart';
import 'package:soulstream/services/soulstream_media_handler.dart';
import 'package:soulstream/services/manual_quality_upgrade.dart';
import 'package:soulstream/services/soulmate_firebase_transport.dart';
import 'package:soulstream/services/soulmate_player_bridge.dart';
import 'package:soulstream/services/soulmate_session.dart';
import 'package:soulstream/services/player_sheet_controller.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/services/youtube_music_auth.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/screens/explore_playlists_screen.dart';
import 'package:soulstream/services/youtube_public_client.dart';
import 'package:soulstream/widgets/design_effects.dart';
import 'package:soulstream/widgets/expandable_player.dart';
import 'package:soulstream/widgets/humming_search_dialog.dart';
import 'package:soulstream/widgets/home_recommendations.dart';
import 'package:soulstream/widgets/song_tile.dart';
import 'package:soulstream/widgets/music_shelves.dart';
import 'package:soulstream/screens/youtube_screen.dart';

import 'preview_checks.dart';

class _RecognitionCatalog extends YouTubeApiService {
  final requestedQueries = <String>[];

  @override
  Future<YouTubeSearchResult> searchCatalog(String query) async {
    requestedQueries.add(query);
    return const YouTubeSearchResult(items: [
      YouTubeVideoItem(
        videoId: 'recognize01',
        title: 'Real song result',
        channelTitle: 'An artist',
        thumbnailUrl: '',
      ),
    ]);
  }

  @override
  Future<List<CatalogEntry>> searchEntries(String query, CatalogKind kind) async => [];
}

/// Player/UI fixtures don't exercise real remote images. The separate artwork
/// suite tests decoded cover replacement; this fake avoids the cache plugin's
/// filesystem/database and cleanup timers in unrelated playback widget tests.
class _SyntheticUnavailableCoverCache extends Fake
    implements BaseCacheManager, ImageCacheManager {
  @override
  Stream<FileResponse> getFileStream(String url,
          {String? key, Map<String, String>? headers, bool withProgress = false}) =>
      Stream<FileResponse>.error(NetworkImageLoadException(
          statusCode: 400, uri: Uri.parse(url)));

  @override
  Stream<FileResponse> getImageFile(String url,
          {String? key, Map<String, String>? headers, bool withProgress = false,
          int? maxHeight, int? maxWidth}) =>
      getFileStream(url, key: key, headers: headers, withProgress: withProgress);
}

/// Only synthetic URLs are passed into the player and the native channel is
/// mocked. Neither resolver nor any audio server is contacted.
class _BackgroundFixtureCatalog extends YouTubeApiService {
  @override
  Stream<ResolvedAudio> songAudioFormats(String id,
      {required bool lowQuality}) async* {
    yield (uri: Uri.parse('https://example.test/fixture-$id.mp3'),
        bitrate: null, codec: 'MP3');
  }

  @override
  Future<void> warmPreviewStream(String videoId,
      {bool lowQuality = false}) async {}

  @override
  void invalidateAudio(String videoId, {required bool lowQuality}) {}
}

const _bridgeToken = '0123456789abcdef0123456789abcdef';

/// Local fixture exercising the actual bridge and PlayerManager, without
/// contacting Firebase or the network.
class _BridgeRoomBackend {
  _BridgeRoomBackend(SoulmatePlayback initial) : room = makeRoom(initial);
  SoulmateRoom room;
  final events = StreamController<SoulmateRoom?>.broadcast();
  static SoulmateRoom makeRoom(SoulmatePlayback playback) => SoulmateRoom(
    hostUid:'host', hostDisplayName:'Host', guestUid:'guest',
    participants:const {'host':'Host','guest':'Guest'}, sharedControls:true,
    expiresAtMs:DateTime.now().millisecondsSinceEpoch+soulmateLifetimeMs,
    playback:playback);
  void update(SoulmatePlayback playback) {
    room = makeRoom(playback);
    events.add(room);
  }
  void replay(SoulmateRoom old) => events.add(old);
}

class _BridgeFixtureTransport implements FirebaseSoulmateTransport {
  _BridgeFixtureTransport(this.uid, this.backend);
  @override final String uid;
  final _BridgeRoomBackend backend;
  @override bool connected = true;
  @override Stream<bool> get connectivity => const Stream<bool>.empty();
  @override int get serverNowMs => DateTime.now().millisecondsSinceEpoch;
  @override Stream<SoulmateRoom?> watchApprovedRoom(String token) =>
      backend.events.stream;
  @override Future<void> publish(String token, SoulmatePlayback playback) async {
    if (uid != 'host' || playback.revision != backend.room.playback.revision + 1) {
      throw const SoulmateRevisionChanged();
    }
    expect(playback.actorUid, isNull);
    expect(playback.command, isNull);
    backend.update(SoulmatePlayback.fromMap({
      ...playback.toMap(), 'serverAtMs':serverNowMs,
    }));
  }
  @override Future<void> command(String token, String action,
      {String? trackId, int? positionMs}) async {
    if (uid != 'guest' || !backend.room.sharedControls) throw StateError('Denied');
    final old = backend.room.playback;
    var playing = old.playing;
    var position = old.positionAt(serverNowMs);
    switch (action) {
      case 'play':
        if (playing) throw StateError('Already playing');
        playing = true;
      case 'pause':
        if (!playing) throw StateError('Already paused');
        playing = false;
      case 'seek':
        if (positionMs == null) throw StateError('Missing position');
        position = positionMs;
      default: throw StateError('Unsupported fixture action');
    }
    backend.update(SoulmatePlayback(provider:old.provider, trackId:old.trackId,
      positionMs:position, playing:playing, revision:old.revision+1,
      serverAtMs:serverNowMs, actorUid:uid, command:action));
  }
  @override Future<void> close() async { connected = false; }
  @override dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

Future<void> _waitForBridge(bool Function() condition, String reason) async {
  for (var i = 0; i < 150; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds:20));
  }
  expect(condition(), isTrue, reason:reason);
}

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
  MockStreamHandlerEventSink? lastNativeEvents;

  Directory? cacheDirectory;
  String? fixtureDownloadsDirectory;
  late final List<Song> offlineFixtures;
  Duration? lastLoadPosition;
  Uri? lastLoadUri;
  var failJustAudioLoad = false;
  final scans = <Map>[];
  bool denyScan = false;
  final seeks = <int>[];
  int? backBufferUs;
  int mediaLoads = 0;
  int durationUs = 12000000;
  bool rejectSpeed = false;
  Completer<void>? heldAudioLoad;
  Completer<void>? enteredAudioLoad;
  var holdNativePlayback = false;
  final pendingNativePlays = <String, Completer<void>>{};
  void releaseNativePlays() {
    for (final pending in pendingNativePlays.values.toList()) {
      if (!pending.isCompleted) pending.complete();
    }
    pendingNativePlays.clear();
  }

  void completeNativeTrack() {
    lastNativeEvents!.success(<String, dynamic>{
      'processingState': 4,
      'updateTime': DateTime.now().millisecondsSinceEpoch,
      'updatePosition': durationUs,
      'bufferedPosition': durationUs,
      'duration': durationUs,
      'icyMetadata': null,
      'currentIndex': 0,
      'androidAudioSessionId': 0,
    });
    releaseNativePlays();
  }

  void registerPlatformMocks() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(localAudioChannel, (call) async {
      if (call.method == 'scanLocalAudio') {
        scans.add(call.arguments as Map);
        if (denyScan) throw PlatformException(code: 'PERMISSION_DENIED');
      }
      return switch (call.method) {
        'getDownloadsDir' => fixtureDownloadsDirectory ?? '',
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
        final config = (call.arguments as Map)['audioLoadConfiguration'];
        final buffer = config?['androidLoadControl']?['backBufferDuration'];
        if (buffer is int) backBufferUs = buffer;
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
          // Real just_audio Play stays pending until playback pauses/ends.
          if (inner.method == 'play' && holdNativePlayback) {
            final held = Completer<void>();
            final previous = pendingNativePlays[id];
            if (previous != null && !previous.isCompleted) previous.complete();
            pendingNativePlays[id] = held;
            await held.future;
            if (identical(pendingNativePlays[id], held)) {
              pendingNativePlays.remove(id);
            }
            return <String, dynamic>{};
          }
          if (inner.method == 'pause' || inner.method == 'stop' ||
              inner.method == 'dispose') {
            final held = pendingNativePlays[id];
            if (held != null && !held.isCompleted) held.complete();
          }
          if (inner.method == 'setSpeed' && rejectSpeed) {
            throw PlatformException(code: 'rejected', message: 'Unsupported speed');
          }
          if (inner.method == 'load' || inner.method == 'seek') {
            final args = inner.arguments as Map;
            final loading = inner.method == 'load';
            final failed = loading && failJustAudioLoad;
            final position = (args[loading ? 'initialPosition' : 'position'] as int?) ?? 0;
            if (!loading) seeks.add(position);
            if (loading) {
              final held = heldAudioLoad;
              heldAudioLoad = null;
              if (held != null) {
                final entered = enteredAudioLoad;
                enteredAudioLoad = null;
                entered?.complete();
                await held.future;
              }
              mediaLoads++;
              lastNativeEvents = events;
              lastLoadPosition = Duration(microseconds: position);
              lastLoadUri = Uri.tryParse((args['audioSource'] as Map)['uri'] as String? ?? '');
            }
            events?.success(<String, dynamic>{
              'processingState': failed ? 2 : 3,
              'updateTime': DateTime.now().millisecondsSinceEpoch,
              'updatePosition': position,
              'bufferedPosition': 0,
              'duration': durationUs,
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
    CachedNetworkImageProvider.defaultCacheManager =
        _SyntheticUnavailableCoverCache();
    cacheDirectory = await Directory.systemTemp.createTemp('soulstream-playback-');
    offlineFixtures = List.generate(3, (i) => Song(
      id: 'download-fixture-$i',
      title: 'Offline fixture $i',
      downloadVideoId: i == 1 ? 'Abcd1234EFg' : '',
      artist: '',
      album: '',
      imageUrl: '',
      audioUrl: '${cacheDirectory!.path}/offline-fixture-$i.mp3',
      duration: const Duration(seconds: 12),
    ));
    for (final song in offlineFixtures) {
      await File(song.audioUrl).writeAsBytes([0xff, 0xfb, 0x90, 0x64]);
    }
    SharedPreferences.setMockInitialValues({
      // These are existing-user player/navigation fixtures; first-run analytics
      // consent has its own dedicated widget tests.
      AnalyticsConsent.storageKey: false,
      'downloaded_songs_v1': jsonEncode(offlineFixtures.map((s) => s.toJson()).toList()),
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
    await AnalyticsConsent.instance.ready;
    PlayerManager();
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
    scans.clear();
    denyScan = false;
    heldAudioLoad = null;
    enteredAudioLoad = null;
    holdNativePlayback = false;
    releaseNativePlays();
    fixtureDownloadsDirectory = null;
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

  test('Online selection of downloaded video loads local file immediately', () async {
    final player = PlayerManager();
    final old = player.autoPlayMix;
    player.setAutoPlayMix(false);
    final saved = offlineFixtures[1];
    final online = Song.fromJson({
      ...saved.toJson(),
      'id': 'different-home-card',
      'downloadVideoId': '',
      'youtubeVideoId': 'Abcd1234EFg',
      'audioUrl': 'https://music.youtube.com/watch?v=Abcd1234EFg',
    });
    try {
      final loads = mediaLoads;
      await player.playSong(online);
      expect(player.currentSong?.id, online.id);
      expect(lastLoadUri?.scheme, 'file');
      expect(lastLoadUri?.toFilePath(), saved.audioUrl);
      expect(player.streamSource, 'Downloaded Offline');
      expect(mediaLoads, loads + 1);
    } finally {
      await player.stopPlayback();
      player.setAutoPlayMix(old);
    }
  });

  for (final hostRole in [true, false]) {
    test('Soulmate ${hostRole ? "host" : "guest"} repeats Pause Play Seek with pending native Play', () async {
      final player = PlayerManager();
      final oldAuto = player.autoPlayMix;
      final online = Song.fromJson({
        ...offlineFixtures[1].toJson(), 'id':'yt_Abcd1234EFg',
        'downloadVideoId':'', 'youtubeVideoId':'Abcd1234EFg',
        'audioUrl':'https://music.youtube.com/watch?v=Abcd1234EFg',
      });
      await player.stopPlayback();
      player.setAutoPlayMix(false);
      holdNativePlayback = true;
      SoulmatePlayerBridge? bridge;
      _BridgeRoomBackend? backend;
      StreamSubscription<String>? failureSub;
      try {
        await player.playSong(online);
        await _waitForBridge(() => player.audioPlayer.playing &&
          pendingNativePlays.isNotEmpty, 'initial native Play is pending');
        final room = _BridgeRoomBackend(SoulmatePlayback(provider:'youtubeMusic',
          trackId:online.youtubeVideoId, positionMs:0, playing:true, revision:1,
          serverAtMs:DateTime.now().millisecondsSinceEpoch));
        backend = room;
        final guest = _BridgeFixtureTransport('guest',room);
        final active = SoulmatePlayerBridge(player,
          hostRole ? _BridgeFixtureTransport('host',room) : guest,
          _bridgeToken, host:hostRole);
        bridge = active;
        final failures = <String>[];
        failureSub = active.failures.listen(failures.add);
        await active.start();
        room.replay(room.room);
        await _waitForBridge(() => player.isPlaying &&
          player.audioPlayer.playing && pendingNativePlays.isNotEmpty,
          'accepted initial Play on current role');

        Future<void> control(String action, {int? position}) async {
          if (hostRole) {
            // Actual host bridge receives a server-authorized guest command.
            await guest.command(_bridgeToken,action,positionMs:position);
          } else if (action == 'seek') {
            // Actual guest UI interception sends a room command, not local seek.
            await player.seek(Duration(milliseconds:position!));
          } else {
            await player.togglePlayPause();
          }
        }
        for (final seekTo in [3000,7000]) {
          await control('pause');
          await _waitForBridge(() => !player.isPlaying &&
            !player.audioPlayer.playing && pendingNativePlays.isEmpty,
            'guest Pause applies to actual player');
          expect(room.room.playback.playing,isFalse);
          final stalePause = room.room;
          await control('play');
          await _waitForBridge(() => player.isPlaying &&
            player.audioPlayer.playing && pendingNativePlays.isNotEmpty,
            'guest Play dispatches without awaiting song completion');
          expect(room.room.playback.playing,isTrue);
          // Replay an old revision while the latest Play is still pending.
          room.replay(stalePause);
          final beforeSeek = seeks.length;
          await control('seek',position:seekTo);
          await _waitForBridge(() => seeks.length > beforeSeek &&
            (seeks.last ~/ 1000 - seekTo).abs() < 800,
            'next guest Seek applies while native Play remains pending');
          expect(player.audioPlayer.playing,isTrue);
          expect(pendingNativePlays,isNotEmpty);
          expect(room.room.playback.playing,isTrue);
        }
        await control('pause');
        await _waitForBridge(() => !player.audioPlayer.playing &&
          pendingNativePlays.isEmpty, 'later guest Pause still applies');
        expect(failures,isEmpty);
      } finally {
        // Release the mock even if the regression is present, so teardown
        // itself cannot hang waiting for an intentionally pending Play.
        holdNativePlayback = false;
        releaseNativePlays();
        await player.pausePlayback();
        await bridge?.close().timeout(const Duration(seconds:5));
        await failureSub?.cancel();
        if (backend != null) await backend.events.close();
        await player.stopPlayback();
        player.setAutoPlayMix(oldAuto);
      }
    });
  }

  testWidgets('Downloads row starts at selection and preserves the offline queue',
      (tester) async {
    final player = PlayerManager();
    final old = player.autoPlayMix;
    await tester.runAsync(() async {
      await player.stopPlayback();
      player.setAutoPlayMix(false);
    });
    try {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const DownloadsScreen(),
          )),
          child: const Text('Open offline downloads'),
        ),
      ))));
      await tester.tap(find.text('Open offline downloads'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(offlineFixtures[1].title));
      await tester.pump();
      expect(player.currentSong?.id, offlineFixtures[1].id);
      expect(player.queue.map((s) => s.id), offlineFixtures.map((s) => s.id));
      expect(player.queueTitle, 'Downloads');
      await tester.runAsync(() async {
        await player.playNext();
        expect(player.currentSong?.id, offlineFixtures[2].id);
        expect(lastLoadUri?.scheme, 'file');
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        await player.stopPlayback();
        player.setAutoPlayMix(old);
        for (final song in offlineFixtures) {
          await DownloadService().removeDownload(song);
        }
      });
    }
  });

  test('A completed current-track cache drives truthful seekable progress and local seeks', () async {
    final player = PlayerManager();
    final cache = PlaybackCache.instance;
    final before = cache.limitMb;
    const song = Song(
      id: 'active-seek-cache', title: 'Active seek cache', artist: '',
      album: '', imageUrl: '', audioUrl: 'https://example.test/seek-cache.mp3',
      duration: Duration(seconds: 12),
    );
    final requests = <Uri>[];
    final response = Completer<http.Response>();
    await cache.setLimitMb(128);
    try {
      await http.runWithClient(() async {
        await player.playSong(song, queue: const [song, queuedSong],
            queueTitle: 'Seek fixture');
        expect(lastLoadUri?.scheme, 'https');
        expect(player.bufferedListenable.value, lessThan(song.duration));
        response.complete(http.Response.bytes([0xff, 0xfb, 0x90, 0x64], 200,
            headers: {'content-type': 'audio/mpeg'}));
        for (var i = 0; i < 100 &&
            player.bufferedListenable.value != song.duration; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(player.bufferedListenable.value, song.duration);
        await player.pausePlayback();
        await player.seek(const Duration(seconds: 8));
        expect(lastLoadUri?.scheme, 'file');
        expect(lastLoadPosition, const Duration(seconds: 8));
        expect(player.isPlaying, isFalse);
        expect(player.queue.map((s) => s.id), [song.id, queuedSong.id]);
        expect(player.queueTitle, 'Seek fixture');
        expect(player.bufferedListenable.value, song.duration);
        await player.seek(const Duration(seconds: 2));
        expect(player.bufferedListenable.value, song.duration);
        expect(lastLoadUri?.scheme, 'file');
      }, () => MockClient((request) async {
        if (request.url == Uri.parse(song.audioUrl)) {
          requests.add(request.url);
          return response.future;
        }
        return http.Response('', 503);
      }));
      expect(requests, hasLength(1));
    } finally {
      if (!response.isCompleted) {
        response.complete(http.Response('', 503));
      }
      await player.stopPlayback();
      await cache.setLimitMb(before);
    }
  });

  test('Switching tracks and replaying uses complete cached audio offline',
      () async {
    final player = PlayerManager();
    final cache = PlaybackCache.instance;
    final before = cache.limitMb;
    await cache.setLimitMb(128);
    try {
      await http.runWithClient(() async {
        for (final song in [resumedSong, queuedSong]) {
          await cache.remember(song, 'stream', (
            uri: Uri.parse(song.audioUrl),
            source: 'Test stream',
            codec: 'MP3',
            bitrate: null,
            bitDepth: null,
            sampleRate: null,
          ));
        }
      }, () => MockClient((_) async => http.Response.bytes(
        [0xff, 0xfb, 0x90, 0x64],
        200,
        headers: {'content-type': 'audio/mpeg'},
      )));

      final audioRequests = <Uri>[];
      await http.runWithClient(() async {
        final cached = <Uri>[];
        for (final song in [resumedSong, queuedSong, resumedSong]) {
          await player.playSong(song);
          expect(player.currentSong?.id, song.id);
          expect(lastLoadUri?.scheme, 'file');
          cached.add(lastLoadUri!);
        }
        expect(cached.last, cached.first);
        expect(cached[1], isNot(cached.first));
      }, () => MockClient((request) async {
        if (request.url.host == 'example.test') audioRequests.add(request.url);
        return http.Response('', 503);
      }));
      expect(audioRequests, isEmpty);
    } finally {
      await player.stopPlayback();
      await cache.setLimitMb(before);
    }
  });

  testWidgets('Identify playing song reports unavailable and retries without opening Google',
      (tester) async {
    var probes = 0;
    final calls = <String>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(localAudioChannel, (call) async {
      calls.add(call.method);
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
                  builder: (_) => SongRecognitionDialog(player: PlayerManager()),
                ),
                child: const Text('Identify a song'),
              ),
            ),
          ),
        ));
        await tester.tap(find.text('Identify a song'));
        await tester.pumpAndSettle();
        expect(find.text('Start recording'), findsNothing);
        expect(find.text('Open Google Song Search'), findsNothing);
        expect(find.textContaining('currently unavailable'), findsOneWidget);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(probes, 2);
        expect(calls, isNot(contains('startHumming')));
        expect(calls, isNot(contains('openGoogleSongSearch')));
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(find.byType(SongRecognitionDialog), findsNothing);
      },
      () => MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/v1/auto-moods/song-recognition');
        probes++;
        return http.Response('{}', 404);
      }),
    );
  });

  testWidgets('Identify playing song sends audio only after explicit match and returns search query',
      (tester) async {
    await tester.runAsync(() => PlayerManager().stopPlayback());
    final clip = Uint8List.fromList(List<int>.filled(180, 7));
    final calls = <String>[];
    var uploads = 0;
    final api = _RecognitionCatalog();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(localAudioChannel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'startHumming' => true,
        'finishHumming' => clip,
        _ => null,
      };
    });
    await http.runWithClient(
      () async {
        await tester.pumpWidget(MaterialApp(home: YouTubeScreen(api: api)));
        await tester.tap(find.byTooltip('Expand search'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 320));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Identify playing song'), findsOneWidget);
        await tester.tap(find.byTooltip('Identify playing song'));
        await tester.pumpAndSettle();
        expect(find.textContaining('fingerprint'), findsOneWidget);
        expect(uploads, 0);
        expect(calls, isNot(contains('startHumming')));
        await tester.tap(find.text('Start recording'));
        await tester.pumpAndSettle();
        expect(calls, contains('startHumming'));
        expect(uploads, 0);
        await tester.tap(find.text('Match song'));
        await tester.pumpAndSettle();
        expect(uploads, 1);
        expect(calls, contains('finishHumming'));
        expect(find.text('Real song'), findsOneWidget);
        await tester.tap(find.text('Real song'));
        await tester.pumpAndSettle();
        expect(api.requestedQueries, ['Real song An artist']);
        expect(find.text('Real song result'), findsOneWidget);
        expect(find.byType(SongRecognitionDialog), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
      () => MockClient((request) async {
        if (request.url.path != '/v1/auto-moods/song-recognition') {
          return http.Response('{}', 503);
        }
        if (request.method == 'GET') {
          return http.Response('{"available":true,"provider":"shazamio"}', 200);
        }
        expect(request.method, 'POST');
        expect(request.headers['content-type'], 'audio/mp4');
        expect(request.bodyBytes, clip);
        uploads++;
        return http.Response('{"matches":[{"title":"Real song","artist":"An artist"}]}', 200);
      }),
    );
  });

  testWidgets('Identify playing song permission denial never uploads a clip',
      (tester) async {
    await tester.runAsync(() => PlayerManager().stopPlayback());
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(localAudioChannel, (call) async {
      return call.method == 'startHumming' ? false : null;
    });
    await http.runWithClient(
      () async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => SongRecognitionDialog(player: PlayerManager()),
                ),
                child: const Text('Identify a song'),
              ),
            ),
          ),
        ));
        await tester.tap(find.text('Identify a song'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Start recording'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Allow microphone access'), findsOneWidget);
        expect(find.text('Match song'), findsNothing);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
      },
      () => MockClient((request) async {
        expect(request.method, 'GET');
        return http.Response('{"available":true,"provider":"shazamio"}', 200);
      }),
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
      // The morph test checks panel state, not remote provider timing.
      SharedPreferences.setMockInitialValues({
        'lyrics_sources_enabled_v1': <String>[],
      });
      await LyricsSourcesConfig.instance.init();
      addTearDown(() async {
        SharedPreferences.setMockInitialValues({});
        await LyricsSourcesConfig.instance.init();
      });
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
      // Playback now opens the audio source before optional lyrics work.
      // Real platform/file futures must finish before fake-time morph pumps.
      final cache = PlaybackCache.instance;
      final originalCacheLimit = cache.limitMb;
      try {
        await tester.runAsync(() async {
          await cache.setLimitMb(0).timeout(const Duration(seconds: 8));
          await player.playSong(testSong, queue: [testSong])
              .timeout(const Duration(seconds: 8));
          expect(player.isLoadingTrack, isFalse);
          expect(player.isLoadingLyrics, isFalse);
        });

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
      expect(find.byIcon(Icons.headphones), findsNothing);
      expect(tester.getSize(find.byType(OutputControls)).height, 0);
      expect(find.text('Lyrics'), findsOneWidget);

      final prefs = AppPreferences.instance;
      await prefs.setFullScreenCoverArt(false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 340));
      final cover = find.byKey(const ValueKey('square_player_cover_art'));
      expect(cover, findsOneWidget);
      expect(tester.getSize(cover).aspectRatio, 1);
      expect(tester.getCenter(cover).dx,
          closeTo(tester.view.physicalSize.width / tester.view.devicePixelRatio / 2, 1));
      expect(player.currentSong?.id, testSong.id);
      await prefs.setFullScreenCoverArt(true);
      await tester.pump();
      expect(cover, findsNothing);

      await tester.tap(find.byTooltip('Song options'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.widgetWithText(TextButton, 'Like'), findsOneWidget);
      expect(find.byIcon(Icons.star_border), findsNothing);
      await tester.tap(find.text('Like'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      await tester.pump();
      expect(player.isFavorite(testSong), isTrue);
      await tester.tap(find.byTooltip('Song options'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Unlike'), findsOneWidget);
      await tester.tap(find.text('Unlike'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      await tester.pump();
      expect(player.isFavorite(testSong), isFalse);
      expect(find.text('Audio format unavailable'), findsNothing);
      expect(find.text('Low · <120 kbps'), findsNothing);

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
      expect(find.text('Lyrics unavailable'), findsOneWidget);

      // Perform a small downward drag (~4%) that snaps back to 1.0:
      // Lyrics state MUST remain intact (no mid-morph parent/Stack teardown).
      await tester.drag(find.byKey(const ValueKey('player_drag_handle')), const Offset(0, 28));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(ctrl.value, closeTo(1.0, 0.001));
      expect(find.text('Lyrics unavailable'), findsOneWidget);

      // Toggle Lyrics back off
      await tester.tap(find.text('Lyrics'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('Lyrics unavailable'), findsNothing);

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

      } finally {
        // A failed visual assertion must not strand a singleton player or
        // its serialized checkpoint/cache futures for subsequent tests.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.runAsync(() async {
          await player.stopPlayback().timeout(const Duration(seconds: 8));
          await cache.setLimitMb(originalCacheLimit).timeout(const Duration(seconds: 8));
        });
      }
    });
  });

  testWidgets('Full-player format waits quietly, reports measured codec and clears on track change', (tester) async {
    const mediaVolumeChannel = MethodChannel('com.soulstream.app/media_volume');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(mediaVolumeChannel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(mediaVolumeChannel, null));
    final player = PlayerManager();
    final cache = PlaybackCache.instance;
    final originalCacheLimit = cache.limitMb;
    const old = Song(
      id: 'format-known-old', title: 'Known old recording', artist: 'Fixture',
      artistId: 'UC-fixture-artist',
      album: '', imageUrl: '', audioUrl: 'https://example.test/format-old.mp3',
      duration: Duration(seconds: 12),
    );
    const next = Song(
      id: 'format-known-next', title: 'Known next recording', artist: 'Fixture',
      album: '', imageUrl: '', audioUrl: 'https://example.test/format-next.opus',
      duration: Duration(seconds: 12),
    );
    const unknown = Song(
      id: 'format-unknown-remote', title: 'Unknown recording', artist: 'Fixture',
      album: '', imageUrl: '', audioUrl: 'https://example.test/format-unknown',
      duration: Duration(seconds: 12),
    );

    SharedPreferences.setMockInitialValues({'lyrics_sources_enabled_v1': <String>[]});
    await LyricsSourcesConfig.instance.init();
    Completer<void>? heldLoad;
    try {
      await tester.runAsync(() async {
        await cache.setLimitMb(128).timeout(const Duration(seconds: 8));
        await http.runWithClient(() async {
          for (final (song, codec, bitrate) in [
            (old, 'MP3', 128000),
            (next, 'opus', 160000),
          ]) {
            await cache.remember(song, 'stream', (
              uri: Uri.parse(song.audioUrl), source: 'Fixture stream', codec: codec,
              bitrate: bitrate, bitDepth: null, sampleRate: null,
            )).timeout(const Duration(seconds: 8));
          }
        }, () => MockClient((_) async => http.Response.bytes(
          [0xff, 0xfb, 0x90, 0x64], 200,
          headers: {'content-type': 'audio/mpeg'},
        )));
        await player.playSong(old, queue: const [old, next, unknown])
            .timeout(const Duration(seconds: 8));
      });
      await tester.pumpWidget(const MaterialApp(home: PlayerScreen()));
      expect(find.text('MP3 · 128 kbps'), findsOneWidget);
      await tester.tap(find.byTooltip('Open artist'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final artistPage = tester.widget<CatalogScreen>(find.byType(CatalogScreen));
      expect(artistPage.entry.name, 'Fixture');
      expect(artistPage.entry.id, 'UC-fixture-artist');
      expect(player.currentSong, same(old));
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      late Future<void> loading;
      await tester.runAsync(() async {
        final entered = Completer<void>();
        heldAudioLoad = heldLoad = Completer<void>();
        enteredAudioLoad = entered;
        loading = player.playSong(next, queue: const [old, next, unknown]);
        await entered.future.timeout(const Duration(seconds: 8));
      });
      await tester.pump();
      expect(player.isLoadingTrack, isTrue);
      expect(find.text('MP3 · 128 kbps'), findsNothing);
      expect(find.text('Opus · 160 kbps'), findsNothing);
      expect(find.text('Audio format unavailable'), findsNothing);

      await tester.runAsync(() async {
        heldLoad!.complete();
        await loading.timeout(const Duration(seconds: 12));
      });
      expect(lastLoadUri?.scheme, 'file');
      expect(player.streamCodec, 'opus');
      expect(player.streamBitrate, 160000);
      await tester.pump();
      expect(find.text('Opus · 160 kbps'), findsOneWidget);
      expect(find.text('MP3 · 128 kbps'), findsNothing);
      await tester.tap(find.text('Opus · 160 kbps'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Low · <120 kbps'), findsNothing);

      await tester.runAsync(() async {
        await cache.setLimitMb(0).timeout(const Duration(seconds: 8));
        await player.playSong(unknown, queue: const [old, next, unknown])
            .timeout(const Duration(seconds: 8));
      });
      await tester.pump();
      expect(player.isLoadingTrack, isFalse);
      expect(find.text('Opus · 160 kbps'), findsNothing);
      expect(find.text('Audio format unavailable'), findsNothing);
    } finally {
      if (heldLoad case final hold? when !hold.isCompleted) hold.complete();
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await player.stopPlayback().timeout(const Duration(seconds: 8));
        await cache.setLimitMb(originalCacheLimit).timeout(const Duration(seconds: 8));
      });
      SharedPreferences.setMockInitialValues({});
      await LyricsSourcesConfig.instance.init();
    }
  }, timeout: const Timeout(Duration(seconds: 45)));

  testWidgets('Full player changes lyrics mid-song without reloading audio, lyrics or routing', (tester) async {
    tester.view.physicalSize = const Size(390, 830);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'lyrics_sources_order_v1': LyricsProvider.values.map((p) => p.name).toList(),
      'lyrics_sources_enabled_v1': ['lrclib'],
    });
    await LyricsSourcesConfig.instance.init();
    await AppPreferences.instance.init();
    final player = PlayerManager();
    var lookups = 0;
    var switches = 0;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(localAudioChannel, (call) async {
      if (call.method == 'switchOutput') switches++;
      if (call.method == 'mediaOutput') {
        return {'level': 7, 'max': 15, 'fixed': false, 'route': 'Phone'};
      }
      return null;
    });
    http.Client lyricClient() => MockClient((req) async {
      if (req.url.host != 'lrclib.net') return http.Response('', 404);
      lookups++;
      if (lookups == 1) return http.Response('', 503);
      return http.Response(jsonEncode({
        'trackName':queuedSong.title, 'artistName':queuedSong.artist,
        'duration':12, 'syncedLyrics':'[00:00]Opening\n[00:02]अर्ज़ किया है\n[00:06]Next line\n[00:09]End',
      }), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });
    await tester.runAsync(() => http.runWithClient(() async {
      final release = Completer<void>();
      final entered = Completer<void>();
      heldAudioLoad = release;
      enteredAudioLoad = entered;
      final playing = player.playSong(queuedSong, queue: const [queuedSong, resumedSong]);
      try {
        await entered.future.timeout(const Duration(seconds: 8));
        expect(lookups, 0, reason: 'lyrics must not compete with opening audio');
      } finally {
        release.complete();
        await playing.timeout(const Duration(seconds: 8));
      }
      await player.pausePlayback().timeout(const Duration(seconds: 8));
      await player.seek(const Duration(seconds: 3)).timeout(const Duration(seconds: 8));
      // The fetch was deliberately deferred until audio source readiness. Let
      // its real-zone mock finish before leaving this test client's scope.
      await (() async {
        while (player.isLoadingLyrics) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      })().timeout(const Duration(seconds: 6));
    }, lyricClient));
    final panel = ValueNotifier(true);
    addTearDown(() async {
      panel.dispose();
      SharedPreferences.setMockInitialValues({});
      await LyricsSourcesConfig.instance.init();
      await AppPreferences.instance.init();
    });
    await tester.pumpWidget(MaterialApp(home: PlayerScreen(lyricsNotifier: panel)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final loads = mediaLoads;
    expect(find.text('Retry lyrics'), findsNothing);
    final afterRetry = lookups;
    expect(afterRetry, greaterThanOrEqualTo(2),
        reason: 'the transient 503 must automatically recover before a manual retry');
    expect(find.text('arz kiya hai', findRichText: true), findsOneWidget);
    await tester.tap(find.byTooltip('Translate lyrics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final hinglish = find.widgetWithText(SwitchListTile, 'Hinglish (Latin letters)');
    expect(tester.widget<SwitchListTile>(hinglish).value, isTrue);
    await tester.tap(hinglish);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.widget<SwitchListTile>(hinglish).value, isFalse);
    Navigator.of(tester.element(find.text('Translate lyrics'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('अर्ज़ किया है', findRichText: true), findsOneWidget);
    final scriptPrefs = await SharedPreferences.getInstance();
    expect(scriptPrefs.getBool('lyrics_hinglish_v1'), isFalse);
    expect(player.positionListenable.value, const Duration(seconds: 3));
    expect(mediaLoads, loads);
    expect(lookups, afterRetry);
    expect(find.byTooltip('Lyrics'), findsOneWidget);
    expect(find.byTooltip('Queue'), findsOneWidget);
    expect(find.byTooltip('Audio output'), findsNothing);
    expect(find.byIcon(Icons.headphones_rounded), findsNothing);
    expect(find.text('Phone'), findsNothing);
    expect(find.text('LRCLIB'), findsNothing);
    expect(find.text('00:03'), findsOneWidget);
    expect(find.text('-00:09'), findsOneWidget);
    final controls = find.byType(OutputControls);
    final volume = find.descendant(of: controls, matching: find.byType(Slider));
    expect(volume, findsOneWidget);
    final lyricsButton = find.ancestor(
      of: find.byTooltip('Lyrics'),
      matching: find.byType(IconButton),
    );
    expect(tester.getBottomLeft(controls).dy, tester.getBottomLeft(lyricsButton).dy);
    expect(tester.getSize(controls).height, tester.getSize(volume).height + tester.getSize(lyricsButton).height);
    for (final style in [LyricsStyle.bitChord, LyricsStyle.spotlight, LyricsStyle.underline, LyricsStyle.stacked, LyricsStyle.classic, LyricsStyle.kinetic, LyricsStyle.cinematicFlow]) {
      await tester.tap(find.text('Lyrics Style'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.ensureVisible(find.text(style.label));
      await tester.tap(find.text(style.label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 380));
      expect(LyricsAppearance.instance.value, style);
      expect(find.text('अर्ज़ किया है', findRichText: true), findsOneWidget);
      expect(find.text('Next line'), findsOneWidget);
      if (style == LyricsStyle.stacked) {
        expect(find.text('Opening'), findsNothing);
        expect(find.text('End'), findsNothing);
      }
      expect(player.positionListenable.value, const Duration(seconds: 3));
      expect(player.audioPlayer.playing, isFalse);
      expect(player.currentSong, same(queuedSong));
      expect(mediaLoads, loads);
      expect(lookups, afterRetry);
      expect(switches, 0);
    }
    await tester.tap(find.byTooltip('Queue'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Lyrics Style'), findsNothing);
    expect(find.text('Continue Playing'), findsOneWidget);
    expect(find.byTooltip('Shuffle'), findsOneWidget);
    expect(find.text(resumedSong.title), findsOneWidget);
    expect(player.currentSong, same(queuedSong));
    expect(player.positionListenable.value, const Duration(seconds: 3));
    expect(mediaLoads, loads);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => player.stopPlayback());
  });

  group('MainNavigationScreen dimensional tabs & dock synchronization', () {
    testWidgets(
        'Switches across adjacent & distant tabs preserving tab state without errors',
        (tester) async {
      const mediaVolumeChannel = MethodChannel('com.soulstream.app/media_volume');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(mediaVolumeChannel, (_) async => null);
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(mediaVolumeChannel, null));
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

      expect(scans, isEmpty, reason: 'Home and other tabs must never request media access');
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
      await tester.pump(); // Mount the search portal.
      await tester.pump(const Duration(milliseconds: 16)); // Begin expanding.
      expect(tester.testTextInput.isVisible, isFalse);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);
      addTearDown(tester.view.resetViewInsets);
      tester.view.viewInsets = const FakeViewPadding(bottom: 100);
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.byType(TextField), findsOneWidget);
      tester.view.resetViewInsets();
      await tester.pump();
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
      await tester.runAsync(() => player.playSong(testSong, queue: const [testSong])
          .timeout(const Duration(seconds: 8)));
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
          // Complete the intentionally failed mocked load in the real zone.
          await tester.runAsync(() => player.playSong(
            failingSong,
            queue: const [failingSong],
            queueTitle: 'Chill Mix',
          ).timeout(const Duration(seconds: 8)));
          await tester.pump(const Duration(milliseconds: 40));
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

  testWidgets('Appearance cover switches update independently and persist', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 3200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final prefs = AppPreferences.instance;
    await prefs.setFullScreenCoverArt(true);
    await prefs.setFullScreenPageArtwork(false);
    addTearDown(() async {
      await prefs.setFullScreenCoverArt(true);
      await prefs.setFullScreenPageArtwork(false);
    });
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pump();
    await tester.tap(find.text('Appearance'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    final playerTile = find.widgetWithText(SwitchListTile, 'Full-screen cover art');
    final pageTile = find.widgetWithText(SwitchListTile, 'Full-screen album & playlist artwork');
    expect(tester.widget<SwitchListTile>(playerTile).value, isTrue);
    expect(tester.widget<SwitchListTile>(pageTile).value, isFalse);
    await tester.tap(pageTile);
    await tester.pump();
    expect(tester.widget<SwitchListTile>(playerTile).value, isTrue);
    expect(tester.widget<SwitchListTile>(pageTile).value, isTrue);
    await tester.tap(playerTile);
    await tester.pump();
    await prefs.init();
    await tester.pump();
    expect(tester.widget<SwitchListTile>(playerTile).value, isFalse);
    expect(tester.widget<SwitchListTile>(pageTile).value, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Personal lossless source setup is opt-in and rejects HTTP',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final source = AudioSources.instance.navidrome;
    source.disconnect();
    addTearDown(source.disconnect);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pump();
    await tester.tap(find.text('Playback'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.tap(find.text('Sources'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('SpotiFLAC add-on'), findsOneWidget);
    expect(find.text('TIDAL HiFi API'), findsOneWidget);
    await tester.tap(find.text('Navidrome / OpenSubsonic'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byType(TextFormField), findsNWidgets(2));
    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.last).obscureText, isTrue);
    await tester.enterText(find.byType(TextFormField).first, 'http://library.example');
    await tester.enterText(find.byType(TextFormField).last, 'test-key');
    await tester.tap(find.widgetWithText(FilledButton, 'Connect'));
    await tester.pump();
    expect(find.text('Enter your HTTPS server base URL.'), findsOneWidget);
    expect(source.connected, isFalse);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Playback reflects a saved sleep fade toggle without navigating back', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 3800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pump();
    expect(find.text('AUDIO QUALITY'), findsNothing);
    expect(find.text('Downloads'), findsOneWidget);
    await tester.tap(find.text('Playback'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    await tester.pump();
    for (final text in ['Sources', 'Streaming quality', 'Download quality', 'Data saver',
        'Dolby Atmos', 'Equalizer', 'Playback speed']) {
      expect(find.text(text), findsOneWidget);
    }
    expect(tester.getTopLeft(find.text('AUDIO QUALITY')).dy,
        lessThan(tester.getTopLeft(find.text('AUDIO OUTPUT & HARDWARE')).dy));
    final tile = find.widgetWithText(SwitchListTile, 'Fade out before pausing');
    final before = tester.widget<SwitchListTile>(tile).value;
    await tester.ensureVisible(tile);
    await tester.pump();
    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('fade_out_on_pause'), !before);
    expect(PlayerManager().fadeOutOnPause, !before);
    expect(tester.widget<SwitchListTile>(tile).value, !before,
        reason: 'The open Playback page must reflect the stored fade value');
    for (final title in ['Prefer USB DAC', 'Dolby Atmos', 'Loudness normalization',
        'Automix [Beta]', 'Bit-perfect output', 'Skip silence', 'Data saver']) {
      final control = find.widgetWithText(SwitchListTile, title);
      final was = tester.widget<SwitchListTile>(control).value;
      await tester.ensureVisible(control);
      await tester.pump();
      await tester.tap(control);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.widget<SwitchListTile>(control).value, !was, reason: title);
      await tester.tap(control);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Search opens Playback and reveals the correct quality setting', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, 'Download quality');
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(ListTile), matching: find.text('Download quality')).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('Playback'), findsOneWidget);
    expect(find.text('Download quality').hitTestable(), findsOneWidget);
    expect(find.text('Streaming quality'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Local Music is opt-in and denial leaves the library usable', (tester) async {
    denyScan = true;
    await tester.pumpWidget(const MaterialApp(home: LibraryScreen()));
    await tester.pump();
    expect(scans, isEmpty);
    final libraryScroll = find.descendant(
      of: find.byType(LibraryScreen),
      matching: find.byWidgetPredicate(
        (widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    Future<void> openLocal() async {
      final local = find.text('Local Music');
      await tester.scrollUntilVisible(local, 120, scrollable: libraryScroll);
      await tester.tap(local);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
    }
    await openLocal();
    expect(scans.single, {'localMusic': true, 'requestAgain': false});
    expect(find.text('Grant & rescan'), findsOneWidget);
    await tester.pageBack();
    for (var i = 0;
        i < 15 && find.byType(LocalMusicScreen).evaluate().isNotEmpty;
        i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(LocalMusicScreen), findsNothing);
    expect(find.byType(LibraryScreen), findsOneWidget);
    final downloads = find.text('Downloads');
    // Downloads may be outside the lazily mounted viewport after navigation.
    await tester.scrollUntilVisible(downloads, -120, scrollable: libraryScroll);
    await tester.pump();
    expect(downloads.hitTestable(), findsOneWidget);
    expect(scans, hasLength(1));
    await openLocal();
    expect(scans.last['requestAgain'], isFalse);
    denyScan = false;
    await tester.tap(find.text('Grant & rescan'));
    await tester.pump();
    await tester.pump();
    expect(scans.last, {'localMusic': true, 'requestAgain': true});
    expect(scans, hasLength(3));
    expect(find.text('No local audio files found on this device'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('Blocked catalog songs cannot play or enter the queue', () async {
    final player = PlayerManager();
    const blocked = Song(
      id: 'yt_PkMkRsfTH2k',
      title: 'VALHALLA CALLING',
      artist: 'Ragal Ironbull',
      album: '',
      imageUrl: '',
      audioUrl: 'https://music.youtube.com/watch?v=PkMkRsfTH2k',
      youtubeVideoId: 'PkMkRsfTH2k',
      duration: Duration(minutes: 3),
    );
    final before = player.currentSong;
    final queue = player.queue;
    final loads = mediaLoads;
    await player.playSong(blocked);
    player.addToQueue(blocked);
    player.playNextInQueue(blocked);
    expect(player.currentSong, before);
    expect(player.queue, queue);
    expect(mediaLoads, loads);
  });

  test('Identified AI stays out of automatic queue but explicit song search can enqueue and play', () async {
    final player = PlayerManager();
    final oldMix = player.autoPlayMix;
    try {
      await player.stopPlayback();
      player.setAutoPlayMix(false);
      await player.playSong(resumedSong);
      const item = YouTubeVideoItem(
        videoId: 'AIsearch001',
        title: 'Night Waves (AI Cover)',
        channelTitle: 'AI artist',
        thumbnailUrl: '',
      );
      final automatic = item.toSong();
      final manual = item.toSong(explicitSearchSelection: true);
      player.addToQueue(automatic);
      expect(player.queue.any((s) => s.youtubeVideoId == item.videoId), isFalse);
      player.addToQueue(manual);
      expect(player.queue.last.youtubeVideoId, item.videoId);
      expect(player.queue.last.explicitSearchSelection, isTrue);
      player.playNextInQueue(manual);
      expect(player.queue[player.currentIndex + 1].youtubeVideoId, item.videoId);
      // Exercise the explicit YouTube playback handoff without a live stream.
      final video = Song.fromJson({...manual.toJson(),
        'audioUrl': 'https://www.youtube.com/watch?v=${item.videoId}'});
      await player.playSong(video);
      expect(player.requestedYouTubeSong?.youtubeVideoId, item.videoId);
      player.clearYouTubeRequest();
    } finally {
      await player.stopPlayback();
      player.setAutoPlayMix(oldMix);
    }
  });

  testWidgets('Catalog playlist row plays one track; Play all and queue jump preserve order',
      (tester) async {
    final player = PlayerManager();
    final old = player.autoPlayMix;
    await tester.runAsync(() async {
      await player.stopPlayback();
      player.setAutoPlayMix(false);
    });
    const first = YouTubeVideoItem(videoId: 'qazwsxedcrf', title: 'Collection first',
        channelTitle: 'Playlist artist', thumbnailUrl: '');
    const second = YouTubeVideoItem(videoId: 'plmoknijbuh', title: 'Collection second',
        channelTitle: 'Playlist artist', thumbnailUrl: '');
    Future<void> show() async {
      await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: PlaylistTracksScreen(
        catalog: YouTubeApiService(),
        playlist: const (id: 'VLFixture', title: 'Playlist fixture',
            subtitle: '', artwork: ''),
        initialTracks: const YouTubeSearchResult(items: [first, second]),
      )));
      await tester.pump();
    }
    await show();
    await tester.runAsync(() async { await tester.tap(find.text('Collection second')); });
    await tester.pump();
    expect(player.currentSong?.youtubeVideoId, second.videoId);
    expect(player.queue.map((song) => song.youtubeVideoId), [second.videoId]);

    await show();
    await tester.runAsync(() async { await tester.tap(find.text('Play all')); });
    await tester.pump();
    expect(player.currentSong?.youtubeVideoId, first.videoId);
    expect(player.queue.map((song) => song.youtubeVideoId),
        [first.videoId, second.videoId]);
    await tester.runAsync(() async { unawaited(player.playQueueItem(1)); });
    await tester.pump();
    expect(player.currentSong?.youtubeVideoId, second.videoId);
    expect(player.queue.map((song) => song.youtubeVideoId),
        [first.videoId, second.videoId]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await player.stopPlayback();
      player.setAutoPlayMix(old);
    });
  });

  testWidgets('Individual Quick Picks seeds radio; Off preserves manual and Play all',
      (tester) async {
    final player = PlayerManager();
    const seed = Song(id: 'yt_abcdefghijk', title: 'Lehanga', artist: 'Seed Artist',
      album: '', imageUrl: '', duration: Duration(seconds: 12),
      audioUrl: 'https://music.youtube.com/watch?v=abcdefghijk',
      youtubeVideoId: 'abcdefghijk');
    const displayed = [seed, queuedSong, resumedSong];
    final replies = <Completer<List<YouTubeVideoItem>>>[];
    final seeds = <String>[];
    List<YouTubeVideoItem> result(String id) => [
      YouTubeVideoItem(videoId: id, title: 'Related song',
        channelTitle: 'Seed Artist - Topic', thumbnailUrl: '',
        duration: const Duration(minutes: 3, seconds: 20)),
    ];
    player.autoPlayMixLoaderForTesting = (song) {
      seeds.add(song.youtubeVideoId);
      final reply = Completer<List<YouTubeVideoItem>>();
      replies.add(reply);
      return reply.future;
    };
    addTearDown(() => player.autoPlayMixLoaderForTesting = null);

    await tester.runAsync(() async {
      await player.stopPlayback();
      player.setAutoPlayMix(false);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(
        width: 365,
        child: SingleChildScrollView(child: HomeRecommendations(
          picks: displayed,
          refreshCount: 0,
          loadMood: (_) async => [],
          onPlay: (song, queue, title, origin) {
            unawaited(player.playSong(song, queue: queue,
                queueTitle: title, origin: origin));
          },
          onMore: (_) {},
        )),
      ))));
      await tester.pump();
      final cover = find.descendant(of: find.byType(PageView),
          matching: find.byType(InkWell)).hitTestable().first;
      await tester.runAsync(() async { await tester.tap(cover); });
      await tester.pump();
      expect(player.currentSong?.id, seed.id);
      expect(player.hasListAutoPlayContext, false);
      expect(player.queue.map((track) => track.id), [seed.id]);
      expect(seeds, isEmpty);

      await tester.runAsync(() async { player.setAutoPlayMix(true); });
      await tester.pump();
      expect(seeds, [seed.youtubeVideoId]);
      expect(player.isFindingAutoPlay, isTrue);
      await tester.runAsync(() async { player.setAutoPlayMix(false); });
      await tester.runAsync(() async { player.setAutoPlayMix(true); });
      await tester.pump();
      expect(seeds, [seed.youtubeVideoId, seed.youtubeVideoId]);
      await tester.runAsync(() async { replies[0].complete(result('zyxwvutsrqp')); });
      await tester.pump();
      expect(player.queue.map((track) => track.id), [seed.id]);
      expect(player.isFindingAutoPlay, isTrue);
      await tester.runAsync(() async { player.addToQueue(queuedSong); });
      await tester.runAsync(() async { replies[1].complete(result('qwertyuiopa')); });
      await tester.pumpAndSettle();
      expect(player.queue.map((track) => track.id),
          [seed.id, queuedSong.id, 'yt_qwertyuiopa']);
      await tester.runAsync(() async { player.addToQueue(resumedSong); });
      expect(player.queue.map((track) => track.id),
          [seed.id, queuedSong.id, resumedSong.id, 'yt_qwertyuiopa']);
      await tester.runAsync(() async { player.removeFromQueue(2); });

      await tester.runAsync(() async { player.setAutoPlayMix(false); });
      await tester.pump();
      expect(player.currentSong?.id, seed.id);
      expect(player.queue.map((track) => track.id), [seed.id, queuedSong.id]);

      await tester.runAsync(() async { await tester.tap(find.byKey(const ValueKey('quick_picks_play_all'))); });
      await tester.pump();
      expect(player.hasListAutoPlayContext, true);
      expect(player.queue.map((track) => track.id),
          displayed.map((track) => track.id));
      expect(seeds, hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((request) async {
      if (request.url.path.endsWith('/player')) {
        return http.Response(jsonEncode({
          'playabilityStatus': {'status': 'OK'},
          'streamingData': {
            'adaptiveFormats': [
              {
                'itag': 140,
                'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                'averageBitrate': 129000,
                'url': 'https://rr1---sn-test.googlevideo.com/videoplayback',
              },
            ],
          },
        }), 200);
      }
      return http.Response('{}', 404);
    }));
    await tester.runAsync(() async {
      await player.stopPlayback();
      player.setAutoPlayMix(true);
    });
  });

  testWidgets('List AutoPlay controls switch queue without restarting and reject late radio',
      (tester) async {
    tester.view.physicalSize = const Size(390, 830);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final player = PlayerManager();
    final old = player.autoPlayMix;
    const seed = Song(id: 'resume-list-seed', title: 'Current list song',
      artist: 'Seed Artist', album: '', imageUrl: '', duration: Duration(seconds: 12),
      audioUrl: 'https://example.test/current.mp3');
    // Local metadata allows the same bounded radio fallback as Downloads.
    final reply = Completer<List<YouTubeVideoItem>>();
    final local = Song.fromJson({...seed.toJson(), 'audioUrl': 'content://media/external/audio/media/101'});
    final manual = Song.fromJson({...queuedSong.toJson(), 'id': 'manual-list-test'});
    final loadsBeforeStart = mediaLoads;
    player.autoPlayMixLoaderForTesting = (_) => reply.future;
    final panel = ValueNotifier(true);
    addTearDown(() { panel.dispose(); player.autoPlayMixLoaderForTesting = null; });
    await tester.runAsync(() async {
      await player.stopPlayback();
      player.setAutoPlayMix(false);
      await player.playSong(local, queue: [local, queuedSong, resumedSong], queueTitle: 'Liked Songs');
      await player.pausePlayback();
      await player.seek(const Duration(seconds: 3));
      player.setAutoPlayMix(true);
    });
    try {
      expect(mediaLoads, greaterThan(loadsBeforeStart));
      final loads = mediaLoads;
      final position = player.positionListenable.value;
      expect(player.hasListAutoPlayContext, true);
      expect(player.listAutoPlayMode, ListAutoPlayMode.continueList);
      await tester.pumpWidget(MaterialApp(home: PlayerScreen(lyricsNotifier: panel)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.byTooltip('Queue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Continue this list'), findsOneWidget);
      expect(find.text('Play similar songs'), findsOneWidget);
      await tester.runAsync(() async {
        tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Play similar songs')).onSelected!(true);
      });
      await tester.pump();
      expect(player.listAutoPlayMode, ListAutoPlayMode.similarSongs);
      expect(player.queue, [local]);
      expect(player.currentSong, same(local));
      expect(player.positionListenable.value, position);
      expect(player.audioPlayer.playing, isFalse);
      expect(mediaLoads, loads);
      await tester.runAsync(() async => player.playNextInQueue(manual));
      await tester.pump();
      await tester.runAsync(() async {
        tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Continue this list')).onSelected!(true);
      });
      await tester.pump();
      expect(player.queue, [local, manual, queuedSong, resumedSong]);
      reply.complete(const [YouTubeVideoItem(videoId: 'abcdefghijk', title: 'Radio',
          channelTitle: 'Seed Artist', thumbnailUrl: '', duration: Duration(minutes: 3))]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(player.queue, [local, manual, queuedSong, resumedSong]);
      expect(player.currentSong, same(local));
      expect(mediaLoads, loads);
      await tester.runAsync(() async {
        tester.widget<IconButton>(find.byWidgetPredicate((w) => w is IconButton && w.tooltip == 'AutoPlay')).onPressed!();
      });
      await tester.pump();
      expect(find.text('Play similar songs'), findsNothing);
    } finally {
      if (!reply.isCompleted) reply.complete(const []);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        await player.stopPlayback();
        player.setAutoPlayMix(old);
      });
    }
  });

  test('Empty list radio retries once then restores guarded remaining songs',
      () async {
    final player = PlayerManager();
    final old = player.autoPlayMix;
    final seed = Song.fromJson({...resumedSong.toJson(), 'id': 'local-radio-recovery',
      'artist': 'YouTube Music', 'audioUrl': 'content://media/external/audio/media/102'});
    var requests = 0;
    player.autoPlayMixLoaderForTesting = (_) async {
      requests++;
      return [];
    };
    addTearDown(() => player.autoPlayMixLoaderForTesting = null);
    await player.stopPlayback();
    player.setAutoPlayMix(false);
    await player.playSong(seed, queue: [seed, queuedSong], queueTitle: 'Downloads');
    await player.pausePlayback();
    player.setAutoPlayMix(true);
    try {
      final loads = mediaLoads;
      expect(requests, 0);
      player.setListAutoPlayMode(ListAutoPlayMode.similarSongs);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(requests, 1);
      expect(player.queue, [seed]);
      await Future<void>.delayed(const Duration(seconds: 1));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(requests, 2);
      expect(player.listAutoPlayMode, ListAutoPlayMode.continueList);
      expect(player.queue, [seed, queuedSong]);
      expect(player.currentSong, same(seed));
      expect(mediaLoads, loads);
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(requests, 2, reason: 'automatic retries are bounded');
    } finally {
      await player.stopPlayback();
      player.setAutoPlayMix(old);
    }
  });

  test('Shuffle honors Play next on a manual queue without enabling AutoPlay',
      () async {
    final player = PlayerManager();
    final old = player.autoPlayMix;
    await player.stopPlayback();
    player.setAutoPlayMix(false);
    if (!player.isShuffling) player.toggleShuffle();
    addTearDown(() async {
      if (player.isShuffling) player.toggleShuffle();
      await player.stopPlayback();
      player.setAutoPlayMix(old);
    });
    await player.playSong(resumedSong, queue: [resumedSong, queuedSong]);
    final pin = Song.fromJson({...queuedSong.toJson(), 'id': 'pinned'});
    player.playNextInQueue(pin);
    await player.playNext();
    expect(player.currentSong, same(pin));
    await player.playNext();
    expect(player.currentSong, same(queuedSong));
    expect(player.queue, [resumedSong, pin, queuedSong]);
    expect(player.autoPlayMix, isFalse);
  });

  test('Signed-out Quick Picks seeks retain the player, stream and queue without a scan', () async {
    final player = PlayerManager();
    await YouTubeMusicAuth().signOut();
    durationUs = 180000000;
    addTearDown(() async {
      durationUs = 12000000;
      await player.stopPlayback();
    });
    const song = Song(id: 'seek', title: 'Retained', artist: 'Tests', album: '',
      audioUrl: 'https://example.test/retained.mp3', imageUrl: '',
      duration: Duration(seconds: 180));
    const songs = [song, queuedSong];
    await player.playSong(song, queue: songs, queueTitle: 'Quick Picks');
    expect(player.audioPlayer.playing, isTrue);
    expect(backBufferUs, const Duration(seconds: 45).inMicroseconds);
    final original = player.audioPlayer;
    final loads = mediaLoads;
    final uri = lastLoadUri;
    seeks.clear();
    await player.seek(const Duration(seconds: 94));
    await player.seek(const Duration(seconds: 70));
    expect(player.audioPlayer.playing, isTrue);
    await player.pausePlayback();
    for (final second in [4, 163]) {
      final target = Duration(seconds: second);
      await player.seek(target);
      expect(player.audioPlayer.position, target);
      expect(player.audioPlayer.playing, isFalse);
    }
    expect(seeks, [94000000, 70000000, 4000000, 163000000]);
    expect(identical(original, player.audioPlayer), isTrue);
    expect(mediaLoads, loads);
    expect(lastLoadUri, uri);
    expect(player.currentIndex, 0);
    expect(player.queue, songs);
    expect(scans, isEmpty);
  });

  test('Previous restarts in place, steps through actual history and keeps pause', () async {
    final player = PlayerManager();
    durationUs = 150000000;
    addTearDown(() async {
      durationUs = 12000000;
      await player.stopPlayback();
    });
    final songs = List.generate(4, (i) => Song(id: 'prev$i', title: 'Track $i',
      artist: 'Tests', album: '', audioUrl: 'https://example.test/$i.mp3',
      imageUrl: '', duration: const Duration(seconds: 150)));
    await player.playSong(songs[0], queue: songs, queueTitle: 'Original');
    await player.playQueueItem(3);
    await player.pausePlayback();
    await player.seek(const Duration(seconds: 30));
    final loads = mediaLoads;
    await player.playPrevious();
    expect(player.currentIndex, 3);
    expect(player.audioPlayer.position, Duration.zero);
    expect(mediaLoads, loads);
    expect(player.audioPlayer.playing, isFalse);
    await player.playPrevious();
    expect(player.currentIndex, 0); // jumped over 1 and 2
    expect(player.audioPlayer.playing, isFalse);
    await player.seek(const Duration(seconds: 1));
    final firstLoads = mediaLoads;
    await player.playPrevious();
    expect(player.currentIndex, 0);
    expect(player.audioPlayer.position, Duration.zero);
    expect(mediaLoads, firstLoads);
    for (final second in [1, 3]) {
      await player.playQueueItem(1);
      await player.pausePlayback();
      await player.seek(Duration(seconds: second));
      await player.playPrevious();
      expect(player.currentIndex, 0);
      expect(player.audioPlayer.playing, isFalse);
    }
    await player.playQueueItem(2);
    await player.seek(const Duration(seconds: 30));
    final beforeRapid = mediaLoads;
    await Future.wait([player.playPrevious(), player.playPrevious()]);
    expect(player.currentIndex, 0);
    expect(mediaLoads, beforeRapid + 1);
    expect(player.audioPlayer.playing, isTrue);
    expect(player.queue, songs);
    expect(player.queueTitle, 'Original');
  });

  test('Explicit dislike evicts exact pending and current copies without library deletion', () async {
    final player = PlayerManager();
    final store = DislikedTracks.instance;
    final oldAuto = player.autoPlayMix;
    final oldLoop = player.loopMode;
    // The Downloads navigation test deliberately removed its three seeded
    // downloads. Create a real, newly registered download here so retention
    // checks exercise an existing file and a nonempty download collection.
    final downloads = DownloadService();
    final dir = await Directory.systemTemp.createTemp('dislike-retains-download-');
    final downloadSource = Song.fromJson({
      ...offlineFixtures[1].toJson(),
      'audioUrl': 'https://example.test/dislike-fixture.mp3',
    });
    fixtureDownloadsDirectory = dir.path;
    addTearDown(() async {
      await downloads.removeDownload(downloadSource);
      if (await dir.exists()) await dir.delete(recursive: true);
      fixtureDownloadsDirectory = null;
    });
    const bytes = [0xff, 0xfb, 0x90, 0x64];
    expect(await http.runWithClient(
      () => downloads.downloadSong(downloadSource),
      () => MockClient((request) async => request.url == Uri.parse(downloadSource.audioUrl)
          ? http.Response.bytes(bytes, 200, headers: {
              'content-type': 'audio/mpeg', 'content-length': '${bytes.length}',
            })
          : http.Response('', 404)),
    ), isTrue);
    final original = downloads.downloads.singleWhere((s) => s.id == downloadSource.id);
    expect(await File(original.audioUrl).readAsBytes(), bytes);
    final next = offlineFixtures[2];
    final earlier = offlineFixtures[0];
    for (final song in [earlier, next]) {
      await File(song.audioUrl).writeAsBytes(bytes);
    }
    final online = Song.fromJson({
      ...original.toJson(), 'id': 'online-copy', 'downloadVideoId': '',
      'youtubeVideoId': 'Abcd1234EFg',
      'audioUrl': 'https://music.youtube.com/watch?v=Abcd1234EFg',
    });
    final playlist = player.createPlaylist('Dislike test saved playlist');
    player.addSongToPlaylist(playlist.id, original);
    final wasFavorite = player.isFavorite(original);
    if (!wasFavorite) player.toggleFavorite(original);
    final beforeDownloads = downloads.downloads.map((s) => s.id).toList();
    expect(beforeDownloads, contains(original.id));
    void loop(LoopModeOption value) {
      while (player.loopMode != value) { player.cycleLoopMode(); }
    }
    addTearDown(() async {
      if (store.hides(original)) await player.toggleRecommendationDislike(original);
      await player.stopPlayback();
      if (!wasFavorite && player.isFavorite(original)) player.toggleFavorite(original);
      player.deletePlaylist(playlist.id);
      player.setAutoPlayMix(oldAuto);
      loop(oldLoop);
    });
    player.setAutoPlayMix(false);
    loop(LoopModeOption.off);
    if (store.hides(original)) await player.toggleRecommendationDislike(original);
    await player.playSong(earlier, queue: [earlier, original, online, next],
        queueTitle: 'Dislike queue');
    player.addToQueue(original);
    final loads = mediaLoads;
    expect(await player.toggleRecommendationDislike(online), true);
    expect(player.currentSong?.id, earlier.id);
    expect(player.currentIndex, 0);
    expect(player.queue, [earlier, next]);
    expect(mediaLoads, loads);
    expect(store.hides(original), isTrue);

    // A later explicit manual choice is still allowed, even while hidden.
    await player.playSong(original, queue: [original, online, next],
        queueTitle: 'Manual selection');
    expect(player.currentSong?.id, original.id);
    expect(await player.toggleRecommendationDislike(online), false);
    expect(player.queue, [original, online, next]);

    loop(LoopModeOption.one);
    expect(player.audioPlayer.playing, isTrue);
    expect(await player.toggleRecommendationDislike(online), true);
    expect(player.currentSong?.id, next.id);
    expect(player.queue, [next]);
    expect(player.currentIndex, 0);
    expect(player.audioPlayer.playing, isTrue);
    expect(player.loopMode, LoopModeOption.one);
    expect(player.queueTitle, 'Manual selection');
    expect(player.playlists.singleWhere((p) => p.id == playlist.id).songs,
        contains(original));
    expect(player.isFavorite(original), isTrue);
    expect(player.history.map((s) => s.id), contains(original.id));
    expect(downloads.downloads.map((s) => s.id).toList(), beforeDownloads);
    expect(downloads.isDownloaded(original), isTrue);
    expect(await File(original.audioUrl).readAsBytes(), bytes);
  });

  test('Disliking paused current preserves pause and exhausted queue stops safely', () async {
    final player = PlayerManager();
    final store = DislikedTracks.instance;
    final oldAuto = player.autoPlayMix;
    final oldLoop = player.loopMode;
    final selected = offlineFixtures[1];
    final next = offlineFixtures[2];
    final prior = offlineFixtures[0];
    void loop(LoopModeOption value) {
      while (player.loopMode != value) { player.cycleLoopMode(); }
    }
    addTearDown(() async {
      if (store.hides(selected)) await player.toggleRecommendationDislike(selected);
      await player.stopPlayback();
      player.setAutoPlayMix(oldAuto);
      loop(oldLoop);
    });
    player.setAutoPlayMix(false);
    loop(LoopModeOption.one);
    if (store.hides(selected)) await player.toggleRecommendationDislike(selected);
    await player.playSong(selected, queue: [selected, next]);
    await player.pausePlayback();
    expect(await player.toggleRecommendationDislike(selected), true);
    expect(player.currentSong?.id, next.id);
    expect(player.queue, [next]);
    expect(player.audioPlayer.playing, isFalse);

    expect(await player.toggleRecommendationDislike(selected), false);
    await player.playSong(selected, queue: [prior, selected]);
    await player.pausePlayback();
    player.setAutoPlayMix(true);
    expect(await player.toggleRecommendationDislike(selected), true);
    expect(player.currentSong, isNull);
    expect(player.currentIndex, -1);
    expect(player.queue, [prior]);
    expect(player.audioPlayer.playing, isFalse);
    expect(player.loopMode, LoopModeOption.one);
    expect(player.autoPlayMix, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('last_played_song_v1'), isNull);
  });

  test('Exhausted dislike invalidates a pending autoplay response', () async {
    final player = PlayerManager();
    final store = DislikedTracks.instance;
    final oldAuto = player.autoPlayMix;
    final local = offlineFixtures[1];
    final seed = Song.fromJson({
      ...local.toJson(), 'id': 'yt_Abcd1234EFg', 'downloadVideoId': '',
      'youtubeVideoId': 'Abcd1234EFg', 'artist': 'YouTube Music',
      'audioUrl': 'https://music.youtube.com/watch?v=Abcd1234EFg',
    });
    final entered = Completer<void>();
    final response = Completer<List<YouTubeVideoItem>>();
    player.autoPlayMixLoaderForTesting = (_) {
      if (!entered.isCompleted) entered.complete();
      return response.future;
    };
    addTearDown(() async {
      if (!response.isCompleted) response.complete([]);
      player.autoPlayMixLoaderForTesting = null;
      if (store.hides(seed)) await player.toggleRecommendationDislike(seed);
      await player.stopPlayback();
      player.setAutoPlayMix(oldAuto);
    });
    player.setAutoPlayMix(false);
    if (store.hides(seed)) await player.toggleRecommendationDislike(seed);
    await player.playSong(seed);
    player.setAutoPlayMix(true);
    await entered.future.timeout(const Duration(seconds: 5));

    expect(await player.toggleRecommendationDislike(seed)
        .timeout(const Duration(seconds: 2)), true);
    expect(player.currentSong, isNull);
    expect(player.queue, isEmpty);
    expect(player.autoPlayMix, isTrue);
    expect(player.audioPlayer.playing, isFalse);
    response.complete(const [
      YouTubeVideoItem(videoId: 'zyxwvutsrqp', title: 'Late suggestion',
        channelTitle: 'Artist - Topic', thumbnailUrl: '', album: 'Album'),
    ]);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(player.queue, isEmpty);
    expect(player.currentSong, isNull);
  });

  testWidgets('Long press and three-dot menus share explicit queue dislike',
      (tester) async {
    final player = PlayerManager();
    final store = DislikedTracks.instance;
    final oldAuto = player.autoPlayMix;
    final current = offlineFixtures[0];
    final target = offlineFixtures[1];
    await tester.runAsync(() async {
      await player.stopPlayback();
      player.setAutoPlayMix(false);
      if (store.hides(target)) await player.toggleRecommendationDislike(target);
      await player.playSong(current, queue: [current, target]);
      await player.pausePlayback();
    });
    try {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
        child: SongTile(song: target, playerManager: player),
      ))));
      for (final longPress in [true, false]) {
        if (longPress) {
          await tester.longPress(find.text(target.title));
        } else {
          await tester.tap(find.byTooltip('More options for ${target.title}'));
        }
        await tester.pumpAndSettle();
        final dislike = find.text('Don’t recommend this song');
        final menu = find.byType(ListView);
        await tester.scrollUntilVisible(dislike, 120,
          scrollable: find.descendant(of: menu, matching: find.byType(Scrollable)));
        await tester.ensureVisible(dislike);
        await tester.pumpAndSettle();
        // Dislike persists through the real asynchronous preference writer.
        // Tap the actual menu row in the real zone and wait for the playback
        // listener, not just for the menu-closing animation to finish.
        await tester.runAsync(() async {
          final evicted = Completer<void>();
          void changed() {
            if (store.hides(target) &&
                !player.queue.any((song) => song.id == target.id) &&
                !evicted.isCompleted) {
              evicted.complete();
            }
          }
          player.addListener(changed);
          try {
            await tester.tap(dislike);
            changed();
            await evicted.future.timeout(const Duration(seconds: 5));
          } finally {
            player.removeListener(changed);
          }
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(player.queue, [current]);
        expect(player.currentSong?.id, current.id);
        expect(player.audioPlayer.playing, isFalse);
        expect(store.hides(target), isTrue);
        await tester.runAsync(() async {
          expect(await player.toggleRecommendationDislike(target), false);
          player.addToQueue(target);
        });
        ScaffoldMessenger.of(tester.element(find.byType(SongTile))).clearSnackBars();
        await tester.pumpAndSettle();
      }
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        if (store.hides(target)) await player.toggleRecommendationDislike(target);
        await player.stopPlayback();
        player.setAutoPlayMix(oldAuto);
      });
    }
  });

  test('Speed rejection rolls back, Data saver remains on for the next track', () async {
    final player = PlayerManager();
    await player.playSong(resumedSong, queue: const [resumedSong, queuedSong]);
    if (!player.dataSaverMode) await player.toggleDataSaverMode();
    final savedQuality = AudioSources.instance.streamQuality;
    expect(await player.upgradeCurrent(resumedSong), QualityUpgradeResult.unavailable);
    expect(player.audioPlayer.playing, isTrue);
    expect(AudioSources.instance.streamQuality, savedQuality);
    await player.playNext();
    expect(player.dataSaverMode, isTrue);
    expect(player.lossless.active, isFalse);
    expect(player.lossless.reason, isNull);
    final before = player.playbackSpeed;
    rejectSpeed = true;
    try {
      await player.setPlaybackSpeed(1.5);
      expect(player.playbackSpeed, before);
      expect(player.settingsError, contains('speed'));
    } finally {
      rejectSpeed = false;
      await player.toggleDataSaverMode();
      await player.stopPlayback();
    }
  });

  previewChecks();

  testWidgets('Recents remove the exact disliked recording and restore on undo',
      (tester) async {
    final player = PlayerManager();
    final store = DislikedTracks.instance;
    const online = Song(
      id: 'yt_ReCent00001', title: 'Recent exact recording',
      artist: 'Recents artist', album: '', imageUrl: '',
      audioUrl: 'https://music.youtube.com/watch?v=ReCent00001',
      youtubeVideoId: 'ReCent00001', duration: Duration(minutes: 3),
    );
    final alias = Song.fromJson({
      ...online.toJson(), 'id': 'recents-download-alias',
      'title': 'Recent offline alias', 'youtubeVideoId': '',
      'downloadVideoId': 'ReCent00001', 'audioUrl': '/fixture-recent.mp3',
    });
    // Same display title and artist, but a different provider recording ID.
    final other = Song.fromJson({
      ...online.toJson(), 'id': 'yt_ReCent00002',
      'youtubeVideoId': 'ReCent00002',
      'audioUrl': 'https://music.youtube.com/watch?v=ReCent00002',
    });
    await tester.runAsync(() async {
      await player.stopPlayback();
      await store.ready;
      if (store.hides(online)) await store.toggle(online);
      for (final track in [other, alias, online]) {
        player.recordYouTubePlay(track);
        player.recordSearchPlay(track);
      }
    });
    final history = player.history.map((s) => s.id).toList();
    final searchHistory = player.recentSearchPlays.map((s) => s.id).toList();

    void expectVisible() {
      expect(find.text(online.title), findsNWidgets(2));
      expect(find.text(alias.title), findsOneWidget);
    }

    Future<void> hide() async {
      // Toggle the preference directly with an empty active queue. Only the
      // dislike notifier will fire; no playback/queue refresh can mask a bug.
      expect(await tester.runAsync(() => store.toggle(online)), isTrue);
      await tester.pump();
      expect(find.text(online.title), findsOneWidget);
      expect(find.text(alias.title), findsNothing);
      expect(player.history.map((s) => s.id).toList(), history);
      expect(player.recentSearchPlays.map((s) => s.id).toList(), searchHistory);
    }

    Future<void> undo() async {
      expect(await tester.runAsync(() => store.toggle(alias)), isFalse);
      await tester.pump();
      expectVisible();
    }

    try {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(
        body: SingleChildScrollView(child: MusicShelves(
          tracks: [], showFeatured: false, showRecents: true,
        )),
      )));
      await tester.pump();
      expectVisible();
      await hide();
      await undo();

      // Idle Search displays recent plays, but an actual manual query still
      // uses the independent catalog results rather than the recents projection.
      await tester.pumpWidget(const MaterialApp(home: YouTubeScreen()));
      await tester.pump();
      expect(find.byTooltip('YouTube Music playlist settings'), findsNothing);
      expect(find.byIcon(Icons.settings_outlined), findsNothing);
      expect(find.byTooltip('Expand search'), findsOneWidget);
      expect(find.text('PLAYED FROM SEARCH'), findsOneWidget);
      expectVisible();
      await hide();
      await undo();
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        if (store.hides(online)) await store.toggle(online);
      });
    }
  });
  group('Background media handoff (mocked Android channel)', () {
    const first = Song(id: 'fixture-first', title: 'Fixture first',
        artist: 'Synthetic', album: '', imageUrl: '',
        audioUrl: 'https://example.test/first.mp3',
        duration: Duration(seconds: 12));
    const second = Song(id: 'fixture-next', title: 'Fixture next',
        artist: 'Synthetic', album: '', imageUrl: '',
        youtubeVideoId: 'fixture-not-a-video-id',
        audioUrl: 'https://music.youtube.com/watch?v=fixture-not-a-video-id',
        duration: Duration(seconds: 12));
    const items = [first, second];

    Future<void> withFixture(
        Future<void> Function(PlayerManager, SoulStreamMediaHandler) action) async {
      await http.runWithClient(() async {
        final oldQuality = AudioSources.instance.streamQuality;
        await AudioSources.instance.setQuality(AudioQuality.high, forDownloads: false);
        final player = PlayerManager.testing(_BackgroundFixtureCatalog());
        final handler = SoulStreamMediaHandler(player);
        try {
          // Let initial preference/checkpoint reads finish before selecting.
          await Future<void>.delayed(const Duration(milliseconds: 100));
          player.setAutoPlayMix(false);
          await player.playSong(first, queue: items, queueTitle: 'Fixture queue');
          await _waitForBridge(() => player.audioPlayer.playing, 'first track playing');
          await action(player, handler);
        } finally {
          failJustAudioLoad = false;
          await handler.stop();
          // _stopPlayback schedules output reconciliation on the engine; let
          // it complete before disposing this short-lived test-only manager.
          await player.syncPlaybackEngine();
          await handler.detachPlayer();
          player.dispose();
          await AudioSources.instance.setQuality(oldQuality, forDownloads: false);
        }
      }, () => MockClient((_) async => http.Response('', 404)));
    }

    test('completion with next song holds media playing across outgoing pause and failed load, then retries same item', () async {
      await withFixture((player, handler) async {
        final states = <PlaybackState>[];
        final subscription = handler.playbackState.listen(states.add);
        final held = Completer<void>();
        final entered = Completer<void>();
        heldAudioLoad = held;
        enteredAudioLoad = entered;
        failJustAudioLoad = true;
        try {
          final before = mediaLoads;
          completeNativeTrack();
          await entered.future.timeout(const Duration(seconds: 6));
          expect(player.currentSong, second);
          expect(player.audioPlayer.playing, isFalse);
          expect(handler.playbackState.value.playing, isTrue);
          expect(handler.playbackState.value.processingState,
              AudioProcessingState.buffering);
          expect(handler.playbackState.value.controls, contains(MediaControl.pause));
          expect(handler.playbackState.value.updatePosition, Duration.zero);
          // First native open fails. The retry must still represent intent
          // to play, not a notification-clearing idle/paused state.
          held.complete();
          await _waitForBridge(() => player.isWaitingToRetry, 'retry was scheduled');
          failJustAudioLoad = false;
          expect(handler.playbackState.value.playing, isTrue);
          expect(handler.playbackState.value.processingState,
              AudioProcessingState.buffering);
          expect(player.playbackError, isNull);
          await _waitForBridge(() => player.audioPlayer.playing &&
              !player.isWaitingToRetry && !player.isLoadingTrack, 'retry played next track');
          expect(mediaLoads, before + 2);
          expect(lastLoadPosition, Duration.zero);
          expect(player.queue, items);
          expect(player.currentIndex, 1);
          expect(player.queueTitle, 'Fixture queue');
          expect(states, isNotEmpty);
          expect(states.every((s) => s.playing &&
              s.processingState != AudioProcessingState.idle), isTrue,
              reason: 'Android must not demote the media session during handoff');
          await handler.pause();
          expect(handler.playbackState.value.playing, isFalse);
          expect(player.audioPlayer.playing, isFalse);
        } finally {
          if (!held.isCompleted) held.complete();
          await subscription.cancel();
        }
      });
    });

    test('notification Pause cancels queued retry and Play resumes same selection; Stop ends session', () async {
      await withFixture((player, handler) async {
        failJustAudioLoad = true;
        completeNativeTrack();
        await _waitForBridge(() => player.isWaitingToRetry, 'next track pending retry');
        final attempts = mediaLoads;
        await handler.pause();
        failJustAudioLoad = false;
        expect(player.isWaitingToRetry, isFalse);
        expect(handler.playbackState.value.playing, isFalse);
        await Future<void>.delayed(const Duration(milliseconds: 2200));
        expect(mediaLoads, attempts);
        expect(player.currentSong, second);
        await handler.play();
        await _waitForBridge(() => player.audioPlayer.playing, 'explicit Play resumed selection');
        expect(player.queue, items);
        expect(player.currentIndex, 1);
        await handler.stop();
        expect(handler.playbackState.value.playing, isFalse);
        expect(handler.playbackState.value.processingState, AudioProcessingState.idle);
        expect(handler.mediaItem.value, isNull);
      });
    });

    test('call suspends retry and manual Pause during the call prevents auto-resume', () async {
      await withFixture((player, handler) async {
        failJustAudioLoad = true;
        completeNativeTrack();
        await _waitForBridge(() => player.isWaitingToRetry, 'queue next retry');
        final attempts = mediaLoads;
        expect(callModeEvents, isNotNull);
        callModeEvents!.success(true);
        await _waitForBridge(() => !player.isWaitingToRetry &&
            !handler.playbackState.value.playing, 'call suspended retry');
        failJustAudioLoad = false;
        await Future<void>.delayed(const Duration(milliseconds: 2200));
        expect(mediaLoads, attempts);
        // Ending the interruption alone may resume. A deliberate user pause
        // while interrupted must instead leave the selected next track paused.
        await handler.pause();
        callModeEvents!.success(false);
        await Future<void>.delayed(const Duration(milliseconds: 2200));
        expect(mediaLoads, attempts);
        expect(player.currentSong, second);
        expect(handler.playbackState.value.playing, isFalse);
      });
    });

    test('Stop during a retry cancels the timer and clears the notification', () async {
      await withFixture((player, handler) async {
        failJustAudioLoad = true;
        completeNativeTrack();
        await _waitForBridge(() => player.isWaitingToRetry, 'retry pending');
        final attempts = mediaLoads;
        await handler.stop();
        failJustAudioLoad = false;
        await Future<void>.delayed(const Duration(milliseconds: 2200));
        expect(mediaLoads, attempts);
        expect(player.currentSong, isNull);
        expect(handler.mediaItem.value, isNull);
        expect(handler.playbackState.value.processingState, AudioProcessingState.idle);
      });
    });

    test('pending selected occurrence is saved before slow source open; cold restore is paused', () async {
      await withFixture((player, handler) async {
        await YouTubeMusicAuth().signOut();
        final repeated = Song.fromJson(second.toJson());
        final pendingQueue = [first, second, repeated];
        final prefs = await SharedPreferences.getInstance();
        Map checkpoint() => jsonDecode(prefs.getString('last_played_song_v1')!) as Map;
        expect(checkpoint()['song']['id'], first.id);
        final hold = Completer<void>();
        final entered = Completer<void>();
        heldAudioLoad = hold;
        enteredAudioLoad = entered;
        final opening = player.playSong(repeated,
            queue: pendingQueue, queueTitle: 'Pending selection');
        try {
          await entered.future.timeout(const Duration(seconds: 6));
          expect(player.isLoadingTrack, isTrue);
          // The native source has not opened. A process kill at this point
          // must already have a durable selected track rather than the old
          // outgoing song or its position.
          final saved = checkpoint();
          expect(saved['song']['id'], second.id);
          expect(saved['currentIndex'], 2);
          expect(saved['position'], 0);
          expect(saved['queueTitle'], 'Pending selection');
          expect((saved['queue'] as List).map((s) => s['id']),
              [first.id, second.id, repeated.id]);
          // Invalidate the in-flight mock source to simulate process exit
          // without permitting its stale completion to replace the selection.
          final stopping = player.stopPlayback(keepSelection: true);
          hold.complete();
          await stopping.timeout(const Duration(seconds: 6));
          await opening.timeout(const Duration(seconds: 6));
        } finally {
          if (!hold.isCompleted) hold.complete();
        }

        final nativeLoadsBeforeRestore = mediaLoads;
        final cold = PlayerManager.testing(_BackgroundFixtureCatalog());
        try {
          await _waitForBridge(() => cold.currentSong?.id == second.id,
              'restore latest pending selection while signed out');
          expect(cold.queueTitle, 'Pending selection');
          expect(cold.currentIndex, 2);
          expect(cold.queue.map((s) => s.id), [first.id, second.id, repeated.id]);
          expect(cold.positionListenable.value, Duration.zero);
          expect(cold.isLoadingTrack, isFalse);
          expect(cold.isPlaying, isFalse);
          expect(cold.mediaPlaybackRequested, isFalse);
          expect(mediaLoads, nativeLoadsBeforeRestore,
              reason: 'cold restore never opens or autoplays an audio source');
          // Explicit Play still opens the selected occurrence, not the first
          // duplicate in the restored queue.
          await cold.togglePlayPause();
          await _waitForBridge(() => cold.audioPlayer.playing, 'explicit resume');
          expect(cold.currentIndex, 2);
          expect(lastLoadPosition, Duration.zero);
        } finally {
          await cold.stopPlayback();
          await cold.syncPlaybackEngine();
          cold.dispose();
        }
      });
    });

    test('a superseded slow native open cannot overwrite the latest selection checkpoint', () async {
      await withFixture((player, handler) async {
        const newest = Song(id: 'fixture-latest', title: 'Last explicit choice',
            artist: 'Synthetic', album: '', imageUrl: '',
            audioUrl: 'https://example.test/latest.mp3',
            duration: Duration(seconds: 12));
        final prefs = await SharedPreferences.getInstance();
        Map checkpoint() => jsonDecode(prefs.getString('last_played_song_v1')!) as Map;
        final hold = Completer<void>();
        final entered = Completer<void>();
        heldAudioLoad = hold;
        enteredAudioLoad = entered;
        final superseded = player.playSong(second, queue: items, queueTitle: 'First intent');
        try {
          await entered.future.timeout(const Duration(seconds: 6));
          expect(checkpoint()['song']['id'], second.id);
          final latest = player.playSong(newest, queue: const [newest, first],
              queueTitle: 'Latest intent');
          // Check the newer durable intent before the previous load completes.
          await _waitForBridge(() => checkpoint()['song']['id'] == newest.id,
              'new selection persisted while old native source was held');
          expect(checkpoint()['queueTitle'], 'Latest intent');
          expect(checkpoint()['currentIndex'], 0);
          hold.complete();
          await Future.wait([superseded, latest]).timeout(const Duration(seconds: 8));
          await _waitForBridge(() => player.audioPlayer.playing, 'latest choice plays');
          expect(player.currentSong, newest);
          expect(player.queue, [newest, first]);
          expect(checkpoint()['song']['id'], newest.id);
          expect(checkpoint()['queueTitle'], 'Latest intent');
        } finally {
          if (!hold.isCompleted) hold.complete();
        }
      });
    });

    test('three automatic retries only, then idle intent and actionable error without queue loss', () async {
      await withFixture((player, handler) async {
        failJustAudioLoad = true;
        final before = mediaLoads;
        completeNativeTrack();
        await _waitForBridge(() => player.isWaitingToRetry, 'first retry');
        final deadline = DateTime.now().add(const Duration(seconds: 25));
        while (player.playbackError == null && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(player.playbackError, isNotNull);
        expect(mediaLoads, before + 4); // initial attempt + 2s/4s/8s
        expect(player.isWaitingToRetry, isFalse);
        expect(player.mediaPlaybackRequested, isFalse);
        expect(handler.playbackState.value.playing, isFalse);
        expect(player.queue, items);
        expect(player.currentIndex, 1);
      });
    }, timeout: const Timeout(Duration(seconds: 40)));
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
