import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/playback_artwork.dart';
import 'package:soulstream/widgets/player_cover.dart';

class _TestCover extends ImageProvider<_TestCover> {
  final result = Completer<ImageInfo>();

  @override
  Future<_TestCover> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_TestCover key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(result.future);

  void loaded() {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
    final picture = recorder.endRecording();
    result.complete(ImageInfo(image: picture.toImageSync(3, 3)));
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
