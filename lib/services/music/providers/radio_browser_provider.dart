import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../models/song.dart';
import '../music_provider.dart';

/// Free, key-less live internet radio provider powered by Radio Browser.
class RadioBrowserProvider extends MusicProvider {
  static const Map<String, String> _headers = {'User-Agent': 'SoulStream/1.0'};

  @override
  String get id => 'radio_browser';

  @override
  String get displayName => 'Radio Browser';

  @override
  Future<List<Song>> search(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return getStationsByTag('lofi');

    try {
      final encoded = Uri.encodeComponent(clean);
      final uri = Uri.parse(
        'https://de1.api.radio-browser.info/json/stations/byname/$encoded?limit=25&hidebroken=true&order=clickcount&reverse=true',
      );
      final resp = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 7));
      if (resp.statusCode != 200) return const [];
      return parseStations(jsonDecode(resp.body), tag: clean);
    } catch (_) {
      return const [];
    }
  }

  Future<List<Song>> getStationsByTag(String tag) async {
    try {
      final safeTag = Uri.encodeComponent(tag.trim().toLowerCase());
      final uri = Uri.parse(
        'https://de1.api.radio-browser.info/json/stations/bytag/$safeTag?limit=25&hidebroken=true&order=clickcount&reverse=true',
      );
      final resp = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 7));
      if (resp.statusCode != 200) return const [];
      return parseStations(jsonDecode(resp.body), tag: tag);
    } catch (_) {
      return const [];
    }
  }

  static List<Song> parseStations(dynamic list, {String tag = 'radio'}) {
    if (list is! List) return const [];
    final List<Song> stations = [];
    for (final item in list) {
      if (item is! Map) continue;
      final streamUrl = (item['url_resolved'] ?? item['url'] ?? '').toString();
      if (streamUrl.isEmpty) continue;

      final uuid = (item['stationuuid'] ?? streamUrl).toString();
      final name =
          decodeHtmlEntities((item['name'] ?? 'Live Station').toString().trim());
      final country = (item['country'] ?? 'Global').toString();
      final bitrate = (item['bitrate'] as num?)?.toInt() ?? 0;
      final favicon = (item['favicon'] ?? '').toString();
      final subtitle = bitrate > 0 ? '$country • ${bitrate}kbps' : country;

      stations.add(Song(
        id: 'radio_$uuid',
        title: name,
        artist: subtitle,
        album: 'Live Radio • ${tag.toUpperCase()}',
        imageUrl: favicon,
        audioUrl: streamUrl,
        duration: Duration.zero,
        moodTag: tag,
        sourceName: 'Live Radio',
        isLiveRadio: true,
      ));
    }
    return stations;
  }
}
