part of 'lyrics_service.dart';

class _LyricsSources {
  _LyricsSources(this.client, this.track, this.captions, this.music);
  final http.Client client;
  final _Track track;
  final CaptionLookup? captions;
  final MusicLookup? music;
  bool hadTransientFailure = false;
  bool rateLimited = false;

  void noteTransportFailure(Object error) {
    if (error is TimeoutException || error is http.ClientException) {
      hadTransientFailure = true;
    }
  }

  void noteStatus(int code) {
    if (code == 429) rateLimited = true;
    if (code == 408 || (code >= 500 && code <= 599)) {
      hadTransientFailure = true;
    }
  }
  static const empty = LyricsResult();
  static const contact = String.fromEnvironment('SOULSTREAM_LYRICS_CONTACT',
      defaultValue: 'kaboj72125@celebgp.com');
  static const project = 'https://github.com/craftedbysunny/SoulStream';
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
    noteStatus(response.statusCode);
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

  static final _artists = RegExp(r',| & | feat\.? |、|;| featuring | / ', caseSensitive: false);
  static final _edit = RegExp(
    r'\b(live|remix|mix|cover|acoustic|instrumental|karaoke|reprise|demo|remaster(?:ed)?|sped up|slowed|radio edit|version|unplugged)\b',
    caseSensitive: false,
  );
  static final _soundtrack = RegExp(r'[\(\[]\s*(?:from\b|movie\b)\s*:?\s*([^\)\]]+)[\)\]]', caseSensitive: false);

  String _clean(String value) => value.toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]', unicode: true), '');

  String _title(String value) => _clean(value.replaceAllMapped(
      RegExp(r'\s*[\(\[]\s*(?:from\b|movie\b|official\b|feat\b|original motion picture)[^\)\]]*[\)\]]', caseSensitive: false),
      (m) => _edit.hasMatch(m[0]!) ? m[0]! : ''));

  String get primary => track.artist.split(_artists).first.trim();

  // Search endpoints must identify their result. Exact lookup endpoints can
  // return only a document. Never manufacture evidence from the query.
  LyricsMatch? _match(Map row, {bool search = false, bool byVideo = false, bool envelope = false}) {
    final video = row['videoId'] ?? row['video_id'] ?? row['youtubeVideoId'];
    if (video != null && video != '' && track.videoId.isNotEmpty && video != track.videoId) {
      return null;
    }
    final exactVideo = track.videoId.isNotEmpty && (byVideo || video == track.videoId);
    final title = row['track_name'] ?? row['trackName'] ?? row['title'] ?? row['song'] ?? row['track'];
    final artist = row['artist_name'] ?? row['artistName'] ?? row['artist'] ?? row['singer'];
    final album = row['album_name'] ?? row['albumName'] ?? row['album'];
    final named = title is String && artist is String;
    if (search && !named && !exactVideo) return null;
    if (title != null) {
      if (title is! String || _title(title).isEmpty || _title(title) != _title(track.title)) return null;
      final expected = _soundtrack.firstMatch(track.title)?[1];
      final actual = _soundtrack.firstMatch(title)?[1];
      if (expected != null && actual != null && _clean(expected) != _clean(actual)) return null;
    }
    if (artist != null) {
      if (artist is! String || _clean(primary).isEmpty ||
          !artist.split(_artists).map(_clean).contains(_clean(primary))) {
        return null;
      }
    }
    if (album is String && album.isNotEmpty && track.album.isNotEmpty &&
        _title(album) != _title(track.album)) {
      return null;
    }
    if (row['version'] case final String version) {
      if (_edit.hasMatch(version) && !_clean(track.title).contains(_clean(version))) return null;
    }
    final raw = row['durationMs'] ?? row['duration_ms'] ?? row['duration'];
    final length = double.tryParse('$raw') ?? 0;
    if (!length.isFinite || length < 0) return null;
    final seconds = row['durationMs'] != null || row['duration_ms'] != null || length > 10000
        ? length / 1000 : length;
    final known = seconds > 0 && track.seconds > 0;
    final difference = (track.seconds - seconds).abs();
    if (known && difference > 4) return null;
    if (exactVideo || (named && known && difference <= 1.5)) return LyricsMatch.recording;
    if (named) return LyricsMatch.metadata;
    if (!envelope && _edit.hasMatch(track.title) && title == null) return null;
    return LyricsMatch.query;
  }

  LyricsMatch? _documentMatch(Map data) {
    final metadata = data['metadata'] ?? data['trackInfo'];
    if (metadata is! Map) return _match(data);
    final outer = _match(data, envelope: true);
    if (outer == null) return null;
    final inner = _match(metadata, envelope: outer != LyricsMatch.query);
    if (inner == null) return null;
    return inner.index > outer.index ? inner : outer;
  }

  List<({Map row, LyricsMatch match})> _ranked(List entries, {bool search = true}) {
    final candidates = [
      for (final row in entries.whereType<Map>())
        if (_match(row, search: search) case final match?) (row: row, match: match),
    ];
    candidates.sort((a, b) {
      final identity = b.match.index.compareTo(a.match.index);
      if (identity != 0) return identity;
      final wordsA = a.row['timing_type'] == 'word';
      final wordsB = b.row['timing_type'] == 'word';
      if (wordsA != wordsB) return wordsA ? -1 : 1;
      num delta(Map row) => (track.seconds - (double.tryParse('${row['duration']}') ?? 0)).abs();
      return delta(a.row).compareTo(delta(b.row));
    });
    return candidates;
  }

  Future<LyricsResult> _recording(bool binimum) async {
    final response = binimum
        ? await _json(bini, '/', {'track': track.title, 'artist': track.artist, ...details})
        : await _json(red, '/search.json', {'q': '${track.title} $primary'});
    final entries = response?[binimum ? 'results' : 'hits'];
    if (entries is! List) return empty;
    for (final candidate in _ranked(entries, search: !binimum).take(2)) {
      final row = candidate.row;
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
          confidence: candidate.match, url: url.host == red ? Uri.https(red, '/') : null);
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
    final match = _documentMatch(data);
    if (match == null) return empty;
    final input = data['ttml'] ?? data['lyrics'] ?? data['qrc'];
    if (input is! String) return empty;
    final result = karaoke ? LyricsFormats.qrc(input) : LyricsFormats.ttml(input);
    return result.attributed(karaoke ? LyricsProvider.portato : LyricsProvider.betterLyrics,
        confidence: match);
  }

  Future<LyricsResult> _plus() async {
    for (final host in ['lyricsplus.binimum.org', 'lyricsplus.prjktla.my.id',
        'lyricsplus.prjktla.workers.dev']) {
      try {
        final data = await _json(host, '/v2/lyrics/get', {
          'title': track.title, 'artist': track.artist, ...details,
        }, timeout: 1250);
        if (data is! Map) continue;
        final match = _documentMatch(data);
        if (match == null) continue;
        final result = LyricsService.parseLyricsPlus(data);
        if (!result.isEmpty) return result.attributed(LyricsProvider.lyricsPlus, confidence: match);
      } catch (error) {
        noteTransportFailure(error);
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
      final match = _match(data, byVideo: query.containsKey('v'));
      if (match == null) continue;
      final result = LyricsFormats.document(data['lyrics'], allowPlain: data['format'] == 'plain');
      if (result.isEmpty) continue;
      final id = data['videoId'] ?? track.videoId;
      final curator = data['submitter'];
      final key = curator?['keyId'];
      return result.attributed(LyricsProvider.unison, confidence: match,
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
    noteStatus(next.statusCode);
    if (next.statusCode != 200) return empty;
    final browseId = LyricsFormats.lyricsTab(jsonDecode(utf8.decode(next.bodyBytes)));
    if (browseId == null) return empty;
    final response = music == null
        ? await browseTimedLyrics(browseId)
        : await send('browse', {'browseId': browseId});
    noteStatus(response.statusCode);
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
    for (final candidate in _ranked(entries).take(2)) {
      final row = candidate.row;
      if (row['id'] == null || row['accesskey'] == null) continue;
      final data = await _json(host, '/download', {
        ...common, 'fmt': 'lrc', 'charset': 'utf8',
        'id': '${row['id']}', 'accesskey': '${row['accesskey']}',
      });
      if (data?['content'] is String) {
        final parsed = LyricsFormats.document(utf8.decode(base64Decode(data['content'])));
        if (!parsed.isEmpty) return parsed.attributed(LyricsProvider.kugou, confidence: candidate.match);
      }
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
    LyricsResult read(Map data, LyricsMatch match) =>
        LyricsFormats._result(LyricsService.parseLrc(data['syncedLyrics'] ?? ''))
            .attributed(LyricsProvider.lrclib, confidence: match);
    if (exact is Map) {
      final match = _match(exact);
      if (match != null) {
        final parsed = read(exact, match);
        if (!parsed.isEmpty) return parsed;
      }
    }
    final matches = await _json(host, '/api/search', {'track_name': track.title, 'artist_name': primary});
    if (matches is List) {
      for (final entry in _ranked(matches)) {
        final parsed = read(entry.row, entry.match);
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
        if (row is! Map) continue;
        final match = _match({'title': row['title'], 'artist': row['primary_artist']?['name']}, search: true);
        if (match == null) continue;
        final uri = Uri.tryParse('${row['url']}');
        if (uri == null || uri.scheme != 'https' || uri.host != host || uri.port != 443 ||
            uri.userInfo.isNotEmpty || !uri.path.endsWith('-lyrics')) {
          continue;
        }
        return LyricsFormats.genius(await _read(uri)).attributed(LyricsProvider.genius, confidence: match, url: uri);
      }
    }
    return empty;
  }
}
