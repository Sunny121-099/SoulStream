import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/youtube_history_sync.dart';

void main() {
  test('only the documented success status can confirm a history request', () {
    expect(YouTubeHistorySync.phaseForResponse(204), HistorySyncPhase.accepted);
    for (final status in [200, 302, 400, 401, 403, 429, 500]) {
      expect(YouTubeHistorySync.phaseForResponse(status), HistorySyncPhase.rejected);
    }
  });

  test('reports once after 30 seconds of observed playback', () {
    final gate = YouTubeListenGate();
    bool tick(int s) => gate.sample(key: 1, elapsed: Duration(seconds: s),
        position: Duration(seconds: s), speed: 1);
    for (var s = 0; s < 30; s++) {
      expect(tick(s), isFalse);
    }
    expect(tick(30), isTrue);
    expect(tick(31), isFalse);
  });

  test('seeks, pauses and account changes do not add listening time', () {
    final gate = YouTubeListenGate();
    bool tick(Object key, int wall, int position) => gate.sample(
        key: key, elapsed: Duration(seconds: wall),
        position: Duration(seconds: position), speed: 1);
    expect(tick((1, 'song'), 0, 0), isFalse);
    expect(tick((1, 'song'), 1, 150), isFalse);
    for (var s = 2; s <= 28; s++) {
      expect(tick((1, 'song'), s, 149 + s), isFalse);
    }
    gate.breakContinuity();
    expect(tick((1, 'song'), 100, 176), isFalse);
    expect(tick((2, 'song'), 101, 177), isFalse);
    expect(tick((2, 'other'), 102, 0), isFalse);
  });

  test('only exact HTTPS YouTube playback endpoints are accepted', () {
    expect(YouTubeHistorySync.acceptedPlaybackUri(
        'https://s.youtube.com/api/stats/playback?id=1'), isNotNull);
    for (final value in [
      'http://s.youtube.com/api/stats/playback',
      'https://s.youtube.com.example.org/api/stats/playback',
      'https://example.org/api/stats/playback',
      'https://s.youtube.com:8080/api/stats/playback',
      'https://s.youtube.com/api/stats/watchtime',
    ]) {
      expect(YouTubeHistorySync.acceptedPlaybackUri(value), isNull);
    }
  });
}
