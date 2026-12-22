import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/music_request_order.dart';

void main() {
  test('Exact search reuses pending and fresh positive results, not stale rows', () async {
    var now = DateTime(2026);
    final reuse = ExactSearchReuse<String>(now: () => now);
    final pending = Completer<String>();
    var calls = 0;
    Future<String> fetch() {
      calls++;
      return pending.future;
    }
    final typed = reuse.load('song name', fetch, reusable: (r) => r.isNotEmpty);
    final submitted = reuse.load('song name', fetch, reusable: (r) => r.isNotEmpty);
    expect(calls, 1);
    pending.complete('matching track');
    expect(await typed, 'matching track');
    expect(await submitted, 'matching track');
    expect(await reuse.load('song name', fetch, reusable: (r) => r.isNotEmpty),
        'matching track');
    expect(calls, 1);
    now = now.add(const Duration(seconds: 11));
    await reuse.load('song name', fetch, reusable: (r) => r.isNotEmpty);
    expect(calls, 2);
  });

  test('Empty result retries and changing query rejects stale completions', () async {
    final reuse = ExactSearchReuse<String>();
    final first = Completer<String>();
    final old = reuse.load('old', () => first.future, reusable: (r) => r.isNotEmpty);
    expect(await reuse.load('new', () async => '', reusable: (r) => r.isNotEmpty), '');
    expect(await reuse.load('new', () async => 'new track',
        reusable: (r) => r.isNotEmpty), 'new track');
    first.complete('old track');
    await old;
    expect(await reuse.load('new', () async => fail('new cache lost'),
        reusable: (r) => r.isNotEmpty), 'new track');
  });

  test('song results publish even while suggestions are pending', () async {
    final suggestions = Completer<String>();
    final received = <String>[];
    publishSongSearch(
      searchSongs: () async => 'song',
      searchSuggestions: () => suggestions.future,
      isCurrent: () => true,
      onSongs: received.add,
      onSuggestions: received.add,
    );
    await Future<void>.delayed(Duration.zero);
    expect(received, ['song']);
    suggestions.complete('suggestion');
    await Future<void>.delayed(Duration.zero);
    expect(received, ['song', 'suggestion']);
  });

  test('results from an old query are ignored', () async {
    final songs = Completer<String>();
    final suggestions = Completer<String>();
    var current = true;
    publishSongSearch(
      searchSongs: () => songs.future,
      searchSuggestions: () => suggestions.future,
      isCurrent: () => current,
      onSongs: (_) => fail('stale songs'),
      onSuggestions: (_) => fail('stale suggestions'),
    );
    current = false;
    songs.complete('song');
    suggestions.complete('suggestion');
    await Future<void>.delayed(Duration.zero);
  });

  test('YouTube wins even with a lossless fallback configured', () async {
    final result = await loadPreferredAudio<String>(
      youtube: () async => 'YouTube',
      fallback: () async => fail('fallback must not run'),
      isCurrent: () => true,
    );
    expect(result, 'YouTube');
  });

  test('fallback starts only after YouTube cannot load', () async {
    final primary = Completer<String?>();
    var fallbackCalls = 0;
    final result = loadPreferredAudio<String>(
      youtube: () => primary.future,
      fallback: () async {
        fallbackCalls++;
        return 'Lossless';
      },
      isCurrent: () => true,
    );
    expect(fallbackCalls, 0);
    primary.complete(null);
    expect(await result, 'Lossless');
    expect(fallbackCalls, 1);
  });

  test('a skipped track does not start a fallback', () async {
    final primary = Completer<String?>();
    var current = true;
    final result = loadPreferredAudio<String>(
      youtube: () => primary.future,
      fallback: () async => fail('fallback started for a skipped track'),
      isCurrent: () => current,
    );
    current = false;
    primary.complete(null);
    expect(await result, isNull);
  });
}
