import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:soulstream/services/cover_image_provider.dart';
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

class _StreamingCover extends ImageProvider<_StreamingCover> {
  final _CoverStream frames = _CoverStream();

  @override
  Future<_StreamingCover> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_StreamingCover key, ImageDecoderCallback decode) => frames;
}

class _CoverStream extends ImageStreamCompleter {
  void publish(int width, int height) {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
    final picture = recorder.endRecording();
    setImage(ImageInfo(image: picture.toImageSync(width, height)));
    picture.dispose();
  }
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


  test('Active playback shares the listing disk-cache provider', () {
    final provider = PlaybackArtwork.coverProvider(song.imageUrl) as ResizeImage;
    expect(provider.imageProvider, isA<CachedNetworkImageProvider>());
    expect(provider.imageProvider, songCoverImage(song.imageUrl));
  });

  test('Existing genuine square artwork variants are never made smaller', () {
    YouTubeVideoItem track(String url) => YouTubeVideoItem(
      videoId: song.youtubeVideoId, title: song.title,
      channelTitle: song.artist, thumbnailUrl: url,
    );
    const prefix = 'https://lh3.googleusercontent.com/cover';
    expect(track('$prefix=s120').defaultThumbnail, '$prefix=s640');
    expect(track('$prefix=w120-h120-c').defaultThumbnail, '$prefix=w640-h640-c');
    expect(track('$prefix=s1080').defaultThumbnail, '$prefix=s1080');
    expect(track('$prefix=w1080-h1080').defaultThumbnail, '$prefix=w1080-h1080');
    expect(track('$prefix=w480-h360').defaultThumbnail, '$prefix=w480-h360');
    expect(track('https://example.test/cover=s120').defaultThumbnail,
      'https://example.test/cover=s120');
  });

  testWidgets('Same exact recording keeps its decoded high-quality cover during lower-quality reload', (tester) async {
    final providers = <_TestCover>[];
    final artwork = PlaybackArtwork(network: (_) {
      providers.add(_TestCover());
      return providers.last;
    });
    addTearDown(artwork.dispose);
    final cloned = Song.fromJson({...song.toJson(), 'imageUrl': 'https://example.test/low'});
    artwork.select(song);
    providers.single.loaded(width: 240, height: 240);
    await tester.pump();
    final original = artwork.frameForSong(song)!;
    artwork.select(cloned);
    expect(artwork.frameForSong(cloned), same(original));
    expect(artwork.frameForSong(song), isNull);
    providers.last.loaded(width: 48, height: 48);
    await tester.pump();
    expect(artwork.frameForSong(cloned), same(original));
    expect(artwork.resolvedUrl, song.imageUrl);
    artwork.select(cloned);
    providers.last.result.completeError(TimeoutException('slow network'));
    await tester.pump();
    expect(artwork.frameForSong(cloned), same(original));
    artwork.select(other);
    expect(artwork.frameForSong(other), isNull);
    providers.last.loaded(width: 45, height: 45);
    await tester.pump();
    expect(artwork.frameForSong(other)!.image.width, 45);
    expect(artwork.frameForSong(cloned), isNull);
  });

  testWidgets('Cached cover refresh cannot bypass decoded quality guard', (tester) async {
    final provider = _StreamingCover();
    final artwork = PlaybackArtwork(network: (_) => provider);
    addTearDown(artwork.dispose);
    artwork.select(song);
    await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr,
      child: PlayerCover(artwork: artwork, song: song,
        placeholder: const Text('loading'))));
    provider.frames.publish(240, 240);
    await tester.pump(); await tester.pump();
    expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 240);
    provider.frames.publish(48, 48);
    await tester.pump();
    expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 240);
    provider.frames.publish(320, 320);
    await tester.pump();
    expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 320);
    artwork.select(null);
    provider.frames.publish(420, 420);
    await tester.pump();
    expect(artwork.frameForSong(song), isNull);
    await tester.pumpWidget(const SizedBox());
  });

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
      expect(find.byType(RawImage), findsNWidgets(2));
      for (final image in tester.widgetList<RawImage>(find.byType(RawImage))) {
        expect(image.image, same(artwork.frameForSong(song)!.image));
      }
      expect(artwork.forSong(song), same(images.last));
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
    expect(find.byType(RawImage), findsNWidgets(2));
    providers.last.loaded();
    await tester.pump(); await tester.pump();
    expect(artwork.resolvedUrl, exact);
    for (final image in tester.widgetList<RawImage>(find.byType(RawImage))) {
      expect(image.image, same(artwork.frameForSong(roomSong)!.image));
      expect(image.fit, BoxFit.cover);
    }
    expect(artwork.forSong(roomSong), same(providers.last));
    expect(find.byType(RawImage), findsNWidgets(2));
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
    providers[1].loaded();
    await tester.pump();
    providers[0].loaded(width:8,height:4);
    await tester.pump();
    expect(artwork.resolvedUrl,exact);
    artwork.select(roomSong,preferMusicCatalog:true);
    await tester.pump();
    expect(lookups,[roomSong.youtubeVideoId]);
    expect(providers.length, 3);
    providers[2].loaded(width:8,height:4);
    await tester.pump();
    // A fresh non-square CDN result cannot erase the already-decoded,
    // exact square cover of this same track.
    expect(artwork.resolvedUrl,exact);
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
