import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/ai_catalog_policy.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/widgets/player_title.dart';

void main() {
  Map<String, Object> run(String name, String id) => {
    'text':name, 'navigationEndpoint':{'browseEndpoint':{'browseId':id}},
  };

  test('Artist and album results use the correct browse IDs', () {
    final items = [
      for (final r in [run('Artist A','UC123'),run('Clouds','MPRE123'),run('Playlist','VL123')])
        {'musicTwoRowItemRenderer':{
          'title':{'runs':[r]}, 'navigationEndpoint':r['navigationEndpoint'],
        }},
    ];
    expect(YouTubeApiService.parseEntries(items,CatalogKind.artist).single.name,'Artist A');
    expect(YouTubeApiService.parseEntries(items,CatalogKind.album).single.id,'MPRE123');
  });

  test('Track credits survive an offline queue round trip', () {
    final rows = {'musicResponsiveListItemRenderer':{
      'playlistItemData':{'videoId':'01234567890'},
      'flexColumns':[
        for (final r in [run('Song',''),run('Artist A','UC123'),run('Clouds','MPRE123')])
          {'musicResponsiveListItemFlexColumnRenderer':{'text':{'runs':[r]}}},
      ],
    }};
    final item = YouTubeApiService.parseCatalogTracks(rows,fromPlaylist:true).single;
    final saved = Song.fromJson(item.toSong().toJson());
    expect(saved.artistId,'UC123');
    expect(saved.albumId,'MPRE123');
    expect(Song.fromJson({}).artistId,isEmpty);
  });

  test('AI catalog policy covers results, suggestions and playlist rows', () {
    const blocked = YouTubeVideoItem(videoId: 'PkMkRsfTH2k',
        title: 'Valhalla Calling', channelTitle: 'Ragal Ironbull', thumbnailUrl: '');
    const original = YouTubeVideoItem(videoId: 'valid_song1',
        title: 'Valhalla Calling', channelTitle: 'Miracle of Sound', thumbnailUrl: '');
    expect(const YouTubeSearchResult(items: [blocked, original]).items, [original]);
    expect(const YouTubeSuggestionsResult(tracks: [blocked, original]).tracks,
        [original]);
    Map<String, Object> row(YouTubeVideoItem item, {String? badge}) => {
      'musicResponsiveListItemRenderer': {
        'playlistItemData': {'videoId': item.videoId},
        if (badge != null) 'badges': [{'label': badge}],
        'flexColumns': [
          for (final name in [item.title, item.channelTitle])
            {'musicResponsiveListItemFlexColumnRenderer':
                {'text': {'runs': [{'text': name}]}}},
        ],
      },
    };
    const disclosed = YouTubeVideoItem(videoId: 'flagged0001',
        title: 'Other song', channelTitle: 'Artist', thumbnailUrl: '');
    final playlist = YouTubeApiService.parseCatalogTracks(
      [row(blocked), row(disclosed, badge: 'AI-generated content'), row(original)],
      fromPlaylist: true,
    );
    expect(playlist.map((item) => item.videoId), [original.videoId]);
    expect(const YouTubeSearchResult(items: [disclosed]).items, isEmpty);
    expect(AiCatalogPolicy.allowsSong(blocked.toSong()), isFalse);
    expect(AiCatalogPolicy.allowsSong(original.toSong()), isTrue);
    expect(AiCatalogPolicy.allowsSong(const Song(
      id: 'personal', title: 'AI-generated demo', artist: 'Local artist',
      album: '', imageUrl: '', audioUrl: 'content://media/external/audio/1',
      duration: Duration.zero,
    )), isTrue);
  });

  testWidgets('Only long titles move and reduced motion is respected', (tester) async {
    const title = 'Longer title for the now playing screen';
    Future<void> show(String name, {bool reduced = false}) async {
      await tester.pumpWidget(MaterialApp(home: MediaQuery(
        data: MediaQueryData(disableAnimations:reduced),
        child: Scaffold(body: SizedBox(width:130,
          child: PlayerTitle(name, style: const TextStyle(fontSize:20)))),
      )));
    }
    await show(title);
    final start = tester.getTopLeft(find.text(title));
    await tester.pump();
    await tester.pump(const Duration(seconds:6));
    expect(tester.getTopLeft(find.text(title)).dx, lessThan(start.dx));
    await show(title, reduced:true);
    expect(find.descendant(of:find.byType(PlayerTitle), matching:find.byType(OverflowBox)), findsNothing);
    await show('OK');
    expect(find.descendant(of:find.byType(PlayerTitle), matching:find.byType(OverflowBox)), findsNothing);
    expect(tester.takeException(),isNull);
  });
}
