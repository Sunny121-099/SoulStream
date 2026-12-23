import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/playback_artwork.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/widgets/player_cover.dart';

class _TestCover extends ImageProvider<_TestCover> {
  final result = Completer<ImageInfo>();

  @override
  Future<_TestCover> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_TestCover key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(result.future);

  void loaded({int width = 3, int height = 3}) {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
    final picture = recorder.endRecording();
    result.complete(ImageInfo(image: picture.toImageSync(width, height)));
    picture.dispose();
  }
}

Future<void> _settleArtwork(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.pump();
  }
}

Future<void> _waitCatalogRetry(WidgetTester tester, bool Function() ready,
    {required int delayMs}) async {
  await _settleArtwork(tester);
  for (var elapsed = 0; elapsed < delayMs + 250 && !ready(); elapsed += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await _settleArtwork(tester);
  expect(ready(), isTrue, reason: 'Expected a bounded catalog retry');
}

void main() {
  const song = Song(
      id: 'one',
      artist: 'Artist',
      title: 'One',
      album: '',
      audioUrl: '',
      youtubeVideoId: 'abcdefghijk',
      duration: Duration(minutes: 3),
      imageUrl: 'https://example.test/expired');
  const other = Song(
      id: 'two',
      artist: 'Artist',
      title: 'Two',
      album: '',
      audioUrl: '',
      duration: Duration(minutes: 3),
      imageUrl: 'https://example.test/second');

  for (final status in [403, 503]) {
    testWidgets('Full and mini recover a shared image after HTTP $status',
        (tester) async {
      final urls = <String>[];
      final images = <_TestCover>[];
      final refreshes = <String>[];
      const fresh = 'https://example.test/fresh';
      final artwork = PlaybackArtwork(
        network: (url) {
          urls.add(url);
          images.add(_TestCover());
          return images.last;
        },
        refresh: (id) async {
          refreshes.add(id);
          return fresh;
        },
      );
      addTearDown(artwork.dispose);
      artwork.select(song);
      await tester.pumpWidget(Directionality(
          textDirection: TextDirection.ltr,
          child: Row(children: [
            for (final size in [40.0, 260.0])
              SizedBox.square(
                  dimension: size,
                  child: PlayerCover(
                      artwork: artwork,
                      song: song,
                      placeholder: const Text('loading'))),
          ])));
      expect(find.text('loading'), findsNWidgets(2));
      images.single.result.completeError(NetworkImageLoadException(
          statusCode: status, uri: Uri.parse(song.imageUrl)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 499));
      expect(urls, [song.imageUrl]);
      await tester.pump(const Duration(milliseconds: 1));
      expect(urls, [song.imageUrl, status == 403 ? fresh : song.imageUrl]);
      expect(refreshes, status == 403 ? [song.youtubeVideoId] : isEmpty);
      images.last.loaded();
      await tester.pump();
      await tester.pump();
      expect(find.text('loading'), findsNothing);
      expect(find.byType(Image), findsNWidgets(2));
      for (final image in tester.widgetList<Image>(find.byType(Image))) {
        expect(image.image, same(images.last));
      }
      expect(artwork.resolvedUrl, urls.last);
      await tester.pumpWidget(const SizedBox());
    });
  }

  const roomSong = Song(
    id: 'yt_abcdefghijk', title: 'Room song', artist: 'Artist', album: '',
    imageUrl: 'https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg',
    audioUrl: 'https://music.youtube.com/watch?v=abcdefghijk',
    youtubeVideoId: 'abcdefghijk', duration: Duration(minutes: 3),
  );
  const exact = 'https://lh3.googleusercontent.com/real-cover=w640-h640';

  test('Exact room artwork rejects other tracks and untrusted image hosts', () {
    Map<String, Object?> row(String id, String url) => {
      'playlistPanelVideoRenderer': {
        'videoId': id,
        'title': {'runs': [{'text': 'Song'}]},
        'longBylineText': {'runs': [{'text': 'Artist'}]},
        'thumbnail': {'thumbnails': [{'url': url}]},
      },
    };
    final other = row('zzzzzzzzzzz', 'https://lh3.googleusercontent.com/wrong=w120-h120');
    final own = row(roomSong.youtubeVideoId, 'https://lh3.googleusercontent.com/real-cover=w120-h120');
    expect(YouTubeApiService.parseExactMusicArtwork([other], roomSong.youtubeVideoId), isNull);
    expect(YouTubeApiService.parseExactMusicArtwork([other, own], roomSong.youtubeVideoId), exact);
    expect(YouTubeApiService.parseExactMusicArtwork(
      [row(roomSong.youtubeVideoId, 'https://invalid.test/image')], roomSong.youtubeVideoId), isNull);
  });

  test('Exact Music artwork reads uncapped duplicate rows and rejects mismatched covers', () {
    Map<String, Object?> panel(String id, String url, int width, int height) => {
      'playlistPanelVideoRenderer': {
        'videoId': id,
        'thumbnail': {'thumbnails': [{'url':url,'width':width,'height':height}]},
      },
    };
    Map<String, Object?> catalog(String id, String url, {String? overlayId}) => {
      'musicResponsiveListItemRenderer': {
        'playlistItemData': {'videoId':id},
        if (overlayId != null) 'overlay': {'musicItemThumbnailOverlayRenderer': {
          'content': {'musicPlayButtonRenderer': {'playNavigationEndpoint': {
            'watchEndpoint': {'videoId':overlayId},
          }}},
        }},
        'thumbnail': {'musicThumbnailRenderer': {'thumbnail': {
          'thumbnails':[{'url':url,'width':120,'height':120}],
        }}},
      },
    };
    final id = roomSong.youtubeVideoId;
    final wide = panel(id,'https://lh3.googleusercontent.com/frame=w320-h180',320,180);
    final low = panel(id,'https://lh3.googleusercontent.com/small=w60-h60',60,60);
    final high = catalog(id,'https://lh3.googleusercontent.com/real-cover=s120');
    final unrelated = catalog('zzzzzzzzzzz','https://lh3.googleusercontent.com/wrong=s120');
    final conflict = catalog(id,'https://lh3.googleusercontent.com/wrong=s120',overlayId:'zzzzzzzzzzz');
    expect(YouTubeApiService.parseExactMusicArtwork([wide,unrelated,conflict],id),isNull);
    expect(YouTubeApiService.parseExactMusicArtwork([
      for (var i=0; i<25; i++) panel('a${i.toString().padLeft(10,'0')}',
        'https://lh3.googleusercontent.com/unrelated=w120-h120',120,120),
      wide,low,high,
    ],id),'https://lh3.googleusercontent.com/real-cover=s640');
  });

  testWidgets('Soulmate uses the exact music cover shared by mini and full player', (tester) async {
    final ids = <String>[];
    final urls = <String>[];
    final providers = <_TestCover>[];
    final artwork = PlaybackArtwork(
      catalogArtwork: (id) async { ids.add(id); return exact; },
      network: (url) { urls.add(url); providers.add(_TestCover()); return providers.last; },
    );
    addTearDown(artwork.dispose);
    artwork.select(roomSong, preferMusicCatalog: true);
    await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr,
      child: Row(children: [
        for (final size in [40.0, 260.0])
          SizedBox.square(dimension: size, child: PlayerCover(
            artwork: artwork, song: roomSong, placeholder: const Text('loading'))),
      ])));
    await tester.pump();
    expect(ids, [roomSong.youtubeVideoId]);
    expect(urls, [roomSong.imageUrl,exact]);
    providers.first.loaded(width:8,height:4);
    await tester.pump(); await tester.pump();
    expect(artwork.resolvedUrl,roomSong.imageUrl);
    expect(find.byType(Image), findsNWidgets(2));
    providers.last.loaded(width: 640, height: 640);
    await tester.pump(); await tester.pump();
    expect(artwork.resolvedUrl, exact);
    for (final image in tester.widgetList<Image>(find.byType(Image))) {
      expect(image.image, same(providers.last));
      expect(image.fit, BoxFit.cover);
    }
    expect(find.byType(Image), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Failed catalog cover falls back while ordinary playback makes no lookup', (tester) async {
    final ids = <String>[];
    final urls = <String>[];
    final providers = <_TestCover>[];
    final artwork = PlaybackArtwork(
      catalogArtwork: (id) async { ids.add(id); return exact; },
      network: (url) { urls.add(url); providers.add(_TestCover()); return providers.last; },
    );
    addTearDown(artwork.dispose);
    artwork.select(roomSong);
    expect(ids, isEmpty);
    providers.single.loaded();
    await tester.pump();
    artwork.select(roomSong, preferMusicCatalog: true);
    await tester.pump();
    expect(urls, [roomSong.imageUrl, roomSong.imageUrl, exact]);
    providers[1].loaded(width:8,height:4);
    await tester.pump();
    providers.last.result.completeError(NetworkImageLoadException(
      statusCode: 404, uri: Uri.parse(exact)));
    await tester.pump();
    expect(urls, [roomSong.imageUrl, roomSong.imageUrl, exact]);
    expect(ids, [roomSong.youtubeVideoId]);
    expect(artwork.resolvedUrl, roomSong.imageUrl);
    // Retry only twice, keeping the video frame even if every catalog
    // image fails. The exhausted lookup must not keep downloading.
    for (final delay in [1500, 4000]) {
      await tester.pump(Duration(milliseconds: delay));
      expect(urls.last, exact);
      providers.last.result.completeError(NetworkImageLoadException(
        statusCode: 503, uri: Uri.parse(exact)));
      await tester.pump();
      expect(artwork.resolvedUrl, roomSong.imageUrl);
    }
    expect(ids, List.filled(3, roomSong.youtubeVideoId));
    expect(urls, [roomSong.imageUrl, roomSong.imageUrl, exact, exact, exact]);
    await tester.pump(const Duration(seconds: 30));
    expect(ids, hasLength(3));
  });

  testWidgets('Missing catalog metadata retries, sharp exact cover replaces frame',
      (tester) async {
    var lookups = 0;
    final pending = Completer<String?>();
    final urls = <String>[];
    final providers = <_TestCover>[];
    final artwork = PlaybackArtwork(
      catalogArtwork: (id) {
        expect(id, roomSong.youtubeVideoId);
        return ++lookups == 1 ? pending.future : Future.value(exact);
      },
      network: (url) {
        urls.add(url);
        providers.add(_TestCover());
        return providers.last;
      },
    );
    addTearDown(artwork.dispose);
    artwork.select(roomSong, preferMusicCatalog: true);
    providers.first.loaded(width: 480, height: 360);
    await _settleArtwork(tester);
    expect(artwork.resolvedUrl, roomSong.imageUrl);
    pending.complete(null);
    await _settleArtwork(tester);
    await tester.pump(const Duration(milliseconds: 1499));
    expect(lookups, 1);
    await _waitCatalogRetry(tester, () => urls.length == 2, delayMs: 1);
    expect(lookups, 2);
    expect(urls, [roomSong.imageUrl, exact]);
    providers.last.loaded(width: 640, height: 640);
    await _settleArtwork(tester);
    expect(artwork.resolvedUrl, exact);
    await tester.pump(const Duration(seconds: 30));
    expect(lookups, 2);
  });

  testWidgets('A tiny decoded square never replaces the frame; retry can sharpen',
      (tester) async {
    var lookups = 0;
    const sharper = 'https://lh3.googleusercontent.com/fresh-cover=w640-h640';
    final urls = <String>[];
    final providers = <_TestCover>[];
    final artwork = PlaybackArtwork(
      catalogArtwork: (id) async {
        expect(id, roomSong.youtubeVideoId);
        return ++lookups == 1 ? exact : sharper;
      },
      network: (url) {
        urls.add(url);
        providers.add(_TestCover());
        return providers.last;
      },
    );
    addTearDown(artwork.dispose);
    artwork.select(roomSong, preferMusicCatalog: true);
    await _settleArtwork(tester);
    providers.first.loaded(width: 480, height: 360);
    await _settleArtwork(tester);
    expect(artwork.resolvedUrl, roomSong.imageUrl);
    providers.last.loaded(width: 120, height: 120);
    await _settleArtwork(tester);
    expect(artwork.resolvedUrl, roomSong.imageUrl);
    await _waitCatalogRetry(tester, () => urls.length == 3, delayMs: 1500);
    expect(urls, [roomSong.imageUrl, exact, sharper]);
    providers.last.loaded(width: 640, height: 640);
    await _settleArtwork(tester);
    expect(artwork.resolvedUrl, sharper);
    await tester.pump(const Duration(seconds: 30));
    expect(lookups, 2);
  });

  testWidgets('A genuine small album cover is retained if there is no frame yet',
      (tester) async {
    var lookups = 0;
    final providers = <_TestCover>[];
    final artwork = PlaybackArtwork(
      catalogArtwork: (id) async {
        expect(id, roomSong.youtubeVideoId);
        lookups++;
        return exact;
      },
      network: (_) {
        providers.add(_TestCover());
        return providers.last;
      },
    );
    addTearDown(artwork.dispose);
    artwork.select(roomSong, preferMusicCatalog: true);
    await _settleArtwork(tester);
    providers.last.loaded(width: 120, height: 120);
    await _settleArtwork(tester);
    final small = providers.last;
    expect(artwork.forSong(roomSong), same(small));
    for (final delay in [1500, 4000]) {
      final priorCount = providers.length;
      await _waitCatalogRetry(tester, () => providers.length == priorCount + 1,
          delayMs: delay);
      expect(providers.last, isNot(same(small)));
      providers.last.loaded(width: 120, height: 120);
      await _settleArtwork(tester);
      expect(artwork.forSong(roomSong), same(small));
    }
    expect(lookups, 3);
    artwork.select(null);
    await tester.pump();
  });

  testWidgets('Changing track cancels pending catalog retries and clears negatives',
      (tester) async {
    var lookups = 0;
    final providers = <_TestCover>[];
    final artwork = PlaybackArtwork(
      catalogArtwork: (id) async {
        expect(id, roomSong.youtubeVideoId);
        return ++lookups == 1 ? null : exact;
      },
      network: (_) {
        providers.add(_TestCover());
        return providers.last;
      },
    );
    addTearDown(artwork.dispose);
    artwork.select(roomSong, preferMusicCatalog: true);
    providers.first.loaded();
    await tester.pump();
    artwork.select(other);
    providers.last.loaded();
    await tester.pump(const Duration(seconds: 20));
    expect(lookups, 1);
    expect(artwork.resolvedUrl, other.imageUrl);
    artwork.select(roomSong, preferMusicCatalog: true);
    await tester.pump();
    expect(lookups, 2);
    providers[2].loaded();
    providers[3].loaded(width: 640, height: 640);
    await tester.pump();
    expect(artwork.resolvedUrl, exact);
  });

  testWidgets('Late room cover metadata never replaces a newer recording', (tester) async {
    final lookup = Completer<String?>();
    final urls = <String>[];
    final providers = <_TestCover>[];
    final artwork = PlaybackArtwork(
      catalogArtwork: (_) => lookup.future,
      network: (url) { urls.add(url); providers.add(_TestCover()); return providers.last; },
    );
    addTearDown(artwork.dispose);
    artwork.select(roomSong, preferMusicCatalog: true);
    artwork.select(other);
    lookup.complete(exact);
    providers.last.loaded();
    providers.first.loaded();
    await tester.pump();
    expect(urls, [roomSong.imageUrl,other.imageUrl]);
    expect(artwork.forSong(roomSong), isNull);
    expect(artwork.forSong(other), same(providers.last));
  });

  testWidgets('Late frame cannot downgrade square artwork and repeated recording reuses lookup', (tester) async {
    final lookups = <String>[];
    final providers = <_TestCover>[];
    final artwork = PlaybackArtwork(catalogArtwork:(id) async {
      lookups.add(id); return exact;
    }, network: (_) { providers.add(_TestCover()); return providers.last; });
    addTearDown(artwork.dispose);
    artwork.select(roomSong,preferMusicCatalog:true);
    await tester.pump();
    providers[1].loaded(width: 640, height: 640);
    await tester.pump();
    providers[0].loaded(width:8,height:4);
    await tester.pump();
    expect(artwork.resolvedUrl,exact);
    artwork.select(roomSong,preferMusicCatalog:true);
    await tester.pump();
    expect(lookups,[roomSong.youtubeVideoId]);
    providers[2].loaded(width:8,height:4);
    providers[3].loaded(width:8,height:4);
    await tester.pump();
    // CDN returned a wide image despite the catalog's square claim; keep
    // the existing exact video frame, not a false album-art upgrade.
    expect(artwork.resolvedUrl,roomSong.imageUrl);
    artwork.select(null);
  });

  testWidgets('Previous song completions and pending retries are ignored',
      (tester) async {
    final providers = <_TestCover>[];
    final artwork = PlaybackArtwork(network: (_) {
      providers.add(_TestCover());
      return providers.last;
    });
    addTearDown(artwork.dispose);
    artwork.select(song);
    artwork.select(other);
    providers.last.loaded();
    await tester.pump();
    providers.first.loaded();
    await tester.pump();
    expect(artwork.forSong(song), isNull);
    expect(artwork.forSong(other), same(providers.last));
    artwork.select(song);
    providers.last.result.completeError(TimeoutException('offline'));
    await tester.pump();
    artwork.select(null);
    await tester.pump(const Duration(seconds: 30));
    expect(artwork.forSong(song), isNull);
    expect(providers, hasLength(3));
  });
}
