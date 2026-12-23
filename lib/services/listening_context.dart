import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'diagnostics.dart';
import 'recommendation_copy.dart';
import 'weather_service.dart';
import 'youtube_api_service.dart';

typedef GeminiExchange = ({
  String action,
  DateTime startedAt,
  String sent,
  String? prompt,
  String? copy,
  Object? reply,
  int? statusCode,
  SoulAiRequestStatus requestStatus,
});

enum SoulAiOutcome {
  success, disabled, cancelled, invalidInput, rateLimited, timeout,
  network, server, invalidResponse, rejected,
}

class SoulAiRequestStatus {
  const SoulAiRequestStatus(this.outcome, {
    this.httpStatus, this.attempts = 0, this.retryAfter,
  });
  final SoulAiOutcome outcome;
  final int? httpStatus;
  final int attempts;
  final Duration? retryAfter;

  String get label {
    final http = httpStatus == null ? '' : ' · HTTP $httpStatus';
    final result = switch (outcome) {
      SoulAiOutcome.success => 'Success',
      SoulAiOutcome.disabled => 'Soul AI unavailable or off',
      SoulAiOutcome.cancelled => 'Cancelled',
      SoulAiOutcome.invalidInput => 'Invalid request$http',
      SoulAiOutcome.rateLimited => 'Rate limited$http',
      SoulAiOutcome.timeout => 'Timed out',
      SoulAiOutcome.network => 'Network unavailable',
      SoulAiOutcome.server => 'Server unavailable$http',
      SoulAiOutcome.invalidResponse => 'No usable result$http',
      SoulAiOutcome.rejected => 'Request rejected$http',
    };
    return attempts > 1 ? '$result · $attempts attempts' : result;
  }
}

class SoulChatAnswer {
  const SoulChatAnswer(this.status, {this.text, this.query});
  final SoulAiRequestStatus status;
  final String? text;
  final String? query;
  bool get success => status.outcome == SoulAiOutcome.success && text != null;
}

typedef GeminiActivity = ({bool recording, List<GeminiExchange> exchanges});

const soulBackendUrl = 'https://soulstream-auto-moods-api.onrender.com';

enum SoulSearchMode {
  song('Song'),
  activity('Activity'),
  mood('Mood');

  const SoulSearchMode(this.label);
  final String label;
}

class ListeningSituation {
  const ListeningSituation({
    required this.now,
    required this.output,
    required this.powerSaver,
    this.weather,
    this.highland = false,
    this.weatherHint,
  });

  final DateTime now;
  final String output;
  final bool powerSaver;
  final String? weather;
  final bool highland;
  final String? weatherHint;

  String get period => switch (now.hour) {
        >= 5 && < 12 => 'Morning',
        >= 12 && < 17 => 'Afternoon',
        >= 17 && < 22 => 'Evening',
        _ => 'Night',
      };

  bool get rainy =>
      weather?.contains('Rain') == true || weather == 'Thunderstorm';

  String get catalogHint => switch ((period, rainy, highland)) {
        (_, true, _) => 'rainy day acoustic',
        (_, _, true) => weatherHint ?? 'acoustic folk',
        (_, _, _) when weatherHint != null => weatherHint!,
        ('Night', _, _) => 'soft late night',
        ('Morning', _, _) => 'feel good morning',
        (_, _, _) when output == 'Phone speaker' => 'mellow pop',
        (_, _, _) when now.weekday >= DateTime.saturday => 'weekend upbeat',
        _ => 'upbeat pop',
      };

  List<String> get titleHints => switch ((period, rainy, highland)) {
        (_, true, _) => const ['rain', 'acoustic', 'unplugged', 'soft'],
        (_, _, true) => const ['acoustic', 'folk', 'mountain', 'live'],
        (_, _, _) when weatherHint != null => weatherHint!.split(' '),
        ('Night', _, _) => const ['soft', 'acoustic', 'unplugged', 'lofi'],
        ('Morning', _, _) => const ['morning', 'acoustic', 'pop'],
        (_, _, _) when output == 'Phone speaker' => const [
            'acoustic',
            'soft',
            'pop'
          ],
        _ => const ['upbeat', 'dance', 'pop', 'remix'],
      };
}

class ListeningContext extends ChangeNotifier {
  ListeningContext({
    String backendUrl = const String.fromEnvironment(
      'SOULSTREAM_AUTO_MOODS_URL',
      defaultValue: kIsWeb && kDebugMode
          ? 'http://127.0.0.1:8765'
          : (!kIsWeb ? soulBackendUrl : ''),
    ),
    Future<bool> Function()? locationPermissionCheck,
    Future<void> Function(Duration)? retryDelay,
  }) : _backend = _parseBackend(backendUrl),
       _retryDelay = retryDelay ?? ((duration) => Future<void>.delayed(duration)),
       _locationPermissionCheck = locationPermissionCheck ?? _checkLocationPermission {
    ready = _load();
  }

  static final instance = ListeningContext();
  static const _channel = MethodChannel('com.soulstream.app/local_audio');
  static const _enabledKey = 'listening_context_enabled';
  static const _locationKey = 'listening_context_location';
  static const _artistsKey = 'soul_preferred_artists';

  final Uri? _backend;
  final Future<void> Function(Duration) _retryDelay;
  final _geminiActivity = ValueNotifier<GeminiActivity>(
    (recording: false, exchanges: const []),
  );
  ValueListenable<GeminiActivity> get geminiActivity => _geminiActivity;
  Object? _activitySession;
  bool _activityDetails = false;

  void recordGeminiActivity(bool record, {bool includeDiagnostics = true}) {
    _activityDetails = record && includeDiagnostics;
    _activitySession = record ? Object() : null;
    _geminiActivity.value = (recording: record, exchanges: const []);
  }

  @override
  void dispose() {
    _activitySession = null;
    _geminiActivity.dispose();
    super.dispose();
  }

  late final Future<void> ready;
  bool enabled = true;
  bool useLocation = false;
  bool? _locationPreference;
  final Future<bool> Function() _locationPermissionCheck;

  static Future<bool> _checkLocationPermission() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return false;
      final permission = await Geolocator.checkPermission();
      return permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always;
    } catch (_) { return false; }
  }

  Future<void> refreshLocationPermission({bool notify = true}) async {
    final permitted = _locationPreference != false && await _locationPermissionCheck();
    // User can opt out independently of Android location permission.
    final next = permitted && _locationPreference != false;
    if (next == useLocation) return;
    useLocation = next;
    _weather = null;
    _weatherAt = null;
    _rankedInput = null;
    if (notify) notifyListeners();
  }
  List<String> _preferredArtists = const [];
  List<String> get preferredArtists => _preferredArtists;
  bool get hasAiBackend => _backend != null;
  ({String condition, bool highland, String? hint})? _weather;
  DateTime? _weatherAt;
  String? _rankedInput;
  List<int> _rankedIndices = const [];
  DateTime? _rankedAt;
  DateTime? _copyRequestedAt;

  static Uri? _parseBackend(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      return null;
    }
    if (uri.scheme == 'https' ||
        (kDebugMode &&
            uri.scheme == 'http' &&
            const {'localhost', '127.0.0.1', '::1'}.contains(uri.host))) {
      return uri;
    }
    return null;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled = prefs.getBool(_enabledKey) ?? true;
      _locationPreference = prefs.getBool(_locationKey);
      await refreshLocationPermission(notify: false);
      _preferredArtists = List.unmodifiable(
          prefs.getStringList(_artistsKey) ?? const <String>[]);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setPreferredArtists(String input) async {
    await ready;
    final seen = <String>{};
    final artists = input
        .split(RegExp(r'[,\n]'))
        .map((name) => name.trim())
        .where((name) => name.isNotEmpty && seen.add(name.toLowerCase()))
        .take(4)
        .map((name) => String.fromCharCodes(name.runes.take(80)))
        .toList(growable: false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_artistsKey, artists);
    _preferredArtists = List.unmodifiable(artists);
    _rankedInput = null;
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    await ready;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, value);
    enabled = value;
    if (!value) {
      _weather = null;
      _weatherAt = null;
      _rankedInput = null;
      _copyRequestedAt = null;
      RecommendationCopy.instance.clear();
    }
    notifyListeners();
  }

  Future<void> startAutoMoods({required bool withLocation}) async {
    await ready;
    if (!await setUseLocation(withLocation) && useLocation) {
      await setUseLocation(false);
    }
    await setEnabled(true);
  }

  Future<bool> setUseLocation(bool value) async {
    await ready;
    if (value) {
      try {
        if (!await Geolocator.isLocationServiceEnabled()) return false;
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission != LocationPermission.whileInUse &&
            permission != LocationPermission.always) {
          return false;
        }
      } catch (_) {
        return false;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_locationKey, value);
    _locationPreference = value;
    useLocation = value;
    _weather = null;
    _weatherAt = null;
    _rankedInput = null;
    notifyListeners();
    return true;
  }

  Future<Map<String, dynamic>> device() async {
    try {
      return await _channel
              .invokeMapMethod<String, dynamic>('getListeningDevice') ??
          {};
    } catch (_) {
      return {};
    }
  }

  Future<ListeningSituation?> readSituation() async {
    await ready;
    if (!enabled) return null;
    await refreshLocationPermission();
    if (!enabled) return null;
    final now = DateTime.now();
    final deviceInfo = await device();
    if (!enabled) return null;
    final powerSaver = deviceInfo['powerSaver'] == true;
    final recentWeather = _weatherAt != null &&
        now.difference(_weatherAt!) < const Duration(minutes: 20);
    if (useLocation && !powerSaver && !recentWeather) {
      _weatherAt = now;
      final weather = await WeatherService().getListeningWeather();
      if (enabled && useLocation && _weatherAt == now) _weather = weather;
    }
    if (!enabled) return null;
    final weather =
        useLocation && (!powerSaver || recentWeather) ? _weather : null;
    return ListeningSituation(
      now: now,
      output: deviceInfo['output'] as String? ?? 'Unknown',
      powerSaver: powerSaver,
      weather: weather?.condition,
      highland: weather?.highland ?? false,
      weatherHint: weather?.hint,
    );
  }

  Future<String> musicSearchQuery(
    String input, SoulSearchMode mode, Iterable<String> artists,
  ) async {
    final fallback = mode == SoulSearchMode.song ? input : '$input songs';
    final context = await _musicRequestContext(input, mode, artists);
    if (context == null) return fallback;
    final reply = await _requestAi('search', jsonEncode(context));
    final query = reply?['query'];
    return query is String && query.trim().isNotEmpty
        ? _metadata(query, fallback)
        : fallback;
  }

  Future<({String text, String query})?> chatAboutMusic(
    String input, {
    required Iterable<String> artists,
    required Iterable<String> previous,
    String? lastQuery,
  }) async {
    final answer = await chatAboutMusicResult(
      input, artists: artists, previous: previous, lastQuery: lastQuery,
    );
    return answer.success ? (text: answer.text!, query: answer.query!) : null;
  }

  /// Backwards compatible with the deployed API. A conversational reply can
  /// legitimately have an empty query, but last_query must be null or nonempty.
  Future<SoulChatAnswer> chatAboutMusicResult(
    String input, {
    required Iterable<String> artists,
    required Iterable<String> previous,
    String? lastQuery,
    bool Function()? stillRelevant,
  }) async {
    if (input.trim().isEmpty) {
      return const SoulChatAnswer(SoulAiRequestStatus(SoulAiOutcome.invalidInput));
    }
    final context = await _musicRequestContext(input.trim(), SoulSearchMode.mood, artists);
    if (stillRelevant?.call() == false) {
      return const SoulChatAnswer(SoulAiRequestStatus(SoulAiOutcome.cancelled));
    }
    if (context == null) {
      return const SoulChatAnswer(SoulAiRequestStatus(SoulAiOutcome.disabled));
    }
    final history = previous
        .map((text) => _metadata(text, ''))
        .where((text) => text.isNotEmpty)
        .toList();
    final queryContext = _metadata(lastQuery ?? '', '');
    var status = const SoulAiRequestStatus(SoulAiOutcome.disabled);
    final reply = await _requestAi('chat', jsonEncode({
      ...context,
      'previous': history.skip(history.length > 3 ? history.length - 3 : 0).toList(),
      'last_query': queryContext.isEmpty ? null : queryContext,
    }), onStatus: (value) => status = value, stillRelevant: stillRelevant);
    final text = reply?['reply'];
    final query = reply?['query'];
    if (text is! String || text.trim().isEmpty || query is! String) {
      return SoulChatAnswer(status);
    }
    return SoulChatAnswer(
      status,
      text: String.fromCharCodes(text.trim().runes.take(320)),
      query: _metadata(query, ''),
    );
  }

  Future<Map<String, Object?>?> _musicRequestContext(
    String input, SoulSearchMode mode, Iterable<String> artists,
  ) async {
    await ready;
    if (!enabled || !hasAiBackend) return null;
    final situation = await readSituation().timeout(
      const Duration(milliseconds: 800),
      onTimeout: () => null,
    );
    if (!enabled || situation?.powerSaver == true) return null;
    final now = DateTime.now();
    final supportedTime = situation?.period ?? ListeningSituation(
      now: now, output: 'Unknown', powerSaver: false,
    ).period;
    return {
      'kind': mode.name,
      'request': String.fromCharCodes(input.runes.take(240)),
      'time': supportedTime,
      'weather': situation?.weather == null ? null : (situation!.rainy ? 'rain' : 'other'),
      'terrain': situation?.highland == true ? 'highland' : null,
      'artists': [
        for (final artist in artists.where((name) => name.trim().isNotEmpty).take(4))
          _metadata(artist, 'Unknown artist'),
      ],
    };
  }

  Future<bool> songRecognitionAvailable() async {
    final backend = _backend;
    if (backend == null) return false;
    try {
      final client = http.Client();
      try {
        final request = http.Request(
          'GET', backend.replace(path: '/v1/auto-moods/song-recognition'),
        )..followRedirects = false;
        final response = await client.send(request).then(http.Response.fromStream)
            .timeout(const Duration(seconds: 5));
        if (response.statusCode != 200) return false;
        final data = jsonDecode(response.body);
        return data['available'] == true && data['provider'] == 'shazamio';
      } finally {
        client.close();
      }
    } catch (_) {
      return false;
    }
  }

  Future<List<({String title, String artist})>> matchPlayingSong(Uint8List clip) async {
    final backend = _backend;
    if (backend == null) throw StateError('Song recognition is unavailable');
    final client = http.Client();
    try {
      final request = http.Request(
        'POST', backend.replace(path: '/v1/auto-moods/song-recognition'),
      )
        ..followRedirects = false
        ..headers['content-type'] = 'audio/mp4'
        ..bodyBytes = clip;
      final response = await client.send(request).then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 429) {
        throw StateError('Song recognition is busy. Please try again later.');
      }
      if (response.statusCode != 200) {
        throw StateError('Song recognition is unavailable. Please try again.');
      }
      final matches = jsonDecode(utf8.decode(response.bodyBytes))['matches'] as List;
      return [
        for (final match in matches.take(3))
          if (match case {'title': final String title, 'artist': final String artist})
            if (title.trim().isNotEmpty && title.length <= 160 && artist.length <= 160)
              (title: title, artist: artist),
      ];
    } finally {
      client.close();
    }
  }

  Future<YouTubeHomeShelf?> recommend(
    List<YouTubeVideoItem> candidates,
    List<String> favoriteArtists, {
    ListeningSituation? situation,
    Set<String> heardTracks = const {},
    ValueChanged<YouTubeHomeShelf>? onLocal,
  }) async {
    if (candidates.isEmpty) return null;
    final context = situation ?? await readSituation();
    if (!enabled || context == null) return null;
    final seen = <String>{};
    final pool = candidates
        .where((track) => track.videoId.isNotEmpty && seen.add(track.videoId))
        .take(20)
        .toList();
    if (pool.isEmpty) return null;
    final preferred =
        favoriteArtists.map((artist) => artist.toLowerCase()).toSet();
    final hints = context.titleHints;
    int matchScore(YouTubeVideoItem track) {
      final title = track.title.toLowerCase();
      return 2 * hints.where(title.contains).length +
          (preferred.contains(track.channelTitle.toLowerCase()) ? 2 : 0) +
          (heardTracks.contains(track.videoId) ? 0 : 1);
    }

    final localOrder = List<int>.generate(pool.length, (i) => i)
      ..sort((a, b) {
        final order = matchScore(pool[b]).compareTo(matchScore(pool[a]));
        return order == 0 ? a.compareTo(b) : order;
      });

    YouTubeHomeShelf shelf(Iterable<int> order) => YouTubeHomeShelf(
          title: context.rainy
              ? 'Rainy day picks'
              : context.highland
                  ? 'Highland picks'
                  : '${context.period} picks',
          items: order.take(10).map((i) => pool[i]).toList(growable: false),
        );
    final input = jsonEncode({
      'time': context.period,
      'day_of_week': context.now.weekday,
      'weather':
          context.weather == null ? null : (context.rainy ? 'rain' : 'other'),
      'terrain': context.highland ? 'highland' : null,
      'output': context.output,
      'artists': favoriteArtists
          .take(4)
          .map((artist) => _metadata(artist, 'Unknown artist'))
          .toList(),
      'tracks': [
        for (final track in pool)
          {
            'title': _metadata(track.title, 'Untitled'),
            'artist': _metadata(track.channelTitle, 'Unknown artist'),
          },
      ],
    });
    final rankingFreshness = Duration(minutes: _rankedIndices.isEmpty ? 1 : 20);
    if (hasAiBackend &&
        !context.powerSaver &&
        favoriteArtists.isNotEmpty &&
        (_rankedInput != input ||
            _rankedAt == null ||
            context.now.difference(_rankedAt!) >= rankingFreshness)) {
      _rankedInput = input;
      _rankedAt = context.now;
      _rankedIndices = const [];
      onLocal?.call(shelf(localOrder));
      final requestCopy = _copyRequestedAt == null ||
          context.now.difference(_copyRequestedAt!) >=
              const Duration(minutes: 30);
      if (requestCopy) _copyRequestedAt = context.now;
      final reply = await _requestAi('rank', input, requestCopy: requestCopy);
      if (enabled && requestCopy && _copyRequestedAt == context.now) {
        RecommendationCopy.instance
            .updateFromRanking(reply?['copy'], pool, context.now);
      }
      final indices = reply?['indices'];
      if (enabled && _rankedInput == input && indices is List) {
        _rankedIndices = indices
            .whereType<int>()
            .where((i) => i >= 0 && i < pool.length)
            .toList();
      }
    }
    if (!enabled) return null;
    final order = {
      if (_rankedInput == input) ..._rankedIndices,
      ...localOrder,
    };
    return shelf(order);
  }

  static String _metadata(String value, String fallback) {
    final trimmed = value.trim();
    return trimmed.isEmpty
        ? fallback
        : String.fromCharCodes(trimmed.runes.take(160));
  }

  Future<String?> summarizeDiagnostics() async {
    final reply =
        await _requestAi('diagnostics', jsonEncode(Diagnostics.counts));
    final summary = reply?['summary'];
    return summary is String && summary.trim().isNotEmpty ? summary : null;
  }

  static String _publicActivityFields(String action, String body,
      Map<String, dynamic>? reply) {
    if (action != 'search' && action != 'chat') return '{}';
    final request = (jsonDecode(body) as Map<String, dynamic>)['request'];
    final query = reply?['query'];
    return jsonEncode({
      if (request is String) 'request': _metadata(request, ''),
      if (query is String) 'query': _metadata(query, ''),
    });
  }

  // Only explicit chat turns receive an automatic retry. Background ranking,
  // diagnostics and search retain their single-request behavior.
  Future<Map<String, dynamic>?> _requestAi(String action, String body,
      {bool requestCopy = false,
       void Function(SoulAiRequestStatus)? onStatus,
       bool Function()? stillRelevant}) async {
    final backend = _backend;
    if (!enabled || backend == null) {
      onStatus?.call(const SoulAiRequestStatus(SoulAiOutcome.disabled));
      return null;
    }
    final session = _activitySession;
    final startedAt = DateTime.now();
    final canContinue = () => enabled && (stillRelevant?.call() ?? true);
    int? statusCode;
    Map<String, dynamic>? reply;
    Duration? retryAfter;
    var attempts = 0;
    var outcome = SoulAiOutcome.cancelled;
    try {
      for (var attempt = 0; attempt < (action == 'chat' ? 2 : 1); attempt++) {
        if (!canContinue()) {
          outcome = SoulAiOutcome.cancelled;
          break;
        }
        attempts++;
        statusCode = null;
        retryAfter = null;
        reply = null;
        final request = http.Request(
          'POST',
          backend.replace(
            path: '/v1/auto-moods/$action',
            queryParameters: requestCopy ? {'copy': '1'} : null,
          ),
        )
          ..followRedirects = false
          ..headers['content-type'] = 'application/json'
          ..body = body;
        if (session != null && identical(session, _activitySession) && _activityDetails) {
          request.headers['x-soulstream-activity'] = '1';
        }
        final client = http.Client();
        String? delayHeader;
        try {
          final response = await client.send(request).then(http.Response.fromStream)
              .timeout(Duration(seconds: action == 'chat' ? 13 : 7));
          statusCode = response.statusCode;
          delayHeader = response.headers['retry-after'];
          final seconds = int.tryParse(delayHeader?.trim() ?? '');
          if (seconds != null && seconds >= 0) {
            // Cap metadata for display only; a long server cooldown never retries.
            retryAfter = Duration(seconds: seconds.clamp(0, 86400).toInt());
          }
          if (!canContinue()) {
            outcome = SoulAiOutcome.cancelled;
            break;
          }
          if (statusCode == 200) {
            try {
              final parsed = jsonDecode(utf8.decode(response.bodyBytes));
              if (parsed is! Map<String, dynamic>) throw const FormatException();
              if (action == 'chat' &&
                  (parsed['reply'] is! String ||
                      (parsed['reply'] as String).trim().isEmpty ||
                      parsed['query'] is! String)) {
                throw const FormatException();
              }
              reply = parsed;
              outcome = SoulAiOutcome.success;
            } catch (_) {
              outcome = SoulAiOutcome.invalidResponse;
            }
            // A malformed successful response is not a network timeout and
            // should not consume another upstream request.
            return reply;
          }
          outcome = switch (statusCode) {
            400 || 413 || 415 || 422 => SoulAiOutcome.invalidInput,
            429 => SoulAiOutcome.rateLimited,
            408 => SoulAiOutcome.timeout,
            >= 500 => SoulAiOutcome.server,
            _ => SoulAiOutcome.rejected,
          };
        } on TimeoutException {
          outcome = SoulAiOutcome.timeout;
        } catch (_) {
          outcome = SoulAiOutcome.network;
        } finally {
          // Close the previous client before another attempt, especially after
          // an in-flight request timed out.
          client.close();
        }
        final transient = outcome == SoulAiOutcome.timeout ||
            outcome == SoulAiOutcome.network ||
            const {500, 502, 503, 504}.contains(statusCode);
        final shortRateLimit = statusCode == 429 &&
            retryAfter != null && retryAfter! <= const Duration(seconds: 3);
        // Honor Retry-After (including HTTP-date/unknown formats conservatively:
        // never retry early). Do not keep the composer waiting on long limits.
        if (action != 'chat' || attempt != 0 || !canContinue() ||
            !(transient || shortRateLimit) ||
            (delayHeader != null && (retryAfter == null ||
                retryAfter! > const Duration(seconds: 3)))) {
          break;
        }
        final delay = retryAfter != null && retryAfter! > const Duration(milliseconds: 700)
            ? retryAfter! : const Duration(milliseconds: 700);
        await _retryDelay(delay);
      }
      return null;
    } finally {
      final requestStatus = SoulAiRequestStatus(outcome, httpStatus: statusCode,
          attempts: attempts, retryAfter: retryAfter);
      onStatus?.call(requestStatus);
      if (session != null && identical(session, _activitySession)) {
        final prompt = reply?['prompt'];
        final indices = reply?['indices'];
        final summary = reply?['summary'];
        final copy = reply?['copy'];
        final exchange = (
          action: action,
          startedAt: startedAt,
          sent: _activityDetails ? body : _publicActivityFields(action, body, reply),
          prompt: _activityDetails && prompt is String && prompt.isNotEmpty
              ? String.fromCharCodes(prompt.runes.take(16000))
              : null,
          copy: _activityDetails && action == 'rank' && copy is Map && copy.isNotEmpty
              ? String.fromCharCodes(
                  const JsonEncoder.withIndent('  ')
                      .convert(copy)
                      .runes
                      .take(2400),
                )
              : null,
          reply: !_activityDetails
              ? switch (action) {
                  'rank' => indices is List && indices.isNotEmpty ? true : null,
                  'chat' => reply?['reply'] is String &&
                          (reply!['reply'] as String).trim().isNotEmpty ? true : null,
                  'search' => reply?['query'] is String &&
                          (reply!['query'] as String).trim().isNotEmpty ? true : null,
                  _ => null,
                }
              : switch ((action, indices, summary)) {
            ('rank', List values, _) =>
              values.whereType<int>().take(10).toList(),
            ('diagnostics', _, String text) =>
              String.fromCharCodes(text.runes.take(280)),
            ('search', _, _) when reply?['query'] is String => reply!['query'],
            ('chat', _, _) when reply?['reply'] is String => reply!['reply'],
            _ => null,
          },
          statusCode: statusCode,
          requestStatus: requestStatus,
        );
        _geminiActivity.value = (
          recording: true,
          exchanges: [exchange, ..._geminiActivity.value.exchanges.take(9)],
        );
      }
    }
  }
}
