import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soulstream/services/app_update_poster.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/app_update.dart';
import 'package:soulstream/widgets/app_update_tile.dart';

void main() {
  final calls = <MethodCall>[];
  Map<String, Object> downloaded = {'state': 'idle'};

  setUp(() {
    SharedPreferences.setMockInitialValues({});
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
    Future<AppReleaseCheck> Function(String) check, {
    double textScale = 1,
  }) async {
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(body: AppUpdateTile(checkRelease: check)),
    ));
    expect(tester.takeException(), isNull, reason: 'settings tile itself lays out');
    await tester.tap(find.text('App updates'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget,
        reason: 'each tap opens its own update dialog');
    expect(calls.any((call) => call.method == 'appUpdateStatus'), isTrue);
  }

  Future<void> close(WidgetTester tester) async {
    final later = find.text('Later');
    final action = later.evaluate().isNotEmpty ? later : find.text('Close');
    if (action.hitTestable().evaluate().isNotEmpty) {
      await tester.tap(action);
    } else if (find.byType(Dialog).evaluate().isNotEmpty) {
      // Cleanup must dismiss the actual modal even if a failing layout made
      // its buttons unreachable. The accessibility assertions still fail.
      await tester.binding.handlePopRoute();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('actual settings popup shows bundled fallback then tagged release poster', (tester) async {
    final uri = AppUpdatePoster.url('craftedbysunny', 'v1.0.329');
    final pending = Completer<http.Response>();
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgaGD4DwAChAGA+gVWHQAAAABJRU5ErkJggg==');
    await http.runWithClient(() async {
      await open(tester, (_) async => AppUpdate.releaseDetails('1.0.328', {
        'tag_name': 'v1.0.329',
        'assets': [
          {'name': 'app-release.apk', 'browser_download_url': 'https://github.com/craftedbysunny/SoulStream/releases/download/v1.0.329/app-release.apk'},
          {'name': 'SoulStream-v1.0.329-poster.png', 'browser_download_url': uri.toString(), 'size': png.length},
        ],
      }));
      expect(find.byKey(const ValueKey('app-update-pearl-poster')), findsOneWidget);
      pending.complete(http.Response.bytes(png, 200, headers: {'content-type': 'image/png'}));
      await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('app-update-release-poster')), findsOneWidget);
      expect(find.text('Update Now'), findsOneWidget);
      await close(tester);
    }, () => MockClient((request) {
      expect(request.url, uri);
      return pending.future;
    }));
  });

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
    expect(find.text('Update Now'), findsNothing);
    expect(find.text('Install update'), findsNothing);
    expect(calls.any((call) => call.method == 'startAppUpdate'), isFalse);
    await close(tester);
  });

  testWidgets('connection failure still shows installed version', (tester) async {
    await open(tester, (_) async => throw StateError('offline'));
    expect(find.text('Installed version: 1.0.245'), findsOneWidget);
    expect(find.text('GitHub Latest: Unavailable'), findsOneWidget);
    expect(find.text('Couldn’t check GitHub. Try again.'), findsOneWidget);
    expect(find.text('Update Now'), findsNothing);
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
    expect(find.text('Update Now'), findsNothing);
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
    await tester.tap(find.text('Update Now'));
    await tester.pumpAndSettle();
    expect(calls.lastWhere((call) => call.method == 'startAppUpdate').arguments,
        {'url': apk.toString()});
    await close(tester);
  });

  const version = '1.0.246';
  final officialApk = Uri.parse(
      'https://github.com/Sunny121-099/SoulStream/releases/download/v1.0.246/app-release.apk');
  final officialPage = Uri.parse(
      'https://github.com/Sunny121-099/SoulStream/releases/tag/v1.0.246');

  for (final (kind, label, color) in const [
    (AppReleaseKind.important, 'Important update', Color(0xFFFF9B92)),
    (AppReleaseKind.feature, 'Feature update', Color(0xFF83E4AD)),
    (AppReleaseKind.recommended, 'Recommended update', Color(0xFFFFD397)),
  ]) {
    testWidgets('verified update shows $label, its own notes and optional topic',
        (tester) async {
      await open(tester, (_) async => AppReleaseCheck(
            latestVersion: version,
            update: AppUpdate(version, officialApk,
                releaseNotes: '🎧 Improved listening controls.',
                releaseKind: kind,
                releaseSummary: kind == AppReleaseKind.recommended
                    ? null
                    : 'Listening controls',
                releasePage: officialPage),
          ));
      expect(find.text(label), findsOneWidget);
      final badgeText = tester.widget<Text>(find.text(label));
      expect(badgeText.style?.color, color);
      expect(find.byKey(ValueKey('app-update-kind-${kind.name}')), findsOneWidget);
      expect(find.byKey(const ValueKey('app-update-pearl-poster')), findsOneWidget);
      expect(find.text("What's new"), findsOneWidget);
      expect(find.text('🎧 Improved listening controls.'), findsOneWidget);
      expect(find.text('Why update?'),
          kind == AppReleaseKind.recommended ? findsNothing : findsOneWidget);
      expect(find.text('Listening controls'),
          kind == AppReleaseKind.recommended ? findsNothing : findsOneWidget);
      expect(find.text('View release notes'), findsNothing);
      expect(find.text('Update Now').hitTestable(), findsOneWidget);
      expect(find.text('Later').hitTestable(), findsOneWidget);
      expect(calls.any((call) => call.method == 'startAppUpdate'), isFalse);
      await close(tester);
    });
  }

  testWidgets('no notes offers only the checked release page, when available',
      (tester) async {
    await open(tester, (_) async => AppReleaseCheck(
          latestVersion: version,
          update: AppUpdate(version, officialApk,
              releasePage: officialPage),
        ));
    expect(find.text('Recommended update'), findsOneWidget);
    expect(find.text('Release notes are unavailable in this check.'), findsOneWidget);
    expect(find.text('View release notes'), findsOneWidget);
    expect(find.byKey(const ValueKey('app-update-release-notes')), findsNothing);
    await close(tester);
    await open(tester, (_) async => AppReleaseCheck(
          latestVersion: version,
          update: AppUpdate(version, officialApk),
        ));
    expect(find.text('Release notes are unavailable in this check.'), findsOneWidget);
    expect(find.text('View release notes'), findsNothing);
    await close(tester);
  });

  testWidgets('small screen and large text leave update actions reachable',
      (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await open(tester, (_) async => AppReleaseCheck(
          latestVersion: version,
          update: AppUpdate(version, officialApk,
              releaseNotes: List.filled(12, 'A release note about listening.').join('\n'),
              releaseKind: AppReleaseKind.important,
              releaseSummary: 'Playback reliability'),
        ), textScale: 1.5);
    try {
      expect(tester.takeException(), isNull);
      expect(find.text('Update Now').hitTestable(), findsOneWidget);
      expect(find.text('Later').hitTestable(), findsOneWidget);
      // The title and notes remain readable by scrolling; no text scaling
      // override or clipped poster is used to fit the short display.
      final scroll = find.descendant(of: find.byType(Dialog),
          matching: find.byType(SingleChildScrollView));
      expect(scroll, findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('app-update-release-notes')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Update Now').hitTestable(), findsOneWidget);
      expect(find.text('Later').hitTestable(), findsOneWidget);
    } finally {
      await close(tester);
    }
  });

  testWidgets('failed transfer offers in-app retry with a specific message', (tester) async {
    downloaded = {'state': 'failed', 'reason': 'network'};
    final apk = Uri.parse('https://github.com/craftedbysunny/SoulStream/releases/download/v1.0.329/app-release.apk');
    await open(tester, (_) async => AppReleaseCheck(
      latestVersion: '1.0.329', update: AppUpdate('1.0.329', apk)));
    expect(find.text('The download was interrupted. Check your connection and retry.'), findsOneWidget);
    expect(find.text('Retry download'), findsOneWidget);
    expect(find.textContaining('browser'), findsNothing);
    downloaded = {'state': 'idle'};
    await tester.tap(find.text('Retry download'));
    await tester.pumpAndSettle();
    expect(calls.where((call) => call.method == 'startAppUpdate').single.arguments, {'url': apk.toString()});
    await close(tester);
  });

  testWidgets('actual download progress is shown without a duplicate action',
      (tester) async {
    downloaded = {
      'state': 'downloading',
      'url': officialApk.toString(),
      'received': 25,
      'total': 100,
    };
    await open(tester, (_) async => AppReleaseCheck(
          latestVersion: version,
          update: AppUpdate(version, officialApk),
        ));
    try {
      expect(find.text('Downloading the SoulStream update…'), findsOneWidget);
      expect(tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator)).value, .25);
      expect(find.textContaining('25% downloaded'), findsOneWidget);
      expect(find.text('Update Now'), findsNothing);
      expect(find.text('Install update'), findsNothing);
      expect(find.byKey(const ValueKey('app-update-pearl-poster')), findsNothing);
    } finally {
      await close(tester);
    }
  });

  testWidgets('ready APK with the checked URL still installs via native action',
      (tester) async {
    downloaded = {
      'state': 'ready',
      'url': officialApk.toString(),
    };
    await open(tester, (_) async => AppReleaseCheck(
          latestVersion: version,
          update: AppUpdate(version, officialApk),
        ));
    try {
      expect(find.text('Install update'), findsOneWidget);
      expect(find.text('Update Now'), findsNothing);
      await tester.tap(find.text('Install update'));
      await tester.pumpAndSettle();
      expect(calls.any((call) => call.method == 'installAppUpdate'), isTrue);
    } finally {
      await close(tester);
    }
  });

  testWidgets('disposing the containing Navigator releases the dialog guard', (tester) async {
    Future<AppReleaseCheck> check(String _) async => const AppReleaseCheck(
        latestVersion: '1.0.245', update: null);
    await open(tester, check);
    // Simulate the containing route tree being replaced while the modal is
    // open, rather than explicitly popping it.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await open(tester, check);
    try {
      expect(find.text('Installed version: 1.0.245'), findsOneWidget);
    } finally {
      await close(tester);
    }
  });
  testWidgets('manual check identifies timeout then immediate Check again works',
      (tester) async {
    var attempts = 0;
    await open(tester, (_) async {
      if (++attempts == 1) throw TimeoutException('fixture');
      return AppReleaseCheck(latestVersion: version,
          update: AppUpdate(version, officialApk));
    });
    expect(find.text('GitHub took too long to respond. Check again.'), findsOneWidget);
    expect(find.text('Check again'), findsOneWidget);
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('GitHub Latest: $version'), findsOneWidget);
    expect(find.text('Update Now'), findsOneWidget);
    await close(tester);
  });

}
