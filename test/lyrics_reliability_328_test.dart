import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/services/lyrics_meaning.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(LyricsService.clearCache);
  const song = LyricsResult(isSynced: true,
      syncedLines: [LyricLine(timestamp: Duration(seconds: 2), text: 'Hello')],
      provider: LyricsProvider.youtubeCaptions);
  test('one bounded retry after transient lyrics failure', () async {
    var count = 0;
    final service = LyricsService(client: MockClient((_) async => http.Response('', 404)),
      captions: (_) async {
        if (++count == 1) throw TimeoutException('network');
        return song;
      });
    final result = await service.fetchLyrics(title:'Hello', artist:'Test',
      videoId:'abcdefghijk', only:LyricsProvider.youtubeCaptions, retryTransient:true);
    expect(count,2);
    expect(result.isEmpty,isFalse);
  });
  test('bounded retry exhaustion allows a later manual refresh', () async {
    var count = 0;
    final service = LyricsService(client: MockClient((_) async => http.Response('',404)),
      captions: (_) async {
        if (++count <= 2) throw TimeoutException('network');
        return song;
      });
    final exhausted = await service.fetchLyrics(title:'Hello',artist:'Test',
      videoId:'abcdefghijk',only:LyricsProvider.youtubeCaptions,retryTransient:true);
    expect(count,2);
    expect(exhausted.isEmpty,isTrue);
    final manual = await service.fetchLyrics(title:'Hello',artist:'Test',
      videoId:'abcdefghijk',only:LyricsProvider.youtubeCaptions,refresh:true);
    expect(count,3);
    expect(manual.isEmpty,isFalse);
  });
  test('no retry on a normal unavailable result', () async {
    var count = 0;
    final service = LyricsService(client: MockClient((_) async => http.Response('',404)),
      captions: (_) async { count++; return const LyricsResult(); });
    await service.fetchLyrics(title:'Hello',artist:'Test',videoId:'abcdefghijk',
      only:LyricsProvider.youtubeCaptions,retryTransient:true);
    expect(count,1);
  });
  test('cancelled track cannot retry', () async {
    var count = 0;
    final service = LyricsService(client: MockClient((_) async => http.Response('',404)),
      captions: (_) async { count++; throw TimeoutException('network'); });
    final pending = service.fetchLyrics(title:'Hello',artist:'Test',videoId:'abcdefghijk',
      only:LyricsProvider.youtubeCaptions,retryTransient:true);
    await Future<void>.delayed(const Duration(milliseconds:100));
    service.cancel();
    await pending;
    expect(count,1);
  });
  test('true local translation remains tied to the original source and cancels stale results', () async {
    final first = Completer<Map<Object?, Object?>>();
    final second = Completer<Map<Object?, Object?>>();
    int calls = 0;
    int cancelled = 0;
    final service = LyricsMeaningService(supported:true,
      cancel: () => cancelled++, translate: (_) => (++calls == 1 ? first : second).future);
    const hindi = LyricsResult(isSynced:true,
      syncedLines:[LyricLine(timestamp:Duration(seconds:1),text:'नमस्ते')]);
    const russian = LyricsResult(isSynced:true,
      syncedLines:[LyricLine(timestamp:Duration(seconds:4),text:'Привет')]);
    service.use(hindi,true);
    service.use(russian,true);
    first.complete({'status':'ok','lines':['Hello']});
    second.complete({'status':'ok','lines':['Greetings']});
    await Future<void>.delayed(Duration.zero);
    expect(cancelled,1);
    expect(service.meaningFor(hindi,'नमस्ते'),isNull);
    expect(service.meaningFor(russian,'Привет'),'Greetings');
    expect(russian.syncedLines.single.timestamp,const Duration(seconds:4));
    service.use(russian,false);
    expect(service.meaningFor(russian,'Привет'),isNull);
    service.dispose();
  });
}
