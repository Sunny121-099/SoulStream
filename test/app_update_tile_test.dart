import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/app_update.dart';
import 'package:soulstream/widgets/app_update_tile.dart';

void main() {
  final calls = <MethodCall>[];
  Map<String, Object> downloaded = {'state': 'idle'};

  setUp(() {
    calls.clear();
    downloaded = {'state': 'idle'};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AppUpdate.channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'getAppBuild':
          return {'name': '1.0.245', 'code': 245};
        case 'appUpdateStatus':
          return downloaded;
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AppUpdate.channel, null);
  });

  Future<void> open(
    WidgetTester tester,
    Future<AppReleaseCheck> Function(String) check,
  ) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AppUpdateTile(checkRelease: check)),
    ));
    await tester.tap(find.text('App updates'));
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
  }

  testWidgets('a preview as Latest leaves installed version visible', (tester) async {
    // A staged legacy APK must not restore a blind Install button either.
    downloaded = {'state': 'ready'};
    await open(tester, (version) async => AppUpdate.releaseDetails(version, {
          'name': 'SoulStream v1.0.137',
          'tag_name': 'soulstream-preview-216',
          'prerelease': false,
        }));
    expect(find.text('Installed version: 1.0.245'), findsOneWidget);
    expect(find.text('GitHub Latest: Unavailable'), findsOneWidget);
    expect(find.textContaining('not a regular SoulStream release'), findsOneWidget);
    expect(find.text('Download APK'), findsNothing);
    expect(find.text('Install update'), findsNothing);
    expect(calls.any((call) => call.method == 'startAppUpdate'), isFalse);
    await close(tester);
  });

  testWidgets('connection failure still shows installed version', (tester) async {
    await open(tester, (_) async => throw StateError('offline'));
    expect(find.text('Installed version: 1.0.245'), findsOneWidget);
    expect(find.text('GitHub Latest: Unavailable'), findsOneWidget);
    expect(find.text('Couldn’t check GitHub. Try again.'), findsOneWidget);
    expect(find.text('Download APK'), findsNothing);
    await close(tester);
  });

  testWidgets('older Latest release shows both versions and no download',
      (tester) async {
    await open(tester, (_) async => const AppReleaseCheck(
          latestVersion: '1.0.136',
          update: null,
        ));
    expect(find.text('Installed version: 1.0.245'), findsOneWidget);
    expect(find.text('GitHub Latest: 1.0.136'), findsOneWidget);
    expect(find.text('No newer regular release is available.'), findsOneWidget);
    expect(find.text('Download APK'), findsNothing);
    await close(tester);
  });

  testWidgets('downloads only the checked regular release URL', (tester) async {
    final apk = Uri.parse(
      'https://github.com/Sunny121-099/SoulStream/releases/download/v1.0.246/app-release.apk',
    );
    await open(tester, (_) async => AppReleaseCheck(
          latestVersion: '1.0.246',
          update: AppUpdate('1.0.246', apk),
        ));
    expect(find.text('Installed version: 1.0.245'), findsOneWidget);
    expect(find.text('GitHub Latest: 1.0.246'), findsOneWidget);
    await tester.tap(find.text('Download APK'));
    await tester.pumpAndSettle();
    expect(calls.lastWhere((call) => call.method == 'startAppUpdate').arguments,
        {'url': apk.toString()});
    await close(tester);
  });
}
