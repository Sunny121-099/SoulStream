import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/download_lyrics_store.dart';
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
