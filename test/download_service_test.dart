import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/audio_sources.dart';
import 'package:soulstream/services/catalog_audio_download.dart';
import 'package:soulstream/services/download_service.dart';
import 'fixtures/download_audio_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Packed AAC strips ID3 timestamps and rejects invalid payloads', () {
    const frame = [0xff, 0xf1, 0x50, 0x80, 0x00, 0x3f, 0xfc];
    final segment = Uint8List.fromList([
      0x49,
      0x44,
      0x33,
      3,
      0,
      0,
      0,
      0,
      0,
      2,
      0x50,
      0x52,
      ...frame,
    ]);
    expect(stripPackedAacMetadata(segment), frame);
    expect(() => stripPackedAacMetadata(Uint8List.fromList([0, 1, 2])),
        throwsFormatException);
  });

  test('Saves a permitted audio file and rejects YouTube or non-audio',
      () async {
    final dir =
        await Directory.systemTemp.createTemp('soulstream-download-test');
    addTearDown(() => dir.delete(recursive: true));
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.soulstream.app/local_audio'),
      (_) async => dir.path,
    );

    Song track(String id, String url) => Song(
          id: id,
          title: id,
          artist: '',
          album: '',
          imageUrl: '',
          audioUrl: url,
          duration: Duration.zero,
        );

    final sample = track('sample', 'https://example.com/sample.wav');
    final errorPage = track('error', 'https://example.com/error.mp3');
    final bytes = fixtureWav();

    await http.runWithClient(() async {
      final downloads = DownloadService();
      expect(
          downloads.canDownload(
              track('youtube', 'https://music.youtube.com/watch?v=test')),
          isFalse);
      expect(await downloads.downloadSong(errorPage), isFalse);
      final statuses = <String>[];
      void listener() {
        if (downloads.isDownloading(sample)) {
          statuses.add(downloads.downloadStatus(sample));
        }
      }
      downloads.addListener(listener);
      final saving = downloads.downloadSong(sample);
      expect(downloads.isDownloading(sample), isTrue);
      expect(downloads.downloadStatus(sample), 'Preparing…');
      expect(await downloads.downloadSong(sample), isFalse);
      expect(await saving, isTrue);
      downloads.removeListener(listener);
      expect(statuses, containsAllInOrder([
        'Preparing…', 'Downloading 0%', 'Downloading 99%', 'Saving…'
      ]));
      expect(statuses, isNot(contains('Downloading 100%')));
      expect(downloads.progress(sample), isNull);
      expect(downloads.downloadStatus(sample), 'Downloaded · 100%');
      final savedPath = downloads.resolveLocalPath(sample)!;
      expect(savedPath, endsWith('.wav'));
      expect(await File(savedPath).readAsBytes(), bytes);
      final saved = downloads.downloadedSongFor(sample)!;
      expect(saved.localAudioBitDepth, 16);
      expect(saved.localAudioSampleRate, 48000);
      expect(saved.localAudioQualityLabel, contains('Master unverified'));
      expect(await downloads.downloadSong(sample), isFalse);
      expect(downloads.active, isEmpty);
      await downloads.removeDownload(sample);
      expect(await File(savedPath).exists(), isFalse);
    },
        () => MockClient((request) async {
              if (request.url == Uri.parse(sample.audioUrl)) {
                return http.Response.bytes(bytes, 200, headers: {
                  'content-type': 'audio/wav',
                  'content-length': '${bytes.length}',
                });
              }
              return http.Response('<html></html>', 200,
                  headers: {'content-type': 'text/html'});
            }));
  });

  test('Saves provider audio under the YouTube Music song identity', () async {
    final dir =
        await Directory.systemTemp.createTemp('soulstream-provider-test');
    addTearDown(() => dir.delete(recursive: true));
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.soulstream.app/local_audio'),
      (_) async => dir.path,
    );
    final sources = AudioSources.instance;
    await sources.setEndpoint(
        AudioEndpoint.spotiflac, Uri.https('addon.example'));
    const song = Song(
      id: 'yt_download',
      title: 'Matched Song',
      artist: 'Matched Artist',
      album: '',
      imageUrl: '',
      audioUrl: 'https://music.youtube.com/watch?v=12345678901',
      duration: Duration(seconds: 2),
      youtubeVideoId: '12345678901',
    );
    final validAudio = fixtureFlac;
    final requests = <String>[];
    await http.runWithClient(() async {
      final downloads = DownloadService();
      expect(await downloads.downloadMusicTrack(song), isTrue);
      final saved =
          downloads.downloads.singleWhere((item) => item.id == song.id);
      expect(saved.sourceName, 'TIDAL');
      expect(saved.title, song.title);
      expect(saved.localAudioFormat, 'FLAC');
      expect(saved.localAudioBitDepth, 24);
      expect(saved.localAudioSampleRate, 48000);
      expect(Song.fromJson(saved.toJson()).localAudioQualityLabel, contains('24-bit'));
      expect(downloads.resolveLocalPath(song), saved.audioUrl);
      // Original video identity, not app-specific row ID or fuzzy metadata.
      final alias = Song.fromJson({
        ...song.toJson(), 'id': 'another-home-row',
      });
      expect(downloads.resolveLocalPath(alias), saved.audioUrl);
      expect(downloads.isDownloaded(alias), isTrue);
      expect(saved.isYouTube, isFalse);
      expect(saved.downloadVideoId, song.youtubeVideoId);
      final differentRecording = Song.fromJson({
        ...alias.toJson(),
        'youtubeVideoId': '12345678902',
        'audioUrl': 'https://music.youtube.com/watch?v=12345678902',
      });
      expect(downloads.resolveLocalPath(differentRecording), isNull);
      expect(await File(saved.audioUrl).readAsBytes(), validAudio);
      expect(dir.listSync().length, 1);
      expect(downloads.active, isEmpty);
      await downloads.removeDownload(song);
    },
        () => MockClient((request) async {
              final path = request.url.path;
              requests.add(path);
              switch (path) {
                case '/search':
                  return http.Response('''{"tracks":[
            {"id":"qobuz:1","title":"Matched Song","artist":"Matched Artist","duration":2},
            {"id":"tidal:2","title":"Matched Song","artist":"Matched Artist","duration":2}
          ]}''', 200);
                case '/stream/qobuz:1':
                  return http.Response(
                      '{"url":"https://media.example/invalid.flac","codec":"flac"}',
                      200);
                case '/stream/tidal:2':
                  return http.Response(
                      '{"url":"https://media.example/valid.flac","codec":"flac"}',
                      200);
                case '/invalid.flac':
                  return http.Response.bytes([0x66, 0x4c, 0x61, 0x43, 0, 0, 0, 0],
                      200, headers: {'content-type': 'audio/flac'});
                case '/valid.flac':
                  return http.Response.bytes(validAudio, 200,
                      headers: {'content-type': 'audio/flac'});
                default:
                  return http.Response('Not a FLAC file', 200,
                      headers: {'content-type': 'application/octet-stream'});
              }
            }));
    expect(requests, containsAllInOrder(['/invalid.flac', '/valid.flac']));
  });
  test('Lossless preference never silently saves lower quality, consent is one-time', () async {
    final directory = await Directory.systemTemp.createTemp('lossless-confirm');
    addTearDown(() => directory.delete(recursive: true));
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('com.soulstream.app/local_audio'),
        (call) async => call.method == 'getDownloadsDir' ? directory.path : null,
      );
    final downloads = DownloadService();
    final sources = AudioSources.instance;
    final previous = sources.downloadQuality;
    final streamPrevious = sources.streamQuality;
    await sources.setQuality(AudioQuality.lossless, forDownloads: true);
    addTearDown(() => sources.setQuality(previous, forDownloads: true));
    const direct = Song(id: 'lossless-confirm-fixture', title: 'Fixture',
        artist: 'Artist', album: 'Album', imageUrl: '',
        audioUrl: 'https://files.example/fixture.mp3', duration: Duration.zero);
    const audio = [0xff, 0xfb, 0x90, 0x64];
    var read = 0;
    Stream<List<int>> media() async* {
      read++;
      yield audio;
    }
    var offered = 0;
    await http.runWithClient(() async {
      expect(await downloads.downloadSong(direct), isFalse);
      expect(read, 0);
      expect(await downloads.downloadSong(direct, confirmLowerQuality: (offer) async {
        offered++;
        expect(offer.codec, 'MP3');
        expect(offer.reportedBitrate, isNull);
        expect(downloads.downloadStatus(direct), 'Choose audio quality…');
        return false;
      }), isFalse);
      expect(read, 0);
      expect(downloads.isDownloaded(direct), isFalse);
      expect(directory.listSync(), isEmpty);

      expect(await downloads.downloadSong(direct, confirmLowerQuality: (offer) async {
        offered++;
        return true;
      }), isTrue);
      expect(offered, 2);
      expect(read, 1);
      expect(downloads.isDownloaded(direct), isTrue);
      expect(downloads.downloadStatus(direct), 'Downloaded · 100%');
      expect(sources.downloadQuality, AudioQuality.lossless);
      expect(sources.streamQuality, streamPrevious);
      expect((await SharedPreferences.getInstance()).getString('soulstream_download_quality'), 'lossless');
      await downloads.removeDownload(direct);
    }, () => MockClient.streaming((request, body) async {
      if (request.url == Uri.parse(direct.audioUrl)) {
        return http.StreamedResponse(media(), 200, contentLength: audio.length,
            headers: {'content-type': 'audio/mpeg'});
      }
      return http.StreamedResponse(const Stream<List<int>>.empty(), 404);
    }));
  });

  test('Automatic music download with Lossless and no source does not request lossy audio', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final directory = await Directory.systemTemp.createTemp('strict-no-fallback');
    addTearDown(() => directory.delete(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.soulstream.app/local_audio'),
      (call) async => call.method == 'getDownloadsDir' ? directory.path : null,
    );
    final sources = AudioSources.instance;
    final oldAddon = sources.endpoint(AudioEndpoint.spotiflac);
    final oldTidal = sources.endpoint(AudioEndpoint.tidal);
    final oldQuality = sources.downloadQuality;
    await sources.setEndpoint(AudioEndpoint.spotiflac, null);
    await sources.setEndpoint(AudioEndpoint.tidal, null);
    await sources.setQuality(AudioQuality.lossless, forDownloads: true);
    addTearDown(() async {
      await sources.setEndpoint(AudioEndpoint.spotiflac, oldAddon);
      await sources.setEndpoint(AudioEndpoint.tidal, oldTidal);
      await sources.setQuality(oldQuality, forDownloads: true);
    });
    const song = Song(id: 'strict-lossless-fixture', title: 'Fixture',
        artist: 'Artist', album: 'Album', imageUrl: '',
        audioUrl: 'https://music.youtube.com/watch?v=12345678900',
        youtubeVideoId: '12345678900', duration: Duration(seconds: 3));
    var requests = 0;
    await http.runWithClient(() async {
      expect(await DownloadService().downloadMusicTrack(song), isFalse);
      expect(requests, 0);
      expect(directory.listSync(), isEmpty);
    }, () => MockClient((request) async {
      requests++;
      return http.Response('', 404);
    }));
  });

  test('Unknown transfer size never claims a percentage until save succeeds', () async {
    final directory = await Directory.systemTemp.createTemp('unknown-size');
    addTearDown(() => directory.delete(recursive: true));
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('com.soulstream.app/local_audio'),
        (call) async => call.method == 'getDownloadsDir' ? directory.path : null,
      );
    final sources = AudioSources.instance;
    await sources.setQuality(AudioQuality.high, forDownloads: true);
    final downloads = DownloadService();
    const track = Song(id: 'unknown-size-fixture', title: 'Fixture',
      artist: 'Artist', album: 'Album', imageUrl: '',
      audioUrl: 'https://files.example/unknown.wav', duration: Duration.zero);
    final statuses = <String>[];
    void listener() {
      if (downloads.isDownloading(track)) statuses.add(downloads.downloadStatus(track));
    }
    downloads.addListener(listener);
    addTearDown(() => downloads.removeListener(listener));
    await http.runWithClient(() async {
      expect(await downloads.downloadSong(track), isTrue);
      expect(statuses, contains('Downloading ${fixtureWav().length} B'));
      expect(statuses.where((s) => s.contains('%') && s != 'Downloaded · 100%'), isEmpty);
      expect(downloads.downloadStatus(track), 'Downloaded · 100%');
      await downloads.removeDownload(track);
    }, () => MockClient.streaming((request, body) async => http.StreamedResponse(
      Stream<List<int>>.value(fixtureWav()), 200, headers: {'content-type': 'audio/wav'})));
  });

}
