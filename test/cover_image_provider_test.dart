import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/cover_image_provider.dart';

void main() {
  const url = 'https://example.com/album.jpg';

  test('native HTTPS artwork uses a stable disk cache key and sized decoding', () {
    final first = songCoverImage(url, cacheWidth: 128, cacheHeight: 128);
    final reopened = songCoverImage(url, cacheWidth: 128, cacheHeight: 128);
    expect(first, isA<ResizeImage>());
    expect((first as ResizeImage).imageProvider, isA<CachedNetworkImageProvider>());
    expect(reopened, first);
    expect(songCoverImage(url, cacheWidth: 256), isNot(first));
  });

  test('a different cover URL cannot reuse the previous cover cache entry', () {
    expect(songCoverImage(url), isNot(songCoverImage('https://example.com/other.jpg')));
  });
}
