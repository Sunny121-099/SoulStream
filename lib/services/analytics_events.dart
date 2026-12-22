import 'dart:async';

/// A deliberately small schema: callers cannot supply free-form event names,
/// attributes, exception messages, track identifiers or search text.
enum AnalyticsFeature { home, quickPicks, weather, search, player, queue, recommendations, downloads, lyrics, settings, discovery, library, playlist, soulmate }
enum AnalyticsAction { open, use, success, error }
enum AnalyticsOperation { playback, search, download }
enum AnalyticsFailure { unavailable, timeout, offline, storage, unknown }
enum AnalyticsPlaybackOrigin { home, search, playlist, album, artist, mix, autoplay, downloads, radio, manual, other }
enum AnalyticsRecommendationAction { started, completed, earlySkip, liked, manualSearch }
enum AnalyticsDeviceBrand { samsung, google, xiaomi, motorola, oneplus, oppo, vivo, realme, nothing, other }
enum AnalyticsErrorKind { framework, uncaughtPlatform }

/// Map only well-known manufacturer labels, not user-defined device names.
AnalyticsDeviceBrand analyticsDeviceBrand(String? manufacturer) {
  if (manufacturer == null || manufacturer.length > 30) return AnalyticsDeviceBrand.other;
  return switch (manufacturer.trim().toLowerCase()) {
    'samsung' => AnalyticsDeviceBrand.samsung,
    'google' => AnalyticsDeviceBrand.google,
    'xiaomi' || 'redmi' || 'poco' => AnalyticsDeviceBrand.xiaomi,
    'motorola' || 'motorola mobility' => AnalyticsDeviceBrand.motorola,
    'oneplus' => AnalyticsDeviceBrand.oneplus,
    'oppo' => AnalyticsDeviceBrand.oppo,
    'vivo' => AnalyticsDeviceBrand.vivo,
    'realme' => AnalyticsDeviceBrand.realme,
    'nothing' => AnalyticsDeviceBrand.nothing,
    _ => AnalyticsDeviceBrand.other,
  };
}

/// This measures observed frame spans, not display refresh-rate misses. Only a
/// bounded count is retained, never individual timing records.
class AnalyticsFrameSample {
  static const maxFrames = 60;
  static const minFrames = 10;
  int _total = 0;
  int _slow = 0;
  bool get full => _total >= maxFrames;
  void add(Duration totalSpan) {
    if (full || totalSpan.isNegative) return;
    _total++;
    if (totalSpan > const Duration(milliseconds: 50)) _slow++;
  }
  int? get slowFramePercent => _total < minFrames ? null : (_slow * 100 / _total).round();
}


/// Known model identifiers, not serial numbers, IMEIs or user-editable names.
/// Unknown models stay 'other' until reviewed and added to this catalog.
const _knownModels = <String, AnalyticsDeviceBrand>{
  'SM-A325F': AnalyticsDeviceBrand.samsung,
  'SM-A325M': AnalyticsDeviceBrand.samsung,
  'SM-A325N': AnalyticsDeviceBrand.samsung,
  'SM-A326B': AnalyticsDeviceBrand.samsung,
  'SM-A326U': AnalyticsDeviceBrand.samsung,
  'SM-A326U1': AnalyticsDeviceBrand.samsung,
  'SM-A326W': AnalyticsDeviceBrand.samsung,
  'SM-A525F': AnalyticsDeviceBrand.samsung,
  'SM-A526B': AnalyticsDeviceBrand.samsung,
  'PIXEL 6': AnalyticsDeviceBrand.google,
  'PIXEL 6A': AnalyticsDeviceBrand.google,
  'PIXEL 7': AnalyticsDeviceBrand.google,
  'PIXEL 7A': AnalyticsDeviceBrand.google,
  'PIXEL 8': AnalyticsDeviceBrand.google,
  'PIXEL 8A': AnalyticsDeviceBrand.google,
  'PIXEL 9': AnalyticsDeviceBrand.google,
};

class AnalyticsDeviceInfo {
  final AnalyticsDeviceBrand brand;
  final String model;
  final int? androidSdk;
  final String appVersion;

  const AnalyticsDeviceInfo._(this.brand, this.model, this.androidSdk, this.appVersion);

  /// Supply only OS manufacturer/model fields, never a user-chosen device name.
  factory AnalyticsDeviceInfo.platform({
    required AnalyticsDeviceBrand brand,
    required String modelNumber,
    required int androidSdk,
    required String appVersion,
  }) {
    final model = modelNumber.length <= 24 ? modelNumber.trim().toUpperCase() : '';
    final version = appVersion.length <= 24 &&
        RegExp(r'^\d{1,3}\.\d{1,3}\.\d{1,5}(\+\d{1,8})?$').hasMatch(appVersion)
        ? appVersion
        : 'unknown';
    return AnalyticsDeviceInfo._(
      brand,
      _knownModels[model] == brand ? model : 'other',
      androidSdk >= 16 && androidSdk <= 99 ? androidSdk : null,
      version,
    );
  }

  Map<String, Object> get _fields => {
    'brand': brand.name,
    'model': model,
    if (androidSdk != null) 'android_sdk': androidSdk!,
    'app_version': appVersion,
  };
}

/// Immutable event with no public construction from arbitrary maps.
class AnalyticsEvent {
  final String name;
  final Map<String, Object> fields;
  AnalyticsEvent._(this.name, Map<String, Object> fields)
      : fields = Map.unmodifiable(fields);
}

abstract interface class AnalyticsEventSink {
  Future<void> emit(AnalyticsEvent event);
}

/// Until an explicitly configured integration exists, events are not sent or stored.
class NoopAnalyticsEventSink implements AnalyticsEventSink {
  const NoopAnalyticsEventSink();
  @override
  Future<void> emit(AnalyticsEvent event) async {}
}

class AnalyticsEvents {
  AnalyticsEvents({
    required bool Function() consentGranted,
    AnalyticsEventSink sink = const NoopAnalyticsEventSink(),
  }) : _consentGranted = consentGranted,
       _sink = sink;

  final bool Function() _consentGranted;
  final AnalyticsEventSink _sink;
  final _recommendationCounts = <AnalyticsRecommendationAction, int>{};
  final _appErrorCounts = <AnalyticsErrorKind, int>{};
  bool _sessionActive = false;
  bool _firstOpenSeen = false;
  int _generation = 0;
  int _queued = 0;
  static const _maxQueued = 32;

  bool get _enabled {
    try {
      return _sink is! NoopAnalyticsEventSink && _consentGranted();
    } catch (_) {
      return false;
    }
  }

  /// The host calls this on revoke/reset. Queued emissions from the old
  /// consent generation cannot dispatch even if consent is enabled again.
  void reset() {
    _generation++;
    _recommendationCounts.clear();
    _appErrorCounts.clear();
    _sessionActive = false;
    _firstOpenSeen = false;
    _queued = 0;
  }

  void _record(String name, Map<String, Object> fields) {
    if (!_enabled || _sink is NoopAnalyticsEventSink || _queued >= _maxQueued) return;
    final generation = _generation;
    final event = AnalyticsEvent._(name, fields);
    _queued++;
    // Deferred dispatch: callers never await diagnostics on the playback path.
    unawaited(Future<void>(() async {
      if (generation != _generation) return;
      try {
        if (!_enabled) {
          reset();
          return;
        }
        await _sink.emit(event);
      } catch (_) {
        // Telemetry must never block playback or surface raw SDK errors.
      } finally {
        if (generation == _generation && _queued > 0) _queued--;
      }
    }));
  }

  /// Local retention can supply days since the first consented open. No
  /// timestamp, account, installation or session ID is passed to the sink.
  void sessionStart({required bool firstConsentedOpen, required int daysSinceFirstConsentedOpen}) {
    if (!_enabled || _sessionActive) return;
    _sessionActive = true;
    if (firstConsentedOpen && !_firstOpenSeen) {
      _firstOpenSeen = true;
      _record('first_consented_open', const {});
    }
    _record('active_session', {'retention_day_bucket': _retentionBucket(daysSinceFirstConsentedOpen)});
  }

  void sessionEnd(Duration elapsed) {
    if (!_enabled || !_sessionActive) return;
    _sessionActive = false;
    _record('session_end', {'duration_bucket': _sessionBucket(elapsed)});
    flushRecommendationSummary();
    _flushAppErrors();
  }

  /// No device serial or raw frame timings.
  void performance(AnalyticsDeviceInfo device, {required Duration startup, required int missedFramePercent}) {
    if (!_enabled) return;
    final frames = missedFramePercent < 0 ? 'unknown'
        : missedFramePercent < 5 ? 'under_5'
        : missedFramePercent < 15 ? '5_14'
        : missedFramePercent < 30 ? '15_29'
        : '30_plus';
    _record('device_performance', {
      ...device._fields,
      'startup_bucket': _latencyBucket(startup),
      'missed_frame_bucket': frames,
    });
  }

  /// Optional aggregate frame metric only when a real sample exists. No
  /// invented startup time, display refresh rate, or zero for missing data.
  void deviceHealth(AnalyticsDeviceInfo device, {int? slowFramePercent}) {
    final percent = slowFramePercent;
    _record('device_health', {
      ...device._fields,
      if (percent != null && percent >= 0 && percent <= 100)
        'slow_frame_bucket': percent < 5 ? 'under_5'
            : percent < 15 ? '5_14' : percent < 30 ? '15_29' : '30_plus',
    });
  }

  /// Count framework and uncaught platform errors locally; this never accepts
  /// the error object, stack, class name, or raw log. Fatal exit may prevent
  /// an end-of-session flush, so this is not a fatal crash delivery service.
  void appError(AnalyticsErrorKind kind) {
    if (!_enabled || !_sessionActive) return;
    final count = _appErrorCounts[kind] ?? 0;
    if (count < 20) _appErrorCounts[kind] = count + 1;
  }

  void _flushAppErrors() {
    if (!_enabled || _appErrorCounts.isEmpty) {
      _appErrorCounts.clear();
      return;
    }
    final fields = <String, Object>{
      for (final kind in AnalyticsErrorKind.values)
        kind.name: _countBucket(_appErrorCounts[kind] ?? 0),
    };
    _appErrorCounts.clear();
    _record('app_error_summary', fields);
  }

  void feature(AnalyticsFeature feature, AnalyticsAction action, {AnalyticsFailure? failure}) {
    _record('feature_activity', {
      'feature': feature.name,
      'action': action.name,
      if (action == AnalyticsAction.error && failure != null) 'failure': failure.name,
    });
  }

  void operation(AnalyticsOperation operation, Duration elapsed, {required bool success, AnalyticsFailure? failure}) {
    _record('operation_timing', {
      'operation': operation.name,
      'latency_bucket': _latencyBucket(elapsed),
      'outcome': success ? 'success' : 'error',
      if (!success && failure != null) 'failure': failure.name,
    });
  }

  void selectedTrack(AnalyticsPlaybackOrigin origin) {
    _record('playback_origin', {'origin': origin.name});
  }

  void bufferEpisode(Duration elapsed, {required bool recovered}) {
    _record('buffer_episode', {
      'duration_bucket': _latencyBucket(elapsed),
      'outcome': recovered ? 'recovered' : 'interrupted',
    });
  }

  /// Increment only the selected coarse signal. No event per song or query;
  /// flush once per session, without chronology, IDs or exact counts.
  void recommendation(AnalyticsRecommendationAction action) {
    if (!_enabled || !_sessionActive) return;
    final count = _recommendationCounts[action] ?? 0;
    if (count < 20) _recommendationCounts[action] = count + 1;
  }

  void flushRecommendationSummary() {
    if (!_enabled) {
      _recommendationCounts.clear();
      return;
    }
    if (_recommendationCounts.isEmpty) return;
    final fields = <String, Object>{
      for (final action in AnalyticsRecommendationAction.values)
        action.name: _countBucket(_recommendationCounts[action] ?? 0),
    };
    _recommendationCounts.clear();
    _record('recommendation_summary', fields);
  }

  /// Fatal/nonfatal and coarse reason only. Never pass stack traces or logs.
  void crash({required bool fatal, AnalyticsFailure failure = AnalyticsFailure.unknown}) {
    _record('crash_summary', {'fatal': fatal ? 'yes' : 'no', 'failure': failure.name});
  }

  static String _countBucket(int count) => count <= 0 ? '0'
      : count == 1 ? '1' : count <= 3 ? '2_3' : count <= 9 ? '4_9' : '10_plus';
  static String _retentionBucket(int days) => days < 0 ? 'unknown'
      : days == 0 ? 'day_0' : days == 1 ? 'day_1'
      : days <= 6 ? 'day_2_6' : days == 7 ? 'day_7'
      : days <= 29 ? 'day_8_29' : 'day_30_plus';
  static String _sessionBucket(Duration duration) => duration.isNegative ? 'unknown'
      : duration.inSeconds < 30 ? 'under_30s'
      : duration.inMinutes < 2 ? '30s_2m'
      : duration.inMinutes < 10 ? '2_10m'
      : duration.inMinutes < 30 ? '10_30m' : '30m_plus';
  static String _latencyBucket(Duration duration) => duration.isNegative ? 'unknown'
      : duration.inMilliseconds < 250 ? 'under_250ms'
      : duration.inMilliseconds < 1000 ? '250ms_1s'
      : duration.inSeconds < 3 ? '1_3s'
      : duration.inSeconds < 10 ? '3_10s' : '10s_plus';
}
