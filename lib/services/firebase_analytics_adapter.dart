import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'analytics_consent.dart';
import 'analytics_events.dart';
import 'analytics_transport_config.dart';

/// Injectable interface for deterministic tests: no Firebase SDK calls are
/// needed until an explicit, persisted opt-in has been established.
abstract interface class AnalyticsBackend {
  Future<void> collectionEnabled(bool enabled);
  Future<void> analyticsConsent(bool granted);
  Future<void> resetLocalData();
  Future<void> log(String name, Map<String, Object> fields);
}

class _FlutterFireBackend implements AnalyticsBackend {
  _FlutterFireBackend(this._sdk);
  final FirebaseAnalytics _sdk;

  static Future<AnalyticsBackend> connect() async {
    if (!AnalyticsTransportConfig.available) {
      throw StateError('Analytics transport has no verified configuration');
    }
    final build = await const MethodChannel('com.soulstream.app/local_audio')
        .invokeMapMethod<String, Object?>('getAppBuild');
    if (!AnalyticsTransportConfig.acceptsPackage(build?['package'] as String?,
        official: AnalyticsTransportConfig.officialRequested)) {
      throw StateError('Analytics is restricted to its configured package');
    }
    // No generated Google resources / FirebaseInitProvider: the default app is
    // explicitly created here, only after local consent.
    if (!Firebase.apps.any((app) => app.name == '[DEFAULT]')) {
      await Firebase.initializeApp(options: const FirebaseOptions(
        apiKey: AnalyticsTransportConfig.apiKey,
        appId: AnalyticsTransportConfig.appId,
        messagingSenderId: AnalyticsTransportConfig.messagingSenderId,
        projectId: AnalyticsTransportConfig.projectId,
      ));
    }
    final installed = Firebase.app().options;
    if (installed.appId != AnalyticsTransportConfig.appId ||
        installed.projectId != AnalyticsTransportConfig.projectId ||
        installed.apiKey != AnalyticsTransportConfig.apiKey ||
        installed.messagingSenderId != AnalyticsTransportConfig.messagingSenderId) {
      throw StateError('Unexpected Firebase configuration');
    }
    return _FlutterFireBackend(FirebaseAnalytics.instance);
  }

  @override
  Future<void> collectionEnabled(bool enabled) =>
      _sdk.setAnalyticsCollectionEnabled(enabled);

  @override
  Future<void> analyticsConsent(bool granted) => _sdk.setConsent(
      analyticsStorageConsentGranted: granted,
      adStorageConsentGranted: false,
      adUserDataConsentGranted: false,
      adPersonalizationSignalsConsentGranted: false);

  @override
  Future<void> resetLocalData() => _sdk.resetAnalyticsData();

  @override
  Future<void> log(String name, Map<String, Object> fields) =>
      _sdk.logEvent(name: name, parameters: fields);
}

/// Serializes native enable/disable operations and checks the gate again at
/// every await. App events dropped while initializing are never buffered.
class FirebaseAnalyticsAdapter implements AnalyticsEventSink {
  FirebaseAnalyticsAdapter({
    required this.consent,
    required Future<AnalyticsBackend> Function() connect,
    required this.installSink,
    this.onStatus,
  }) : _connect = connect;

  factory FirebaseAnalyticsAdapter.configured({
    required AnalyticsConsent consent,
    required void Function(AnalyticsEventSink) installSink,
  }) => FirebaseAnalyticsAdapter(
    consent: consent,
    connect: _FlutterFireBackend.connect,
    installSink: installSink,
    onStatus: (message) => status.value = message,
  );

  static final status = ValueNotifier<String?>(null);
  final AnalyticsConsent consent;
  final Future<AnalyticsBackend> Function() _connect;
  final void Function(AnalyticsEventSink) installSink;
  final void Function(String?)? onStatus;

  AnalyticsBackend? _backend;
  Future<void> _tail = Future.value();
  int _revision = 0;
  bool _active = false;
  bool _started = false;

  bool get active => _active && consent.enabled;

  void start() {
    if (_started) return;
    _started = true;
    consent.addListener(_changed);
    // Listen immediately; no playback startup await.
    if (consent.loaded) _changed();
  }

  Future<void> settleForTesting() => _tail;

  void _changed() {
    if (!_started) return;
    if (!consent.enabled && _active) {
      _active = false;
      installSink(const NoopAnalyticsEventSink());
    }
    final revision = ++_revision;
    _tail = _tail.then((_) => _reconcile(revision));
  }

  bool _current(int revision) =>
      _started && revision == _revision && consent.enabled;

  Future<void> _reconcile(int revision) async {
    if (!_started || revision != _revision) return;
    if (!consent.enabled) {
      if (_backend case final backend?) await _deny(backend);
      return;
    }
    if (_active) return;
    try {
      final backend = _backend ??= await _connect();
      if (!_current(revision)) {
        await _deny(backend);
        return;
      }
      // Ads are never granted. Enable measurement only after all safeguards.
      await backend.collectionEnabled(false);
      if (!_current(revision)) {
        await _deny(backend);
        return;
      }
      await backend.analyticsConsent(true);
      if (!_current(revision)) {
        await _deny(backend);
        return;
      }
      await backend.collectionEnabled(true);
      if (!_current(revision)) {
        await _deny(backend);
        return;
      }
      _active = true;
      onStatus?.call(null);
      installSink(this);
    } catch (_) {
      _active = false;
      installSink(const NoopAnalyticsEventSink());
      var stopped = true;
      if (_backend case final backend?) stopped = await _deny(backend);
      // No SDK errors or configuration data in logs.
      onStatus?.call(stopped
          ? 'Analytics connection unavailable. No app statistics will be submitted.'
          : 'Could not confirm that the analytics SDK stopped. App statistics are off; retry resetting the choice.');
    }
  }

  Future<bool> _deny(AnalyticsBackend backend) async {
    _active = false;
    var ok = true;
    for (final operation in <Future<void> Function()>[
      () => backend.collectionEnabled(false),
      () => backend.analyticsConsent(false),
      backend.resetLocalData,
      () => backend.collectionEnabled(false),
    ]) {
      try {
        await operation();
      } catch (_) {
        ok = false;
      }
    }
    onStatus?.call(ok ? null :
        'Could not confirm that the analytics SDK stopped. App statistics are off; retry resetting the choice.');
    return ok;
  }

  @override
  Future<void> emit(AnalyticsEvent event) async {
    if (!active) return;
    final backend = _backend;
    if (backend == null || !consent.enabled) return;
    try {
      // AnalyticsEvent's private constructor limits names and parameters to the
      // local allowlist; no arbitrary metadata or user ID is supplied here.
      await backend.log(event.name, event.fields);
    } catch (_) {
      // Best effort only. Never interrupt or retry the user action.
    }
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    _revision++;
    _active = false;
    consent.removeListener(_changed);
    installSink(const NoopAnalyticsEventSink());
    await _tail;
    if (_backend case final backend?) await _deny(backend);
  }
}
