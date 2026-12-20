import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/playback_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Reloads cached HLS without the network and honors the saved limit',
      () async {
    SharedPreferences.setMockInitialValues({});
    final directory = await Directory.systemTemp.createTemp('soulstream-cache-');
    const channel = MethodChannel('com.soulstream.app/local_audio');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => directory.path);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await directory.delete(recursive: true);
    });
    final cache = PlaybackCache();
    expect(cache.limitMb, 512);
    await cache.setLimitMb(256);
    const song = Song(
      id: 'yt:abcdefghijk',
      title: 'Cached playlist',
      artist: 'SoulStream',
      album: '',
      imageUrl: '',
      audioUrl: 'https://music.youtube.com/watch?v=abcdefghijk',
      duration: Duration(seconds: 8),
      youtubeVideoId: 'abcdefghijk',
    );
    final manifest = Uri.https('manifest.googlevideo.com', '/track.m3u8');
    final requests = <Uri>[];
    await http.runWithClient(
      () => cache.remember(song, 'high', (
        uri: manifest,
        source: 'YouTube Music',
        codec: 'AAC',
        bitrate: 128000,
        bitDepth: null,
        sampleRate: null,
      )),
      () => MockClient((request) async {
        requests.add(request.url);
        if (request.url == manifest) {
          return http.Response(
            '#EXTM3U\n#EXT-X-TARGETDURATION:4\n'
            '#EXTINF:4.0,\nhttps://manifest.googlevideo.com/a.aac\n'
            '#EXTINF:4.0,\nb.aac\n#EXT-X-ENDLIST\n',
            200,
          );
        }
        return http.Response.bytes([0xff, 0xf1, 0x50, 0x80, 0x00, 0x00, 0x00], 200);
      }),
    );
    expect(requests.length, 3);

    final reopened = PlaybackCache();
    await reopened.ready;
    expect(reopened.limitMb, 256);
    final audio = await reopened.find(song, 'high');
    expect(audio?.uri.scheme, 'file');
    expect(audio?.bitrate, 128000);
    expect(await reopened.hasCompleteVideo(song.youtubeVideoId, 'high'), isTrue);
    expect(await reopened.hasCompleteVideo(song.youtubeVideoId, 'low'), isFalse);
    expect(await reopened.hasCompleteVideo('other-video', 'high'), isFalse);
    expect(await reopened.find(song, 'low'), isNull);
    final localPlaylist = await File.fromUri(audio!.uri).readAsString();
    expect(localPlaylist, contains('#EXTINF:4.0,\nsegment-0.aac'));
    expect(localPlaylist, contains('segment-1.aac'));
    expect(localPlaylist, isNot(contains('googlevideo.com')));
    expect(await File.fromUri(audio.uri.resolve('segment-1.aac')).exists(), isTrue);

    await File.fromUri(audio.uri.resolve('segment-1.aac')).delete();
    expect(await reopened.hasCompleteVideo(song.youtubeVideoId, 'high'), isFalse);
    expect(await reopened.find(song, 'high'), isNull);

    await reopened.setLimitMb(0);
    expect(await reopened.find(song, 'high'), isNull);
    expect(await directory.list().isEmpty, isTrue);
  });
}
