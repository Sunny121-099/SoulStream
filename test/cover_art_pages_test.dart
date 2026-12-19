import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/screens/catalog_screen.dart';
import 'package:soulstream/screens/explore_playlists_screen.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/widgets/page_cover_art.dart';

void main() {
  final prefs = AppPreferences.instance;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await prefs.init();
  });

  testWidgets('Album artwork reaches both page edges only when enabled', (tester) async {
    const album = CatalogEntry(kind: CatalogKind.album, name: 'Album fixture');
    await tester.pumpWidget(const MaterialApp(home: CatalogScreen(
      entry: album, initialPage: (entry: album, tracks: <Song>[], albums: <CatalogEntry>[]),
    )));
    await tester.pump();
    expect(find.byType(PageCoverArt), findsNothing);
    expect(tester.getSize(find.byType(CatalogArtwork)).width, 168);
    await prefs.setFullScreenPageArtwork(true);
    await tester.pump();
    final cover = find.byType(PageCoverArt);
    expect(cover, findsOneWidget);
    expect(tester.getTopLeft(cover).dx, 0);
    expect(tester.getSize(cover).width, tester.getSize(find.byType(Scaffold)).width);
    expect(find.text('Album fixture'), findsOneWidget);
  });

  testWidgets('Artist artwork is unaffected by album and playlist setting', (tester) async {
    const artist = CatalogEntry(kind: CatalogKind.artist, name: 'Artist fixture');
    await prefs.setFullScreenPageArtwork(true);
    await tester.pumpWidget(const MaterialApp(home: CatalogScreen(
      entry: artist, initialPage: (entry: artist, tracks: <Song>[], albums: <CatalogEntry>[]),
    )));
    await tester.pump();
    expect(find.byType(PageCoverArt), findsNothing);
    expect(tester.getSize(find.byType(CatalogArtwork)).width, 168);
  });

  testWidgets('Catalog playlist retains track rows when header switches on', (tester) async {
    await tester.pumpWidget(MaterialApp(home: PlaylistTracksScreen(
      catalog: YouTubeApiService(),
      playlist: const (id: 'test', title: 'Playlist fixture', subtitle: '', artwork: ''),
      initialTracks: const YouTubeSearchResult(items: [
        YouTubeVideoItem(
          videoId: 'coverfixture', title: 'Track fixture', channelTitle: 'Artist',
          thumbnailUrl: 'not-a-network-image',
        ),
      ]),
    )));
    await tester.pump();
    expect(find.byType(PageCoverArt), findsNothing);
    expect(find.text('Track fixture'), findsOneWidget);
    await prefs.setFullScreenPageArtwork(true);
    await tester.pump();
    final cover = find.byType(PageCoverArt);
    expect(tester.getTopLeft(cover).dx, 0);
    expect(tester.getSize(cover).width, tester.getSize(find.byType(Scaffold)).width);
    expect(find.text('Track fixture'), findsOneWidget);
  });
}
