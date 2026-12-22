import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/download_lyrics_store.dart';
import 'package:soulstream/services/download_service.dart';
import 'fixtures/download_audio_fixture.dart';
import 'package:soulstream/services/lyrics_service.dart';

const song = Song(id: 'one', title: 'Track A', artist: 'Artist',
    album: 'Album', imageUrl: '', audioUrl: '/download/song.mp3',
    duration: Duration(seconds: 30));
const other = Song(id: 'two', title: 'Track A', artist: 'Artist',
    album: 'Album', imageUrl: '', audioUrl: '/download/other.mp3',
    duration: Duration(seconds: 30));
const lyrics = LyricsResult(
  provider: LyricsProvider.lrclib,
  match: LyricsMatch.metadata,
  plainLyrics: 'Example test text',
  credit: 'Fixture',
  isSynced: true,
  syncedLines: [
    LyricLine(timestamp: Duration(seconds: 1), text: 'Example test',
        words: [
          LyricWord(timestamp: Duration(seconds: 1), text: 'Example '),
          LyricWord(timestamp: Duration(milliseconds: 1500), text: 'test'),
        ]),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LyricsSourcesConfig.instance.resetToDefault();
  });

  test('saved lyrics survive store recreation with exact timing and source',
      () async {
    await DownloadLyricsStore().save(song, lyrics, stillDownloaded: () => true);
    final reloaded = await DownloadLyricsStore().read(song);
    expect(reloaded?.plainLyrics, lyrics.plainLyrics);
    expect(reloaded?.provider, LyricsProvider.lrclib);
    expect(reloaded?.credit, 'Fixture');
    expect(reloaded?.isSynced, true);
    expect(reloaded?.syncedLines.first.timestamp, const Duration(seconds: 1));
    expect(reloaded?.syncedLines.first.words.last.timestamp,
        const Duration(milliseconds: 1500));
    expect(await DownloadLyricsStore().read(other), isNull);
  });

  test('background save is deduplicated and late completion cannot resurrect a removed track',
      () async {
    final reply = Completer<LyricsResult>();
    final entered = Completer<void>();
    var called = 0;
    var exists = true;
    final store = DownloadLyricsStore(lookup: (_) {
      called++;
      entered.complete();
      return reply.future;
    });
    final task = store.prefetch(song, stillDownloaded: () => exists);
    await entered.future;
    await store.prefetch(song, stillDownloaded: () => exists);
    expect(called, 1);
    exists = false;
    await store.remove(song);
    reply.complete(lyrics);
    await task;
    expect(await store.read(song), isNull);
  });

  test('removing one download preserves a different track lyrics', () async {
    final store = DownloadLyricsStore();
    await store.save(song, lyrics, stillDownloaded: () => true);
    await store.save(other, lyrics, stillDownloaded: () => true);
    await store.remove(song);
    expect(await store.read(song), isNull);
    expect(await store.read(other), isNotNull);
  });

  test('source restrictions, unmatched data and disabled provider respected',
      () async {
    final store = DownloadLyricsStore();
    const unmatched = LyricsResult(
      provider: LyricsProvider.lrclib, plainLyrics: 'unmatched',
    );
    const otherSource = LyricsResult(provider: LyricsProvider.youtubeMusic,
      match: LyricsMatch.recording, plainLyrics: 'other');
    await store.save(song, unmatched, stillDownloaded: () => true);
    await store.save(song, otherSource, stillDownloaded: () => true);
    expect(await store.read(song), isNull);
    await store.save(song, lyrics, stillDownloaded: () => true);
    await LyricsSourcesConfig.instance.toggle(LyricsProvider.lrclib);
    expect(await store.read(song), isNull);
  });

  test('successful audio download queues lyrics without waiting for them',
      () async {
    final directory = await Directory.systemTemp.createTemp('offline-lyrics-download-');
    addTearDown(() => directory.delete(recursive: true));
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.soulstream.app/local_audio'),
          (call) async => call.method == 'getDownloadsDir' ? directory.path : null,
        );
    const original = Song(id: 'audio-lyrics-fixture', title: 'Fixture Tune',
        artist: 'Fixture Artist', album: 'Fixture Album',
        audioUrl: 'https://example.test/tune.wav', imageUrl: '',
        duration: Duration(seconds: 30));
    final lookup = Completer<http.Response>();
    final requested = Completer<void>();
    await http.runWithClient(() async {
      final downloads = DownloadService();
      expect(await downloads.downloadSong(original), isTrue);
      final saved = downloads.downloadedSongForLyrics(original)!;
      expect(await File(saved.audioUrl).exists(), true);
      await requested.future.timeout(const Duration(seconds: 3));
      expect(await DownloadLyricsStore.instance.read(saved), isNull);
      lookup.complete(http.Response(
          '{"trackName":"Fixture Tune","artistName":"Fixture Artist",'
          '"albumName":"Fixture Album","duration":30,'
          '"syncedLyrics":"[00:01.00]Fixture line"}', 200));
      LyricsResult? cached;
      for (var i = 0; i < 100 && cached == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        cached = await DownloadLyricsStore.instance.read(saved);
      }
      expect(cached?.syncedLines.single.text, 'Fixture line');
      await downloads.removeDownload(original);
    }, () => MockClient((request) async {
      if (request.url.host == 'lrclib.net') {
        if (!requested.isCompleted) requested.complete();
        return lookup.future;
      }
      return http.Response.bytes(
        fixtureWav(),
        200,
        headers: {'content-type': 'audio/wav', 'content-length': '${fixtureWav().length}'},
      );
    }));
  });

  test('no result is not fabricated or permanently cached', () async {
    var called = 0;
    final store = DownloadLyricsStore(lookup: (_) async {
      called++;
      return called == 1 ? const LyricsResult() : lyrics;
    });
    await store.prefetch(song, stillDownloaded: () => true);
    expect(await store.read(song), isNull);
    await store.prefetch(song, stillDownloaded: () => true);
    expect(await store.read(song), isNotNull);
    expect(called, 2);
  });
}
