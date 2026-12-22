import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/soulmate_test_config.dart';
import 'package:soulstream/services/analytics_transport_config.dart';
import 'package:soulstream/services/soulmate_session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.soulstream.app/local_audio');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('only isolated preview package can access either private feature', () {
    expect(AnalyticsTransportConfig.expectedPackage, SoulmateTestConfig.package);
    expect(AnalyticsTransportConfig.expectedPackage, 'com.soulstream.app.preview.analytics');
    if (SoulmateTestConfig.requested) {
      expect(AnalyticsTransportConfig.requested, true);
    }
  });

  test('six digits include leading zeros and reject malformed inputs', () {
    expect(validSoulmateCode('000001'),true);
    expect(validSoulmateCode('12345'),false);
    expect(validSoulmateCode('123456\n'),false);
    expect(validSoulmateCode('12a456'),false);
    expect(List.generate(100,(_)=>createSoulmateCode()).every(validSoulmateCode),true);
    expect(validSoulmateInvite(createSoulmateInvite()),true);
  });

  test('Singapore database endpoint requires canonical HTTPS without credentials', () {
    expect(SoulmateTestConfig.validDatabaseUrl(
      'https://demo-soulmate-local.asia-southeast1.firebasedatabase.app'),true);
    for (final url in [
      'http://demo-soulmate-local.asia-southeast1.firebasedatabase.app',
      'https://example.org',
      'https://user@demo-soulmate-local.asia-southeast1.firebasedatabase.app',
      'https://demo-soulmate-local.asia-southeast1.firebasedatabase.app:444',
      'https://demo-soulmate-local.asia-southeast1.firebasedatabase.app/path',
      'https://demo-soulmate-local.asia-southeast1.firebasedatabase.app?x=1',
    ]) {
      expect(SoulmateTestConfig.validDatabaseUrl(url),false,reason:url);
    }
  });

  test('only exact native package can construct inert compile-config', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    var calls=0;
    messenger.setMockMethodCallHandler(channel,(call) async {
      calls++;
      return {'package':'com.soulstream.app'};
    });
    expect(await SoulmateTestConfig.load(),isNull);
    messenger.setMockMethodCallHandler(channel,(call) async {
      calls++;
      return {'package':SoulmateTestConfig.package};
    });
    final config = await SoulmateTestConfig.load();
    if (SoulmateTestConfig.requested) {
      expect(calls,2);
      expect(config,isNotNull);
      expect(config?.options.projectId,'demo-soulmate-local');
    } else {
      expect(calls,0);
      expect(config,isNull);
    }
  });
}
