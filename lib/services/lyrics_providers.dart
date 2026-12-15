part of 'lyrics_service.dart';

class _LyricsSources {
  _LyricsSources(this.client, this.track, this.captions, this.music);
  final http.Client client;
  final _Track track;
  final CaptionLookup? captions;
  final MusicLookup? music;
  static const empty = LyricsResult();
  static const contact = String.fromEnvironment('SOULSTREAM_LYRICS_CONTACT',
      defaultValue: 'kaboj72125@celebgp.com');
  static const project = 'https://github.com/Sunny121-099/SoulStream';
  static const unison = 'unison.betterlyrics.org';
  static const red = 'lrc.red';
  static const bini = 'lyrics-api.binimum.org';

  Future<LyricsResult> get(LyricsProvider source) => switch (source) {
    LyricsProvider.lrcRed => _recording(false),
    LyricsProvider.biniLyrics => _recording(true),
    LyricsProvider.betterLyrics => _better(false),
    LyricsProvider.portato => _better(true),
    LyricsProvider.lyricsPlus => _plus(),
    LyricsProvider.unison => _unison(),
    LyricsProvider.youtubeCaptions => (captions ?? _captions)(track.videoId),
    LyricsProvider.youtubeMusic => _youtubeMusic(),
    LyricsProvider.kugou => _kugou(),
    LyricsProvider.lrclib => _lrclib(),
    LyricsProvider.genius => _genius(),
  };

  Map<String, String> get details => {
    if (track.album.isNotEmpty) 'album': track.album,
    if (track.seconds > 0) 'duration': track.seconds.toString(),
  };

  Future<String> _read(Uri url, {int timeout = 2400}) async {
    final request = http.Request('GET', url)..followRedirects = false;
    if (!kIsWeb) {
      final address = url.host == red ? contact : '$project/issues';
      request.headers['User-Agent'] = 'SoulStream/1.0 ($project; $address)';
    } else if (url.host == red) {
      request.headers['X-Client-ID'] = 'SoulStream/1.0 ($project; $contact)';
    }
    final limit = Duration(milliseconds: timeout);
    final response = await client.send(request).timeout(limit);
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(limit)) {
      if (response.statusCode != 200 || bytes.length + chunk.length > 2500000) return '';
      bytes.add(chunk);
    }
    if (response.statusCode == 200) return utf8.decode(bytes.takeBytes());
    return '';
  }

  Future<dynamic> _json(String host, String path, Map<String, String> params,
      {int timeout = 2400}) async {
    final text = await _read(Uri.https(host, path, params), timeout: timeout);
    return text.isEmpty ? null : jsonDecode(text);
  }

  String _clean(String value) => value.toLowerCase()
      .replaceAll(RegExp(r'\s*[\(\[]\s*(?:from\b|movie\b|official\b|feat\b|original motion picture)[^\)\]]*[\)\]]'), '')
      .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]', unicode: true), '');

  String get primary => track.artist.split(RegExp(r',| & | feat\.? |、|;', caseSensitive: false)).first.trim();

  // Do not accept a search engine's first result without checking the recording.
  bool _matches(dynamic title, dynamic artist, dynamic length) {
    if (title is! String || artist is! String || _clean(title) != _clean(track.title)) return false;
    final singer = _clean(primary);
    if (singer.isEmpty || !_clean(artist).contains(singer)) return false;
    final seconds = double.tryParse('$length') ?? 0;
    return track.seconds == 0 || seconds == 0 || (track.seconds - seconds).abs() <= 4;
  }

  Future<LyricsResult> _recording(bool binimum) async {
    final response = binimum
        ? await _json(bini, '/', {'track': track.title, 'artist': track.artist, ...details})
        : await _json(red, '/search.json', {'q': '${track.title} $primary'});
    final entries = response?[binimum ? 'results' : 'hits'];
    if (entries is! List) return empty;
    final matches = entries.whereType<Map>().where((row) {
      return _matches(row['track_name'] ?? row['title'] ?? (binimum ? track.title : null),
          row['artist_name'] ?? row['artist'] ?? (binimum ? track.artist : null),
          row['duration']);
    }).toList();
    double score(Map row) {
      final duration = double.tryParse('${row['duration']}') ?? 0;
      return (row['timing_type'] == 'word' ? 0.0 : 10.0) +
          (duration > 0 && track.seconds > 0 ? (track.seconds - duration).abs() : 5.0);
    }
    matches.sort((a,b) => score(a).compareTo(score(b)));
    for (final row in matches.take(2)) {
      final id = '${row['isrc'] ?? ''}';
      final url = RegExp(r'^[a-zA-Z0-9]{12}$').hasMatch(id)
          ? Uri.https(red, '/s/$id.ttml')
          : Uri.tryParse('${row['lyricsUrl'] ?? ''}');
      if (url == null || url.scheme != 'https' || !{red, bini}.contains(url.host) ||
          url.userInfo.isNotEmpty || url.port != 443) {
        continue;
      }
      final parsed = LyricsFormats.ttml(await _read(url));
      if (!parsed.isEmpty) {
        return parsed.attributed(binimum ? LyricsProvider.biniLyrics : LyricsProvider.lrcRed,
          url: Uri.https(red, '/'));
      }
    }
    return empty;
  }

  Future<LyricsResult> _better(bool karaoke) async {
    final data = await _json(karaoke ? 'lyrics-api.boidu.dev' : 'api.betterlyrics.org',
        karaoke ? '/qq/getLyrics' : '/getLyrics', {
          's': track.title, 'a': track.artist,
          if (track.album.isNotEmpty) 'al': track.album,
          if (track.seconds > 0) 'd': track.seconds.toString(),
        });
    if (data is! Map) return empty;
    final input = data['ttml'] ?? data['lyrics'] ?? data['qrc'];
    if (input is! String) return empty;
    return karaoke ? LyricsFormats.qrc(input) : LyricsFormats.ttml(input);
  }

  Future<LyricsResult> _plus() async {
    for (final host in ['lyricsplus.binimum.org', 'lyricsplus.prjktla.my.id',
        'lyricsplus.prjktla.workers.dev']) {
      try {
        final data = await _json(host, '/v2/lyrics/get', {
          'title': track.title, 'artist': track.artist, ...details,
        }, timeout: 1250);
        final result = LyricsService.parseLyricsPlus(data);
        if (!result.isEmpty) return result;
      } catch (_) {
        // Continue with the next community mirror.
      }
    }
    return empty;
  }

  Future<LyricsResult> _unison() async {
    for (final query in [
      if (track.videoId.isNotEmpty) {'v': track.videoId},
      {'song': track.title, 'artist': track.artist, ...details},
    ]) {
      final response = await _json(unison, '/lyrics', query);
      final data = response?['data'];
      if (data is! Map || data['hidden'] == true || data['lyrics'] is! String) continue;
      final result = LyricsFormats.document(data['lyrics'], allowPlain: data['format'] == 'plain');
      if (result.isEmpty) continue;
      final id = data['videoId'] ?? track.videoId;
      final curator = data['submitter'];
      final key = curator?['keyId'];
      return result.attributed(LyricsProvider.unison,
          by: curator?['displayName']?.toString(),
          author: key == null ? null : Uri.https(unison, '/curator/$key'),
          url: Uri.https(unison, id == '' ? '/' : '/song/$id'));
    }
    return empty;
  }

  static Future<LyricsResult> _captions(String videoId) async {
    final youtube = YoutubeExplode();
    try {
      final client = youtube.videos.closedCaptions;
      final manifest = await client.getManifest(videoId)
          .timeout(const Duration(seconds: 2));
      if (manifest.tracks.isEmpty) return empty;
      final info = manifest.tracks.firstWhere((t) => !t.isAutoGenerated,
          orElse: () => manifest.tracks.first);
      final track = await client.get(info).timeout(const Duration(seconds: 2));
      final lines = [
        for (final c in track.captions)
          if (c.text.trim().isNotEmpty)
            LyricLine(timestamp: c.offset, text: c.text.trim()),
      ];
      return LyricsFormats._result(lines);
    } finally {
      youtube.close();
    }
  }

  Future<LyricsResult> _youtubeMusic() async {
    final send = music ?? postYouTubeMusic;
    final next = await send('next', {'videoId': track.videoId, 'isAudioOnly': true});
    if (next.statusCode != 200) return empty;
    final browseId = LyricsFormats.lyricsTab(jsonDecode(utf8.decode(next.bodyBytes)));
    if (browseId == null) return empty;
    final response = music == null
        ? await browseTimedLyrics(browseId)
        : await send('browse', {'browseId': browseId});
    if (response.statusCode != 200) return empty;
    return LyricsFormats.youtubeMusic(jsonDecode(utf8.decode(response.bodyBytes)));
  }

  Future<LyricsResult> _kugou() async {
    const host = 'lyrics.kugou.com';
    const common = {'ver': '1', 'client': 'pc'};
    final response = await _json(host, '/search',
        {...common, 'man': 'yes', 'keyword': '${track.title} $primary'});
    final entries = response?['candidates'];
    if (entries is! List) return empty;
    for (final row in entries.whereType<Map>()) {
      final ms = double.tryParse('${row['duration']}') ?? 0;
      if (!_matches(row['song'], row['singer'], ms > 10000 ? ms / 1000 : ms) ||
          row['id'] == null || row['accesskey'] == null) {
        continue;
      }
      final data = await _json(host, '/download', {
        ...common, 'fmt': 'lrc', 'charset': 'utf8',
        'id': '${row['id']}', 'accesskey': '${row['accesskey']}',
      });
      if (data?['content'] is String) {
        return LyricsFormats.document(utf8.decode(base64Decode(data['content'])));
      }
      break;
    }
    return empty;
  }

  Future<LyricsResult> _lrclib() async {
    const host = 'lrclib.net';
    final query = {'track_name': track.title, 'artist_name': track.artist};
    final exact = await _json(host, '/api/get', {
      ...query, if (track.album.isNotEmpty) 'album_name': track.album,
      if (track.seconds > 0) 'duration': track.seconds.toString(),
    });
    LyricsResult read(Map data) {
      if (!_matches(data['trackName'] ?? track.title, data['artistName'] ?? track.artist,
          data['duration'])) {
        return empty;
      }
      return LyricsFormats._result(LyricsService.parseLrc(data['syncedLyrics'] ?? ''));
    }
    if (exact is Map) {
      final parsed = read(exact);
      if (!parsed.isEmpty) return parsed;
    }
    final matches = await _json(host, '/api/search', {'track_name': track.title, 'artist_name': primary});
    if (matches is List) {
      for (final m in matches.whereType<Map>()) {
        final parsed = read(m);
        if (!parsed.isEmpty) return parsed;
      }
    }
    return empty;
  }

  Future<LyricsResult> _genius() async {
    const host = 'genius.com';
    final result = await _json(host, '/api/search/song', {'q': '${track.title} $primary'});
    final sections = result?['response']?['sections'];
    if (sections is! List) return empty;
    for (final section in sections.whereType<Map>()) {
      if (section['hits'] is! List) continue;
      for (final hit in (section['hits'] as List).whereType<Map>()) {
        final row = hit['result'];
        if (row is! Map || !_matches(row['title'], row['primary_artist']?['name'], null)) continue;
        final uri = Uri.tryParse('${row['url']}');
        if (uri == null || uri.scheme != 'https' || uri.host != host || uri.port != 443 ||
            uri.userInfo.isNotEmpty || !uri.path.endsWith('-lyrics')) {
          continue;
        }
        return LyricsFormats.genius(await _read(uri)).attributed(LyricsProvider.genius, url: uri);
      }
    }
    return empty;
  }
}
