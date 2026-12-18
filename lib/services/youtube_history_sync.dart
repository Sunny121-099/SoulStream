import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'youtube_music_auth.dart';
import 'youtube_public_client.dart';

/// Counts observed playback time, not an absolute playhead position.
class YouTubeListenGate {
  Object? _key;
  Duration? _lastTime;
  Duration? _lastPosition;
  var _heard = Duration.zero;
  bool _reported = false;

  void breakContinuity() {
    _lastTime = null;
    _lastPosition = null;
  }

  void clear() {
    _key = null;
    _heard = Duration.zero;
    _reported = false;
    breakContinuity();
  }

  bool sample({
    required Object key,
    required Duration elapsed,
    required Duration position,
    required double speed,
  }) {
    if (_key != key) {
      clear();
      _key = key;
    }
    if (_reported) return false;
    final priorTime = _lastTime;
    final priorPosition = _lastPosition;
    _lastTime = elapsed;
    _lastPosition = position;
    if (priorTime == null || priorPosition == null || speed <= 0) return false;
    final wall = (elapsed - priorTime).inMilliseconds;
    final audio = (position - priorPosition).inMilliseconds;
    if (wall <= 0 || wall > 2500 || audio <= 0 ||
        (audio - wall * speed).abs() > 400) {
      return false;
    }
    _heard += Duration(milliseconds: math.min(wall, (audio / speed).round()));
    if (_heard < const Duration(seconds: 30)) return false;
    _reported = true;
    return true;
  }
}

enum HistorySyncPhase {
  contacting('Contacting YouTube Music…'),
  rejectedMetadata('YouTube Music rejected the song lookup'),
  missingPlayback('YouTube Music did not return history data for this song'),
  sessionUnavailable('The signed-in session was not available for history sync'),
  accepted('YouTube accepted the request. Check YouTube Music History.'),
  rejected('YouTube did not confirm the history request'),
  network('Could not reach YouTube Music for history sync');

  const HistorySyncPhase(this.label);
  final String label;
}

typedef HistorySyncReport = ({
  int session,
  int consent,
  HistorySyncPhase phase,
  int? statusCode,
});

/// Optional, user-authorized YouTube Music history; never blocks the player.
class YouTubeHistorySync {
  static final latest = ValueNotifier<HistorySyncReport?>(null);
  final _recent = <(int, String), DateTime>{};
  final _random = math.Random.secure();
  static const _characters =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

  static Uri? acceptedPlaybackUri(Object? value) {
    if (value is! String) return null;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https' || uri.port != 443 ||
        uri.userInfo.isNotEmpty || uri.hasFragment ||
        (uri.host != 's.youtube.com' && uri.host != 'music.youtube.com') ||
        uri.path != '/api/stats/playback') {
      return null;
    }
    return uri;
  }

  static HistorySyncPhase phaseForResponse(int statusCode) =>
      statusCode == 204 ? HistorySyncPhase.accepted : HistorySyncPhase.rejected;

  Future<void> submit(String videoId, int session, int consent) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(videoId)) return;
    final auth = YouTubeMusicAuth();
    bool allowed() => auth.historySyncEnabled &&
        auth.sessionRevision == session && auth.historyConsentRevision == consent;
    void show(HistorySyncPhase phase, [int? statusCode]) {
      if (allowed()) {
        latest.value = (session: session, consent: consent,
            phase: phase, statusCode: statusCode);
      }
    }
    if (!allowed()) return;
    final now = DateTime.now();
    _recent.removeWhere((_, timestamp) =>
        now.difference(timestamp) >= const Duration(seconds: 90));
    final key = (session, videoId);
    if (_recent.containsKey(key)) return;
    _recent[key] = now; // Never retry an uncertain history write.
    show(HistorySyncPhase.contacting);
    try {
      final response = await postYouTubeMusic('player', {'videoId': videoId});
      if (!allowed()) return;
      if (response.statusCode != 200) {
        show(HistorySyncPhase.rejectedMetadata, response.statusCode);
        return;
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (data['videoDetails']?['videoId'] != videoId) {
        show(HistorySyncPhase.missingPlayback);
        return;
      }
      final endpoint = acceptedPlaybackUri(
        data['playbackTracking']?['videostatsPlaybackUrl']?['baseUrl'],
      );
      if (endpoint == null) {
        show(HistorySyncPhase.missingPlayback);
        return;
      }
      final cookies = await auth.scopedPlaybackCookies(endpoint.host);
      if (!allowed()) return;
      final scopedId = YouTubeMusicAuth.extractSapisid(cookies);
      if (scopedId == null ||
          scopedId != YouTubeMusicAuth.extractSapisid(auth.cookie)) {
        show(HistorySyncPhase.sessionUnavailable);
        return;
      }
      final request = http.Request('GET', endpoint.replace(queryParameters: {
        ...endpoint.queryParameters,
        'ver': '2',
        'c': 'WEB_REMIX',
        'cpn': List.generate(16, (_) =>
            _characters[_random.nextInt(_characters.length)]).join(),
      }))
        ..followRedirects = false
        ..headers['Cookie'] = cookies;
      final client = http.Client();
      try {
        if (!allowed()) return;
        final reply =
            await client.send(request).timeout(const Duration(seconds: 5));
        await reply.stream.drain<void>().timeout(const Duration(seconds: 5));
        show(phaseForResponse(reply.statusCode), reply.statusCode);
      } finally {
        client.close();
      }
    } on FormatException {
      show(HistorySyncPhase.missingPlayback);
    } catch (_) {
      show(HistorySyncPhase.network);
    }
  }
}
