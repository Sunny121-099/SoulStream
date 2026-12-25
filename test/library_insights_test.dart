import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/liked_song_identity.dart';
import 'package:soulstream/services/listening_insights.dart';
import 'package:soulstream/services/youtube_api_service.dart';

Song track(String id, String title, {String artist = 'Artist', String album = 'Album',
    String video = '', String downloadVideo = ''}) => Song(
  id: id, title: title, artist: artist, album: album, imageUrl: '', audioUrl: '/',
  duration: const Duration(minutes: 3), youtubeVideoId: video, downloadVideoId: downloadVideo,
);

Map<String, Object> songRow(int i) => {
  'musicResponsiveListItemRenderer': {
    'playlistItemData': {'videoId': i.toString().padLeft(11, 'x')},
    'flexColumns': [
      {'musicResponsiveListItemFlexColumnRenderer': {'text': {'runs': [{'text': 'Song $i'}]}}},
      {'musicResponsiveListItemFlexColumnRenderer': {'text': {'runs': [{'text': 'An artist'}]}}},
    ],
  },
};
Map<String, Object> page(int start, int end, String? next, {bool initial = false}) => {
  initial ? 'musicPlaylistShelfRenderer' : 'musicPlaylistShelfContinuation': {
    'contents': [for (var i = start; i < end; i++) songRow(i)],
    if (next != null) 'continuations': [{'nextContinuationData': {'continuation': next}}],
  },
};

void main() {
  test('reads all 246 account likes through provider continuation boundaries', () async {
    final visited = <String>[];
    final result = await YouTubeApiService.collectLikedSongsPages(page(0, 32, 'p2', initial: true), (token) async {
      visited.add(token);
      switch (token) {
        case 'p2': return page(32, 128, 'p3');
        case 'p3': return page(127, 246, null);
        default: throw StateError('unexpected continuation');
      }
    });
    expect(result.length, 246);
    expect(result.last.title, 'Song 245');
    expect(visited, ['p2', 'p3']);
  });

  test('142 ordinary rows plus 104 explicitly liked UGC/video rows stay in the account list only', () async {
    Map<String, Object> videoRow(int i) {
      final wrapper = songRow(i);
      final row = wrapper['musicResponsiveListItemRenderer'] as Map;
      row.remove('playlistItemData');
      row['navigationEndpoint'] = {
        'watchEndpoint': {
          'videoId': i.toString().padLeft(11, 'x'),
          'watchEndpointMusicSupportedConfigs': {
            'watchEndpointMusicConfig': {'musicVideoType': 'MUSIC_VIDEO_TYPE_UGC'},
          },
        },
      };
      return wrapper;
    }
    final rows = [for (var i = 0; i < 142; i++) songRow(i),
      for (var i = 142; i < 246; i++) videoRow(i)];
    expect(YouTubeApiService.parseCatalogTracks(rows, fromPlaylist: true).length, 142);
    final automatic = await YouTubeApiService.collectLikedSongsPages({
      'musicPlaylistShelfRenderer': {'contents': rows},
    }, (_) async => null, accountView: false);
    expect(automatic.length, 142);
    final unavailable = songRow(246);
    (unavailable['musicResponsiveListItemRenderer'] as Map)['musicItemRendererDisplayPolicy'] =
        'MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT';
    final invalid = songRow(247);
    (invalid['musicResponsiveListItemRenderer'] as Map).remove('playlistItemData');
    final stats = LikedSongsImportStats();
    final result = await YouTubeApiService.collectLikedSongsPages({
      'musicPlaylistShelfRenderer': {
        'contents': [...rows.take(142), {
          'continuationItemRenderer': {'button': {'buttonRenderer': {
            'command': {'continuationCommand': {'token': 'next'}},
          }}}
        }],
      },
    }, (token) async {
      expect(token, 'next');
      return {'onResponseReceivedCommands': [{
        'reloadContinuationItemsCommand': {
          'continuationItems': [...rows.skip(142), rows.first, unavailable, invalid],
        },
      }]};
    }, stats: stats);
    expect(result.length, 246);
    expect(stats.pages, 2);
    expect(stats.fetchedRows, 249);
    expect(stats.parsedRows, 247);
    expect(stats.duplicates, 1);
    expect(stats.unavailable, 1);
    expect(stats.excluded, 1);
    expect(stats.uniqueTracks, 246);
    expect(stats.stopReason, 'end of playlist');
    expect(stats.summary, isNot(contains('Song 142')));
    expect(stats.summary, isNot(contains('xxxxxxxx142')));
  });

  test('unrecognized cursor is not silently treated as end of playlist', () async {
    final stats = LikedSongsImportStats();
    await expectLater(YouTubeApiService.collectLikedSongsPages({
      'musicPlaylistShelfRenderer': {'contents': [
        songRow(1), {'continuationItemRenderer': {'unrecognized': true}},
      ]},
    }, (_) async => null, stats: stats), throwsFormatException);
    expect(stats.stopReason, 'invalid or repeated continuation');
  });

  test('append continuation shape works; failed, repeated or revoked page never returns a partial complete result', () async {
    final first = {
      'musicPlaylistShelfRenderer': {'contents': [
        songRow(1),
        {'continuationItemRenderer': {'continuationEndpoint': {'continuationCommand': {'token': 'after'}}}},
      ]},
    };
    final tracks = await YouTubeApiService.collectLikedSongsPages(first, (_) async => {
      'onResponseReceivedActions': [
        {'appendContinuationItemsAction': {'continuationItems': [songRow(1), songRow(2)]}}
      ],
    });
    expect(tracks.length, 2);
    await expectLater(YouTubeApiService.collectLikedSongsPages(first,
      (_) async => page(1, 3, 'after')), throwsFormatException);
    await expectLater(YouTubeApiService.collectLikedSongsPages(first,
      (_) async => throw StateError('offline')), throwsStateError);
    var allowed = true;
    await expectLater(YouTubeApiService.collectLikedSongsPages(first, (_) async {
      allowed = false;
      return page(1, 3, null);
    }, isCurrent: () => allowed), throwsStateError);
    final empty = await YouTubeApiService.collectLikedSongsPages(page(0, 0, null, initial: true),
        (_) async => throw StateError('no token'));
    expect(empty, isEmpty);
    await expectLater(YouTubeApiService.collectLikedSongsPages({'error': 'denied'},
        (_) async => null), throwsFormatException);
  });

  test('merged likes keep device ownership and exact identity; same title different recording survives', () {
    final device = track('offline', 'Title', downloadVideo: 'abcdefghijk');
    final remote = track('yt_abcdefghijk', 'Title', video: 'abcdefghijk');
    final other = track('yt_12345678901', 'Title', video: '12345678901');
    final local = [device];
    final merged = mergeLikedSongs(local, [remote, other, remote]);
    expect(merged, [device, other]);
    expect(local, [device]);
    expect(matchesLikedSong(device, remote), isTrue);
    expect(matchesLikedSong(device, other), isFalse);
  });

  test('detailed metrics distinguish local dates, genuine elapsed seconds, plays and deduplicated old counts', () {
    final a = track('a', 'First');
    final b = track('b', 'Second', artist: 'Another', album: '');
    final ledger = ListeningLedger();
    ledger.add(a, DateTime(2026, 12, 22, 23, 59), plays: 2, seconds: 40);
    ledger.add(a, DateTime(2026, 12, 23, 0, 0), seconds: 5);
    ledger.add(b, DateTime(2026, 12, 23, 7, 0), plays: 1, seconds: 20);
    ledger.add(a, DateTime(2026, 10, 1), plays: 1, seconds: 60);
    final restored = ListeningLedger()..load(ledger.encode());
    final now = DateTime(2026, 12, 23, 12);
    final today = ListeningSnapshot.build(restored.entries, ListeningRange.today, now);
    expect(today.seconds, 25);
    expect(today.plays, 1);
    expect(today.byHour[0], 5);
    expect(today.byHour[7], 20);
    expect(today.albums.single.name, 'Album');
    expect(today.albums.single.plays, 0, reason: 'Time during a continuation is not a new play');
    final week = ListeningSnapshot.build(restored.entries, ListeningRange.week, now);
    expect(week.byDay.length, 7);
    expect(week.plays, 3);
    expect(week.seconds, 65);
    final all = ListeningSnapshot.build(restored.entries, ListeningRange.allTime, now,
        knownAllTimePlayCounts: {a: 12, b: 4});
    expect(all.songs.first.name, 'First');
    expect(all.songs.first.plays, 12, reason: 'Old counts already include new plays');
    expect(all.songs.first.seconds, 105);
    expect(all.albums.single.name, 'Album');
    expect(all.albums.single.plays, 12);
    expect(all.seconds, 125);
  });

  test('play that starts before preferences load does not overwrite old hour details', () {
    final a = track('a', 'First');
    final old = ListeningLedger()..add(a, DateTime(2026, 12, 23, 10), plays: 2, seconds: 30);
    final pending = ListeningLedger()..add(a, DateTime(2026, 12, 23, 10), plays: 1);
    pending.load(old.encode());
    expect(pending.entries.single.plays, 3);
    expect(pending.entries.single.seconds, 30);
  });

  test('bounded detail retention and malformed disk data remain honest and safe', () {
    final a = track('a', 'First');
    final ledger = ListeningLedger(maxEntries: 2);
    ledger.add(a, DateTime(2026, 12, 21), plays: 1);
    ledger.add(a, DateTime(2026, 12, 22), plays: 1);
    ledger.add(a, DateTime(2026, 12, 23), plays: 1);
    expect(ledger.entries.length, 2);
    expect(ledger.entries.first.hour.day, 22);
    ledger.load('broken json');
    expect(ledger.entries.length, 2);
    ledger.clear();
    expect(ledger.entries, isEmpty);
  });
}
