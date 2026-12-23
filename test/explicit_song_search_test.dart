import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/explicit_song_search.dart';
import 'package:soulstream/services/youtube_api_service.dart';

const original = YouTubeVideoItem(
  videoId: 'GJvGf_ifiKw', title: 'Last Christmas', channelTitle: 'Wham!',
  thumbnailUrl: '', album: 'Last Christmas', artistId: 'UC_wham_fixture',
  albumId: 'MPRE_fixture_original',
);
const aiCover = YouTubeVideoItem(
  videoId: 'AIcover0001', title: 'Last Christmas (AI cover)',
  channelTitle: 'Synthetic versions', thumbnailUrl: '',
);
const humanCover = YouTubeVideoItem(
  videoId: 'cover000001', title: 'Last Christmas', channelTitle: 'Cover artist',
  thumbnailUrl: '', album: 'Acoustic Cover',
);
const unclear = YouTubeVideoItem(
  videoId: 'unclear0001', title: 'Last Christmas',
  channelTitle: 'New artist', thumbnailUrl: '',
);

Map<String, Object?> _card(String id, String type,
    {bool grey = false}) => {
  'musicCardShelfRenderer': {
    if (grey) 'musicItemRendererDisplayPolicy':
        'MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT',
    'title': {'runs': [
      {'text': 'Last Christmas'},
    ]},
    'subtitle': {'runs': [
      {'text': 'Song'}, {'text': ' • '},
      {'text': 'Wham!', 'navigationEndpoint': {'browseEndpoint': {
        'browseId': 'UC_wham_fixture',
      }}},
      {'text': ' • '},
      {'text': 'Last Christmas', 'navigationEndpoint': {'browseEndpoint': {
        'browseId': 'MPRE_fixture_original',
      }}},
      {'text': ' • '}, {'text': '4:27'},
    ]},
    'buttons': [
      {'buttonRenderer': {'command': {'watchEndpoint': {
        'videoId': id,
        'watchEndpointMusicSupportedConfigs': {'watchEndpointMusicConfig': {
          'musicVideoType': type,
        }},
      }}}},
    ],
  },
};

void main() {
  test('exact official track ranks ahead of synthetic and cover variants', () {
    for (final prefer in [false, true]) {
      final ranked = rankExplicitSongSearch('Last Christmas',
          [aiCover, humanCover, unclear, original, original],
          preferOriginalRecordings: prefer);
      expect(ranked.first.videoId, original.videoId);
      expect(ranked.last.videoId, aiCover.videoId);
      expect(ranked.length, 4);
      expect(ranked.map((x) => x.videoId), contains(aiCover.videoId));
    }
    expect(rankExplicitSongSearch('WHAM! Last Christmas', [humanCover, original],
        preferOriginalRecordings: false).first.videoId, original.videoId);
  });

  test('intentional AI query remains available; ambiguous titles are not blocked', () {
    expect(rankExplicitSongSearch('Last Christmas AI cover', [original, aiCover],
        preferOriginalRecordings: true).first.videoId, aiCover.videoId);
    const title = YouTubeVideoItem(videoId: 'coverme0001', title: 'Cover Me',
        channelTitle: 'Artist', thumbnailUrl: '');
    expect(rankExplicitSongSearch('Cover Me', [title],
        preferOriginalRecordings: true), [title]);
    expect(aiCover.toSong(explicitSearchSelection: true).explicitSearchSelection,
        isTrue);
  });

  test('weak exact reply may retry; repeated provider reply cannot erase original', () {
    expect(hasCredibleExactSongMatch('Last Christmas', [aiCover]), isFalse);
    expect(hasCredibleExactSongMatch('Last Christmas', [original]), isTrue);
    expect(exactSongQueryKey(' Last   CHRISTMAS '), 'last christmas');
    for (final fresh in [<YouTubeVideoItem>[], [aiCover], [original, aiCover]]) {
      final merged = mergeExactSongSearch('last christmas', [original], fresh,
          preferOriginalRecordings: false);
      expect(merged.first.videoId, original.videoId);
      expect(merged.where((x) => x.videoId == original.videoId).length, 1);
    }
  });

  test('explicit song top card retains real ATV identity without widening video policy', () {
    final data = {'contents': [
      _card(original.videoId, 'MUSIC_VIDEO_TYPE_ATV'),
      _card(original.videoId, 'MUSIC_VIDEO_TYPE_ATV'),
      _card('E8gmARGvPlI', 'MUSIC_VIDEO_TYPE_OMV'),
      _card('greycard001', 'MUSIC_VIDEO_TYPE_ATV', grey: true),
      _card('not-real-id', 'MUSIC_VIDEO_TYPE_UGC'),
    ]};
    // The automatic parser does not receive top cards.
    expect(YouTubeApiService.parseCatalogTracks(data), isEmpty);
    final explicit = YouTubeApiService.parseExplicitTopSongCards(data);
    expect(explicit.single.videoId, original.videoId);
    expect(explicit.single.channelTitle, 'Wham!');
    expect(explicit.single.albumId, 'MPRE_fixture_original');
    expect(explicit.single.duration, const Duration(minutes: 4, seconds: 27));
    final result = YouTubeSearchResult(items: const [aiCover],
        explicitSearchItems: [...explicit, aiCover]);
    expect(result.items, isEmpty);
    expect(result.explicitItems.map((x) => x.videoId),
        [original.videoId, aiCover.videoId]);
  });
}
