import 'dart:async';
import 'dart:ui' show FrameTiming, PlatformDispatcher;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'analytics_consent.dart';
import 'analytics_events.dart';

/// One shared, scoped dispatcher. The prototype has no transport until a
/// reviewed sink is explicitly installed. Never pass a track/query/exception.
class AnalyticsRuntime with WidgetsBindingObserver {
  AnalyticsRuntime._();
  static final instance = AnalyticsRuntime._();

  static const _firstDayKey = 'analytics_first_consented_open_day_v1';
  late final _consent = AnalyticsConsent.instance;
  late AnalyticsEvents _events = AnalyticsEvents(consentGranted: () => enabled);
  bool _initialized = false;
  bool _configured = false;
  bool _foreground = true;
  Stopwatch? _session;
  int _generation = 0;
  Future<void> _transitions = Future<void>.value();
  Timer? _deviceSampleTimer;
  AnalyticsDeviceInfo? _deviceInfo;
  AnalyticsFrameSample? _deviceFrames;
  bool _timingsAttached = false;
  bool _skipFirstTimingBatch = true;
  static const _native = MethodChannel('com.soulstream.app/local_audio');

  bool get enabled => _configured && _consent.enabled;
  bool get active => enabled && _foreground && _session != null;
  int get generation => _generation;

  void initialize() {
    if (_initialized) return;
    _initialized = true;
    final binding = WidgetsBinding.instance;
    final state = binding.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    binding.addObserver(this);
    // Preserve app error semantics and the existing diagnostic handler. Only
    // typed counts are collected, never the exceptions or stacks themselves.
    final previousFlutterHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      if (active) _events.appError(AnalyticsErrorKind.framework);
      previousFlutterHandler?.call(details);
    };
    final previousPlatformHandler = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      if (active) _events.appError(AnalyticsErrorKind.uncaughtPlatform);
      return previousPlatformHandler?.call(error, stack) ?? false;
    };
    _consent.addListener(_onConsentChange);
    unawaited(_consent.ready.then((_) => _onConsentChange()).catchError((Object _) {}));
  }

  /// Installing only changes the local endpoint; the sink must independently
  /// enforce consent and not retain a queue on revoke.
  void installSink(AnalyticsEventSink sink) {
    _reset();
    _configured = sink is! NoopAnalyticsEventSink;
    _events = AnalyticsEvents(consentGranted: () => enabled, sink: sink);
    if (_initialized) _onConsentChange();
  }

  void _reset() {
    _stopDeviceSample();
    _generation++;
    _session = null;
    _events.reset();
  }

  void _onConsentChange() {
    if (!enabled) _reset();
    final shouldClear = _consent.loaded && _consent.decision != true;
    _schedule(refresh: true, clear: shouldClear);
  }

  void _schedule({required bool refresh, bool clear = false}) {
    _transitions = _transitions.then((_) async {
      try {
        if (clear) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove(_firstDayKey);
        }
        if (refresh && enabled && _foreground && _session == null) {
          await _beginSession();
        }
      } catch (_) {
        // Analytics storage must not influence playback or UI state.
      }
    });
  }

  Future<void> _beginSession() async {
    final generation = _generation;
    final prefs = await SharedPreferences.getInstance();
    if (generation != _generation || !enabled || !_foreground || _session != null) return;
    final today = DateTime.now().toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
    final firstDay = prefs.getInt(_firstDayKey);
    final first = firstDay == null;
    if (first && !await prefs.setInt(_firstDayKey, today)) return;
    if (generation != _generation || !enabled || !_foreground || _session != null) return;
    _session = Stopwatch()..start();
    _events.sessionStart(firstConsentedOpen: first,
        daysSinceFirstConsentedOpen: firstDay == null ? 0 : today - firstDay);
    unawaited(_beginDeviceSample(generation));
  }

  Future<void> _beginDeviceSample(int generation) async {
    if (!active || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      // Dedicated method reads only model, manufacturer, SDK and version on
      // demand. There is no analytics native query before consent.
      final info = await _native.invokeMapMethod<String, Object?>('getAnalyticsDeviceProfile');
      if (info == null || !active || generation != _generation) return;
      final brand = info['manufacturer'];
      final model = info['model'];
      final sdk = info['sdk'];
      final version = info['version'];
      final build = info['build'];
      final versionString = version is String
          ? (build is int && !version.contains('+') ? '$version+$build' : version)
          : '';
      _deviceInfo = AnalyticsDeviceInfo.platform(
        brand: analyticsDeviceBrand(brand is String ? brand : null),
        modelNumber: model is String ? model : '',
        androidSdk: sdk is int ? sdk : -1,
        appVersion: versionString,
      );
      _events.setSessionDevice(_deviceInfo!);
      _deviceFrames = AnalyticsFrameSample();
      _skipFirstTimingBatch = true;
      SchedulerBinding.instance.addTimingsCallback(_onFrameTimings);
      _timingsAttached = true;
      _deviceSampleTimer = Timer(const Duration(seconds: 5),
          () => _stopDeviceSample(report: true));
    } catch (_) {
      // Missing platform support must not be reported as a fake device/metric.
      if (generation == _generation) _stopDeviceSample();
    }
  }

  void _onFrameTimings(List<FrameTiming> timings) {
    if (!active) {
      _stopDeviceSample();
      return;
    }
    // The platform may batch timings collected before registration. Drop
    // its first batch rather than attributing pre-consent frames.
    if (_skipFirstTimingBatch) {
      _skipFirstTimingBatch = false;
      return;
    }
    final sample = _deviceFrames;
    if (sample == null) return;
    for (final timing in timings) {
      sample.add(timing.totalSpan);
      if (sample.full) break;
    }
    if (sample.full) _stopDeviceSample(report: true);
  }

  void _stopDeviceSample({bool report = false}) {
    _deviceSampleTimer?.cancel();
    _deviceSampleTimer = null;
    if (_timingsAttached) {
      SchedulerBinding.instance.removeTimingsCallback(_onFrameTimings);
      _timingsAttached = false;
    }
    final info = _deviceInfo;
    final sample = _deviceFrames;
    _deviceInfo = null;
    _deviceFrames = null;
    if (report && enabled && info != null) {
      _events.deviceHealth(info, slowFramePercent: sample?.slowFramePercent);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      _schedule(refresh: true);
    } else if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      _stopDeviceSample(report: true);
      final session = _session;
      if (session != null) {
        _session = null;
        _generation++;
        _events.sessionEnd(session.elapsed);
      }
    }
  }

  AnalyticsMeasurement? start(AnalyticsOperation operation) =>
      active ? AnalyticsMeasurement._(this, operation, generation, false) : null;
  AnalyticsMeasurement? bufferStart() =>
      active ? AnalyticsMeasurement._(this, AnalyticsOperation.playback, generation, true) : null;

  void feature(AnalyticsFeature feature, AnalyticsAction action, {AnalyticsFailure? failure}) {
    if (active) _events.feature(feature, action, failure: failure);
  }
  void selectedTrack(AnalyticsPlaybackOrigin origin) {
    if (active) _events.selectedTrack(origin);
  }
  void recommendation(AnalyticsRecommendationAction action) {
    if (active) _events.recommendation(action);
  }
  void crash({required bool fatal}) {
    if (active) _events.appError(fatal ? AnalyticsErrorKind.uncaughtPlatform : AnalyticsErrorKind.framework);
  }
  void performance(AnalyticsDeviceInfo device, {required Duration startup, required int missedFramePercent}) {
    if (active) _events.performance(device, startup: startup, missedFramePercent: missedFramePercent);
  }
}

/// An opaque stopwatch carrying no media, query, or user context. Exactly one
/// successful finish can emit; results from a previous consent/session drop.
class AnalyticsMeasurement {
  AnalyticsMeasurement._(this._runtime, this._operation, this._generation, this._buffer);
  final AnalyticsRuntime _runtime;
  final AnalyticsOperation _operation;
  final int _generation;
  final bool _buffer;
  final _timer = Stopwatch()..start();
  bool _finished = false;

  void finish({required bool success, AnalyticsFailure? failure}) {
    if (_finished) return;
    _finished = true;
    _timer.stop();
    if (!_runtime.active || _runtime.generation != _generation) return;
    if (_buffer) {
      _runtime._events.bufferEpisode(_timer.elapsed, recovered: success);
    } else {
      _runtime._events.operation(_operation, _timer.elapsed, success: success, failure: failure);
    }
  }

  void cancel() {
    if (_finished) return;
    _finished = true;
    _timer.stop();
  }
}
