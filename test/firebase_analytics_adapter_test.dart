import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/analytics_consent.dart';
import 'package:soulstream/services/analytics_events.dart';
import 'package:soulstream/services/analytics_transport_config.dart';
import 'package:soulstream/services/firebase_analytics_adapter.dart';

class FakeBackend implements AnalyticsBackend {
  final calls = <String>[];
  @override
  Future<void> collectionEnabled(bool enabled) async => calls.add('collection:$enabled');
  @override
  Future<void> analyticsConsent(bool granted) async => calls.add('analytics:$granted');
  @override
  Future<void> resetLocalData() async => calls.add('reset');
  @override
  Future<void> log(String name, Map<String, Object> fields) async => calls.add('event:$name');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('No SDK startup without affirmative consent; enable and revoke in order', () async {
    SharedPreferences.setMockInitialValues({});
    final consent = AnalyticsConsent();
    await consent.ready;
    final backend = FakeBackend();
    var connectCalls = 0;
    AnalyticsEventSink installed = const NoopAnalyticsEventSink();
    final adapter = FirebaseAnalyticsAdapter(
      consent: consent,
      connect: () async {
        connectCalls++;
        return backend;
      },
      installSink: (sink) => installed = sink,
    );
    adapter.start();
    await adapter.settleForTesting();
    expect(connectCalls, 0);
    expect(installed, isA<NoopAnalyticsEventSink>());
    await consent.setDecision(true);
    await adapter.settleForTesting();
    expect(connectCalls, 1);
    expect(backend.calls, ['collection:false', 'analytics:true', 'collection:true']);
    expect(adapter.active, true);
    final events = AnalyticsEvents(consentGranted: () => consent.enabled, sink: installed);
    events.feature(AnalyticsFeature.home, AnalyticsAction.open);
    await Future<void>.delayed(Duration.zero);
    expect(backend.calls.last, 'event:feature_activity');
    await consent.setDecision(false);
    await adapter.settleForTesting();
    expect(adapter.active, false);
    expect(installed, isA<NoopAnalyticsEventSink>());
    expect(backend.calls, containsAllInOrder(['collection:false', 'analytics:false', 'reset', 'collection:false']));
    final count = backend.calls.where((c) => c.startsWith('event:')).length;
    events.feature(AnalyticsFeature.home, AnalyticsAction.open);
    await Future<void>.delayed(Duration.zero);
    expect(backend.calls.where((c) => c.startsWith('event:')).length, count);
    await adapter.stop();
  });

  test('Old name preference alone is discarded and never connects to analytics', () async {
    SharedPreferences.setMockInitialValues({'private_bug_report_name_preference_v1': true});
    final consent = AnalyticsConsent();
    await consent.ready;
    var connectCalls = 0;
    final adapter = FirebaseAnalyticsAdapter(
      consent: consent,
      connect: () async { connectCalls++; return FakeBackend(); },
      installSink: (_) {},
    );
    adapter.start();
    await adapter.settleForTesting();
    expect(consent.enabled, false);
    expect(connectCalls, 0);
    await adapter.stop();
  });

  test('Unconfigured transport does not install a remote sink even after local Allow', () async {
    expect(AnalyticsTransportConfig.available, false);
    SharedPreferences.setMockInitialValues({});
    final consent = AnalyticsConsent();
    await consent.ready;
    AnalyticsEventSink installed = const NoopAnalyticsEventSink();
    final adapter = FirebaseAnalyticsAdapter.configured(
        consent: consent, installSink: (sink) => installed = sink);
    adapter.start();
    await consent.setDecision(true);
    await adapter.settleForTesting();
    expect(adapter.active, false);
    expect(installed, isA<NoopAnalyticsEventSink>());
    await adapter.stop();
  });

  test('Configured official transport requires exact package and approved project', () {
    bool valid({bool preview = false, bool official = true,
      String key = 'test-key', String project = 'test-project',
      String approved = 'test-project', String app = '1:123:android:abcdef'}) =>
      AnalyticsTransportConfig.validConfiguration(preview: preview, official: official,
        key: key, app: app, project: project, sender: '123', approvedProject: approved);
    expect(valid(), true);
    expect(valid(approved: ''), false);
    expect(valid(project: 'other-project'), false);
    expect(valid(key: ''), false);
    expect(valid(app: '1:999:android:abcdef'), false);
    expect(valid(preview: true), false);
    expect(valid(official: false), false);
    expect(valid(official: false, preview: true, approved: ''), true);
    expect(AnalyticsTransportConfig.acceptsPackage('com.soulstream.app', official: true), true);
    expect(AnalyticsTransportConfig.acceptsPackage('com.soulstream.app.preview.analytics',
        official: true), false);
    expect(AnalyticsTransportConfig.acceptsPackage('com.soulstream.app',
        official: false), false);
    expect(AnalyticsTransportConfig.acceptsPackage('com.soulstream.app.preview.analytics',
        official: false), true);
  });

  test('Revocation during initialization cannot enable measurement', () async {
    SharedPreferences.setMockInitialValues({});
    final consent = AnalyticsConsent();
    await consent.ready;
    final backend = FakeBackend();
    final connecting = Completer<AnalyticsBackend>();
    final entered = Completer<void>();
    final adapter = FirebaseAnalyticsAdapter(consent: consent,
        connect: () {
          entered.complete();
          return connecting.future;
        }, installSink: (_) {});
    adapter.start();
    await consent.setDecision(true);
    await entered.future;
    await consent.setDecision(false);
    connecting.complete(backend);
    await adapter.settleForTesting();
    expect(backend.calls, isNot(contains('collection:true')));
    expect(backend.calls, contains('analytics:false'));
    expect(adapter.active, false);
    await adapter.stop();
  });
}
