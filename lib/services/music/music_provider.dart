import '../../models/song.dart';

/// Common interface implemented by every music source provider in SoulStream.
abstract class MusicProvider {
  String get id;
  String get displayName;
  bool get requiresConfiguration => false;
  Future<bool> isConfigured() async => true;

  Future<List<Song>> search(String query);
  Future<List<Song>> getTrending() async => const [];
}

/// Normalized search response produced by [SearchManager].
class MusicSearchResult {
  final List<Song> songs;
  final String providerId;
  final String providerName;
  final bool isOfflineFallback;
  final String? notice;

  const MusicSearchResult({
    required this.songs,
    this.providerId = '',
    this.providerName = '',
    this.isOfflineFallback = false,
    this.notice,
  });
}

String decodeHtmlEntities(String input) {
  return input
      .replaceAll('&quot;', '"')
      .replaceAll('&amp;', '&')
      .replaceAll('&#39;', "'")
      .replaceAll('&#039;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');
}
