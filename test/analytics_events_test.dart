import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/analytics_events.dart';

class FakeAnalyticsSink implements AnalyticsEventSink {
  final events = <AnalyticsEvent>[];
  @override
  Future<void> emit(AnalyticsEvent event) async => events.add(event);
}

Future<void> dispatch() => Future<void>.delayed(Duration.zero);

void main() {
  test('no opt-in means neither events nor recommendation counts', () async {
    final sink = FakeAnalyticsSink();
    var allowed = false;
    final analytics = AnalyticsEvents(consentGranted: () => allowed, sink: sink);
    analytics.sessionStart(firstConsentedOpen: true, daysSinceFirstConsentedOpen: 0);
    analytics.recommendation(AnalyticsRecommendationAction.liked);
    analytics.operation(AnalyticsOperation.search, const Duration(seconds: 3), success: true);
    analytics.crash(fatal: true);
    await dispatch();
    expect(sink.events, isEmpty);
    allowed = true;
    analytics.sessionStart(firstConsentedOpen: true, daysSinceFirstConsentedOpen: 0);
    analytics.sessionEnd(const Duration(minutes: 1));
    await dispatch();
    expect(sink.events.map((event) => event.name),
        ['first_consented_open', 'active_session', 'session_end']);
  });

  test('only fixed schema and bucketed values leave the core', () async {
    final sink = FakeAnalyticsSink();
    final analytics = AnalyticsEvents(consentGranted: () => true, sink: sink);
    analytics.sessionStart(firstConsentedOpen: true, daysSinceFirstConsentedOpen: 0);
    analytics.recommendation(AnalyticsRecommendationAction.completed);
    analytics.recommendation(AnalyticsRecommendationAction.earlySkip);
    analytics.recommendation(AnalyticsRecommendationAction.earlySkip);
    analytics.recommendation(AnalyticsRecommendationAction.manualSearch);
    analytics.feature(AnalyticsFeature.downloads, AnalyticsAction.error,
        failure: AnalyticsFailure.timeout);
    analytics.operation(AnalyticsOperation.playback, const Duration(milliseconds: 860), success: true);
    analytics.performance(AnalyticsDeviceInfo.platform(
      brand: AnalyticsDeviceBrand.samsung,
      modelNumber: 'SM-A325F', androidSdk: 33, appVersion: '1.0.305+30305'),
      startup: const Duration(milliseconds: 860), missedFramePercent: 9);
    analytics.crash(fatal: false, failure: AnalyticsFailure.unknown);
    analytics.sessionEnd(const Duration(minutes: 1));
    expect(sink.events, isEmpty, reason: 'engine never awaits sink in caller');
    await dispatch();
    final byName = {for (final event in sink.events) event.name: event.fields};
    expect(byName['recommendation_summary'], {
      'started': '0', 'completed': '1', 'earlySkip': '2_3', 'liked': '0', 'manualSearch': '1',
    });
    expect(byName['operation_timing'], {
      'operation': 'playback', 'latency_bucket': '250ms_1s', 'outcome': 'success',
    });
    expect(byName['device_performance'], {
      'brand': 'samsung', 'model': 'SM-A325F', 'model_family': 'Galaxy A32', 'android_sdk': 33,
      'app_version': '1.0.305+30305', 'startup_bucket': '250ms_1s',
      'missed_frame_bucket': '5_14',
    });
    expect(byName['feature_activity'], {
      'feature': 'downloads', 'action': 'error', 'failure': 'timeout',
    });
    expect(byName['crash_summary'], {'fatal': 'no', 'failure': 'unknown'});
    expect(byName['active_session'], {'retention_day_bucket': 'day_0'});
    expect(byName['session_end'], {'duration_bucket': '30s_2m'});
    expect(() => sink.events.first.fields['raw'] = 'test', throwsUnsupportedError);
  });

  test('device health omits unmeasured metrics and allows only coarse models', () async {
    final sink = FakeAnalyticsSink();
    final analytics = AnalyticsEvents(consentGranted: () => true, sink: sink);
    final sample = AnalyticsFrameSample();
    for (var i = 0; i < 9; i++) {
      sample.add(const Duration(milliseconds: 16));
    }
    expect(sample.slowFramePercent, isNull);
    final device = AnalyticsDeviceInfo.platform(
      brand: analyticsDeviceBrand('Samsung'),
      modelNumber: 'SM-A325F', androidSdk: 33, appVersion: '1.0.305+30305');
    analytics.deviceHealth(device, slowFramePercent: sample.slowFramePercent);
    sample.add(const Duration(milliseconds: 51));
    expect(sample.slowFramePercent, 10);
    analytics.deviceHealth(device, slowFramePercent: sample.slowFramePercent);
    await dispatch();
    expect(sink.events.first.fields, {
      'brand': 'samsung', 'model': 'SM-A325F', 'model_family': 'Galaxy A32', 'android_sdk': 33,
      'app_version': '1.0.305+30305',
    });
    expect(sink.events.last.fields['slow_frame_bucket'], '5_14');
    expect(sink.events.last.fields.containsKey('startup_bucket'), isFalse);
    expect(analyticsDeviceBrand('person@example.com'), AnalyticsDeviceBrand.other);
  });

  test('error counters aggregate once per session, not raw logs', () async {
    final sink = FakeAnalyticsSink();
    final analytics = AnalyticsEvents(consentGranted: () => true, sink: sink);
    analytics.appError(AnalyticsErrorKind.framework);
    analytics.sessionStart(firstConsentedOpen: false, daysSinceFirstConsentedOpen: 1);
    analytics.appError(AnalyticsErrorKind.framework);
    analytics.appError(AnalyticsErrorKind.framework);
    analytics.appError(AnalyticsErrorKind.uncaughtPlatform);
    await dispatch();
    expect(sink.events.where((event) => event.name == 'app_error_summary'), isEmpty);
    analytics.sessionEnd(Duration.zero);
    await dispatch();
    expect(sink.events.last.fields, {'framework': '2_3', 'uncaughtPlatform': '1'});
    expect(sink.events.last.name, 'app_error_summary');
  });

  test('unknown model and invalid version are not leaked', () async {
    final sink = FakeAnalyticsSink();
    final analytics = AnalyticsEvents(consentGranted: () => true, sink: sink);
    analytics.performance(AnalyticsDeviceInfo.platform(
      brand: AnalyticsDeviceBrand.samsung, modelNumber: '123456789012345',
      androidSdk: -1, appVersion: 'user@example.com'),
      startup: Duration.zero, missedFramePercent: -1);
    await dispatch();
    expect(sink.events.single.fields, {
      'brand': 'samsung', 'model': 'other', 'model_family': 'other', 'app_version': 'unknown',
      'startup_bucket': 'under_250ms', 'missed_frame_bucket': 'unknown',
    });
  });

  test('revoke and rapid re-opt-in discard queued and aggregate data', () async {
    final sink = FakeAnalyticsSink();
    var allowed = true;
    final analytics = AnalyticsEvents(consentGranted: () => allowed, sink: sink);
    analytics.sessionStart(firstConsentedOpen: true, daysSinceFirstConsentedOpen: 0);
    analytics.recommendation(AnalyticsRecommendationAction.liked);
    allowed = false;
    analytics.reset();
    allowed = true;
    analytics.sessionStart(firstConsentedOpen: false, daysSinceFirstConsentedOpen: 7);
    analytics.sessionEnd(Duration.zero);
    await dispatch();
    expect(sink.events.map((e) => e.name), ['active_session', 'session_end']);
    expect(sink.events.first.fields['retention_day_bucket'], 'day_7');
  });

  test('revocation before dispatch suppresses even without awaiting caller', () async {
    final sink = FakeAnalyticsSink();
    var allowed = true;
    final analytics = AnalyticsEvents(consentGranted: () => allowed, sink: sink);
    analytics.crash(fatal: true);
    allowed = false;
    await dispatch();
    expect(sink.events, isEmpty);
  });

  test('diagnostic events carry only the current consented device family', () async {
    final sink = FakeAnalyticsSink();
    final analytics = AnalyticsEvents(consentGranted: () => true, sink: sink);
    final device = AnalyticsDeviceInfo.platform(
      brand: AnalyticsDeviceBrand.samsung, modelNumber: ' sm-s911b ',
      androidSdk: 34, appVersion: '1.0.325');
    analytics.setSessionDevice(device); // No session yet.
    analytics.sessionStart(firstConsentedOpen: false, daysSinceFirstConsentedOpen: 1);
    analytics.operation(AnalyticsOperation.playback, Duration.zero, success: true);
    analytics.setSessionDevice(device);
    analytics.feature(AnalyticsFeature.home, AnalyticsAction.open);
    analytics.feature(AnalyticsFeature.downloads, AnalyticsAction.error,
        failure: AnalyticsFailure.timeout);
    analytics.operation(AnalyticsOperation.search, const Duration(seconds: 3),
        success: false, failure: AnalyticsFailure.offline);
    analytics.bufferEpisode(const Duration(seconds: 2), recovered: true);
    analytics.crash(fatal: false);
    analytics.appError(AnalyticsErrorKind.framework);
    analytics.sessionEnd(Duration.zero);
    analytics.sessionStart(firstConsentedOpen: false, daysSinceFirstConsentedOpen: 1);
    analytics.bufferEpisode(Duration.zero, recovered: false);
    await dispatch();
    expect(sink.events.where((event) => event.fields.containsKey('model_family'))
        .map((event) => event.name), [
      'feature_activity', 'operation_timing', 'buffer_episode', 'crash_summary',
      'app_error_summary',
    ]);
    for (final event in sink.events.where((event) => event.fields.containsKey('model_family'))) {
      expect(event.fields['model_family'], 'Galaxy S23');
      expect(event.fields['model'], 'SM-S911B');
      expect(event.fields['android_sdk'], 34);
      expect(event.fields['app_version'], '1.0.325');
    }
    expect(sink.events.last.fields.containsKey('model'), isFalse);
  });

  test('model family mapping is bounded and manufacturer must agree', () {
    AnalyticsDeviceInfo device(AnalyticsDeviceBrand brand, String model) =>
        AnalyticsDeviceInfo.platform(brand: brand, modelNumber: model,
            androidSdk: 34, appVersion: '1.0.325');
    expect(device(AnalyticsDeviceBrand.samsung, 'SM-S916U1').modelFamily, 'Galaxy S23+');
    expect(device(AnalyticsDeviceBrand.samsung, 'SM-S918B').modelFamily, 'Galaxy S23 Ultra');
    expect(device(AnalyticsDeviceBrand.samsung, 'SM-A326B').modelFamily, 'Galaxy A32 5G');
    expect(device(AnalyticsDeviceBrand.google, 'Pixel 8a').modelFamily, 'Pixel 8a');
    for (final model in ['SM-S911B-private', 'Sunny phone', '123456789012345']) {
      final unknown = device(AnalyticsDeviceBrand.samsung, model);
      expect(unknown.model, 'other');
      expect(unknown.modelFamily, 'other');
    }
    expect(device(AnalyticsDeviceBrand.google, 'SM-S911B').modelFamily, 'other');
  });

  test('revocation discards model and queued diagnostics before next session', () async {
    final sink = FakeAnalyticsSink();
    var allowed = true;
    final analytics = AnalyticsEvents(consentGranted: () => allowed, sink: sink);
    analytics.sessionStart(firstConsentedOpen: true, daysSinceFirstConsentedOpen: 0);
    analytics.setSessionDevice(AnalyticsDeviceInfo.platform(
      brand: AnalyticsDeviceBrand.samsung, modelNumber: 'SM-S911B',
      androidSdk: 34, appVersion: '1.0.325'));
    analytics.operation(AnalyticsOperation.playback, Duration.zero, success: true);
    allowed = false;
    analytics.reset();
    allowed = true;
    analytics.sessionStart(firstConsentedOpen: true, daysSinceFirstConsentedOpen: 0);
    analytics.operation(AnalyticsOperation.playback, Duration.zero, success: true);
    await dispatch();
    expect(sink.events.where((event) => event.name == 'operation_timing').length, 1);
    expect(sink.events.every((event) => !event.fields.containsKey('model_family')), isTrue);
  });

  test('throwing sink or consent provider cannot fail the playback caller', () async {
    final analytics = AnalyticsEvents(consentGranted: () => throw StateError('storage'));
    expect(() => analytics.crash(fatal: true), returnsNormally);
    final sink = _ThrowingSink();
    final analyticsWithSink = AnalyticsEvents(consentGranted: () => true, sink: sink);
    expect(() => analyticsWithSink.crash(fatal: true), returnsNormally);
    await dispatch();
  });
}

class _ThrowingSink implements AnalyticsEventSink {
  @override
  Future<void> emit(AnalyticsEvent event) async => throw StateError('sdk failure');
}
