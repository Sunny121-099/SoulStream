import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Public artwork only. No authentication headers, downloads, or audio here.
/// On native platforms reuse disk-cached image bytes across app restarts;
/// decoded images remain independently sized for each UI surface.
ImageProvider<Object> songCoverImage(
  String url, {
  int? cacheWidth,
  int? cacheHeight,
}) {
  final ImageProvider<Object> provider = kIsWeb || !url.startsWith('https://')
      ? NetworkImage(url)
      : CachedNetworkImageProvider(url);
  if (cacheWidth == null && cacheHeight == null) return provider;
  return ResizeImage(provider, width: cacheWidth, height: cacheHeight,
      policy: ResizeImagePolicy.fit);
}
