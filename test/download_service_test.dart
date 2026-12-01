import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/download_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
}
