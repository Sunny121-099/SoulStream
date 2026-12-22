import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/download_service.dart';
import 'package:soulstream/services/audio_sources.dart';
import 'fixtures/download_audio_fixture.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/services/player_manager.dart';
import 'package:soulstream/widgets/song_tile.dart';

const song = Song(id: 'menu-fixture', title: 'Menu fixture', artist: 'Artist',
    album: 'Album', imageUrl: '', audioUrl: 'https://example.com/test.wav',
    duration: Duration(seconds: 30));

Widget homeWithDock({required VoidCallback onRemove, required VoidCallback onDock}) =>
    MaterialApp(home: Scaffold(body: Stack(children: [
      Navigator(onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (context) =>
        Scaffold(body: Center(child: TextButton(
          onPressed: () => SongTile.showMenu(context, song: song,
              playerManager: PlayerManager(), onRemove: onRemove),
          child: const Text('Home three dots'),
        ))))),
      Positioned(bottom: 0, left: 0, right: 0, height: 140,
        child: Material(color: Colors.blueGrey,
          child: InkWell(onTap: onDock, child: const Text('Mini player and dock')))),
    ])));

void main() {
  testWidgets('Root song menu scrolls above the Home mini-player and dock', (tester) async {
    SharedPreferences.setMockInitialValues({});
    // Both services are awaited by direct transfers. Initialize both in
    // the real async zone before PlayerManager first builds in fakeAsync;
    // their singleton initialization futures must not outlive that test zone.
    await tester.runAsync(() async {
      await DownloadService().ready.timeout(const Duration(seconds: 5));
      await AudioSources.instance.ready.timeout(const Duration(seconds: 5));
    });
    await tester.binding.setSurfaceSize(const Size(360, 520));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var removed = 0;
    var dock = 0;
    await tester.pumpWidget(homeWithDock(onRemove: () => removed++, onDock: () => dock++));
    await tester.tap(find.text('Home three dots'));
    await tester.pumpAndSettle();
    final list = find.byType(ListView);
    await tester.scrollUntilVisible(find.text('Remove from Playlist'), 180,
        scrollable: find.descendant(of: list, matching: find.byType(Scrollable)));
    expect(find.text('Don’t recommend this song'), findsOneWidget);
    await tester.tap(find.text('Remove from Playlist'));
    await tester.pumpAndSettle();
    expect(removed, 1);
    expect(dock, 0);
    expect(find.text('Home three dots'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Open menu displays live real percentage and saved completion', (tester) async {
    // This test exercises the download menu, not the separately tested
    // optional offline-lyrics provider. Disable that provider in this
    // fixture so background work cannot outlive the widget test.
    SharedPreferences.setMockInitialValues({
      'lyrics_sources_enabled_v1': <String>[],
    });
    late DownloadService downloads;
    late StreamController<List<int>> stream;
    late Directory dir;
    late Future<bool> transfer;
    final audio = fixtureWav();
    await tester.runAsync(() async {
      // Every future used by the transfer and its handoff is created in
      // the real async zone. Do not await a fakeAsync-zone future here.
      await LyricsSourcesConfig.instance.init().timeout(const Duration(seconds: 5));
      downloads = DownloadService();
      stream = StreamController<List<int>>();
      final half = Completer<void>();
      dir = await Directory.systemTemp.createTemp('song-menu-download')
          .timeout(const Duration(seconds: 5));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.soulstream.app/local_audio'),
        (call) async => call.method == 'getDownloadsDir' ? dir.path : null,
      );
      await downloads.ready.timeout(const Duration(seconds: 5));
      await AudioSources.instance.ready.timeout(const Duration(seconds: 5));
      await AudioSources.instance.setQuality(AudioQuality.high, forDownloads: true)
          .timeout(const Duration(seconds: 5));
      void changed() {
        if (downloads.progress(song) == .5 && !half.isCompleted) half.complete();
      }
      downloads.addListener(changed);
      transfer = http.runWithClient(() => downloads.downloadSong(song), () =>
        MockClient.streaming((request, body) async {
          if (request.url == Uri.parse(song.audioUrl)) {
            return http.StreamedResponse(stream.stream, 200,
              contentLength: audio.length, headers: {'content-type': 'audio/wav'});
          }
          // Never reuse the single-subscription audio stream for metadata,
          // covers, lyrics or unrelated requests. No live network.
          return http.StreamedResponse(const Stream<List<int>>.empty(), 404,
            contentLength: 0);
        }));
      stream.add(audio.sublist(0, audio.length ~/ 2));
      try {
        await half.future.timeout(const Duration(seconds: 5));
      } finally {
        downloads.removeListener(changed);
      }
    });
    await tester.pumpWidget(homeWithDock(onRemove: () {}, onDock: () {}));
    await tester.tap(find.text('Home three dots'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Downloading 50%'), findsOneWidget);
    await tester.runAsync(() async {
      stream.add(audio.sublist(audio.length ~/ 2));
      await stream.close().timeout(const Duration(seconds: 5));
      expect(await transfer.timeout(const Duration(seconds: 5)), isTrue);
    });
    await tester.pump();
    expect(find.text('Remove Offline Download · 100%'), findsOneWidget);
    await tester.runAsync(() async {
      await downloads.removeDownload(song).timeout(const Duration(seconds: 5));
      await dir.delete(recursive: true).timeout(const Duration(seconds: 5));
      await LyricsSourcesConfig.instance.resetToDefault().timeout(const Duration(seconds: 5));
    });
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}
