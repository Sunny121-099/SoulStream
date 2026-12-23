import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/analytics_consent.dart';
import 'package:soulstream/services/analytics_events.dart';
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

  test('Report name preference alone never connects or logs to analytics', () async {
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
    await consent.setReportNameDecision(true);
    await adapter.settleForTesting();
    expect(consent.reportNameEnabled, true);
    expect(consent.enabled, false);
    expect(connectCalls, 0);
    expect(backend.calls, isEmpty);
    expect(installed, isA<NoopAnalyticsEventSink>());
    await consent.setReportNameDecision(false);
    await adapter.settleForTesting();
    expect(connectCalls, 0);
    await adapter.stop();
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
