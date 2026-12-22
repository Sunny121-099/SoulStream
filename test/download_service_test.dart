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
    final bytes = [82, 73, 70, 70, 0, 0, 0, 0, 87, 65, 86, 69];

    await http.runWithClient(() async {
      final downloads = DownloadService();
      expect(
          downloads.canDownload(
              track('youtube', 'https://music.youtube.com/watch?v=test')),
          isFalse);
      expect(await downloads.downloadSong(errorPage), isFalse);
      expect(await downloads.downloadSong(sample), isTrue);
      final savedPath = downloads.resolveLocalPath(sample)!;
      expect(savedPath, endsWith('.wav'));
      expect(await File(savedPath).readAsBytes(), bytes);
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
      duration: Duration(seconds: 120),
      youtubeVideoId: '12345678901',
    );
    final validAudio = [0x66, 0x4c, 0x61, 0x43, 0, 0, 0, 0];
    final requests = <String>[];
    await http.runWithClient(() async {
      final downloads = DownloadService();
      expect(await downloads.downloadMusicTrack(song), isTrue);
      final saved =
          downloads.downloads.singleWhere((item) => item.id == song.id);
      expect(saved.sourceName, 'TIDAL');
      expect(saved.title, song.title);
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
            {"id":"qobuz:1","title":"Matched Song","artist":"Matched Artist","duration":120},
            {"id":"tidal:2","title":"Matched Song","artist":"Matched Artist","duration":120}
          ]}''', 200);
                case '/stream/qobuz:1':
                  return http.Response(
                      '{"url":"https://media.example/invalid.flac","codec":"flac"}',
                      200);
                case '/stream/tidal:2':
                  return http.Response(
                      '{"url":"https://media.example/valid.flac","codec":"flac"}',
                      200);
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
}
