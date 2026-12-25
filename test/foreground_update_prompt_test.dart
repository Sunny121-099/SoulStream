import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/app_update.dart';
import 'package:soulstream/services/foreground_update_scheduler.dart';
import 'package:soulstream/widgets/app_update_tile.dart';

AppReleaseCheck _release(String version) {
  final update = AppUpdate(
    version,
    Uri.parse(
      'https://github.com/craftedbysunny/SoulStream/releases/download/v$version/app-release.apk',
    ),
    releaseNotes: 'Verified release fixture.',
    releaseKind: AppReleaseKind.important,
    releaseSummary: 'App stability',
  );
  return AppReleaseCheck(latestVersion: version, update: update);
}

/// Connects the same scheduler, foreground callback and actual dialog path
/// used by MainNavigationScreen, without unrelated media and catalog setup.
class _Fixture extends StatefulWidget {
  const _Fixture({
    required this.check,
    required this.clock,
    required this.canPresent,
    this.enabled = true,
  });
  final Future<AppReleaseCheck> Function(String) check;
  final DateTime Function() clock;
  final ValueNotifier<bool> canPresent;
  final bool enabled;

  @override
  State<_Fixture> createState() => _FixtureState();
}

class _FixtureState extends State<_Fixture> {
  late final _prompt = AutomaticAppUpdatePrompt(
    enabled: widget.enabled,
    checkRelease: widget.check,
    installedVersion: () async => '1.0.326',
  );
  late final ForegroundUpdateScheduler _scheduler = ForegroundUpdateScheduler(
    enabled: _prompt.enabled,
    now: widget.clock,
    attempt: () => _prompt.attempt(
      context,
      isForeground: () => _scheduler.isForeground,
      canPrompt: () => widget.canPresent.value && ModalRoute.of(context)?.isCurrent == true,
    ),
  );
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    widget.canPresent.addListener(_surfaceChanged);
    _lifecycle = AppLifecycleListener(onStateChange: (state) {
      if (state == AppLifecycleState.resumed) {
        _scheduler.resume();
      } else {
        _scheduler.pause();
      }
    });
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _scheduler.resume();
    }
  }

  void _surfaceChanged() {
    if (widget.canPresent.value) _scheduler.nudgeIfWaitingForUi();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: AppUpdateTile(checkRelease: widget.check),
  );

  @override
  void dispose() {
    widget.canPresent.removeListener(_surfaceChanged);
    _lifecycle.dispose();
    _scheduler.dispose();
    super.dispose();
  }
}

void main() {
  const promptedKey = 'app_update_prompted_version';
  final nativeCalls = <MethodCall>[];
  late ValueNotifier<bool> canPresent;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    canPresent = ValueNotifier(true);
    nativeCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AppUpdate.channel, (call) async {
      nativeCalls.add(call);
      return switch (call.method) {
        'getAppBuild' => {'name': '1.0.326', 'code': 326},
        'appUpdateStatus' => {'state': 'idle'},
        _ => null,
      };
    });
  });

  tearDown(() {
    canPresent.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AppUpdate.channel, null);
  });

  Future<void> mount(
    WidgetTester tester,
    Future<AppReleaseCheck> Function(String) check, {
    bool enabled = true,
  }) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(home: _Fixture(
      check: check,
      enabled: enabled,
      clock: tester.binding.clock.now,
      canPresent: canPresent,
    )));
    await tester.pump();
  }

  Future<void> dismiss(WidgetTester tester) async {
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  testWidgets('fresh Home ignores old successful-check throttle; first failure retries',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'app_update_checked_at': DateTime.now().millisecondsSinceEpoch,
    });
    var calls = 0;
    await mount(tester, (installed) async {
      expect(installed, '1.0.326');
      if (++calls == 1) throw TimeoutException('fixture timeout');
      return _release('1.0.327');
    });
    await tester.pump(ForegroundUpdateScheduler.startupDelay);
    expect(calls, 1);
    expect(find.byType(Dialog), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    expect(calls, 1, reason: 'no retry loop');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Update available'), findsOneWidget);
    expect(find.text('Important update'), findsOneWidget);
    expect(find.text('GitHub Latest: 1.0.327'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);
    expect(find.text('Update Now'), findsOneWidget);
    expect(nativeCalls.any((call) => call.method == 'startAppUpdate'), isFalse);
    await dismiss(tester);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(promptedKey), '1.0.327');
    await tester.pump(const Duration(minutes: 10));
    expect(calls, 2, reason: 'shown release stops retry');
    expect(find.byType(Dialog), findsNothing);
    await unmount(tester);
  });

  testWidgets('Later suppresses only its version on a fresh startup',
      (tester) async {
    SharedPreferences.setMockInitialValues({promptedKey: '1.0.327'});
    var calls = 0;
    await mount(tester, (_) async {
      calls++;
      return _release('1.0.327');
    });
    await tester.pump(ForegroundUpdateScheduler.startupDelay);
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.byType(Dialog), findsNothing);
    await unmount(tester);

    await mount(tester, (_) async {
      calls++;
      return _release('1.0.328');
    });
    await tester.pump(ForegroundUpdateScheduler.startupDelay);
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('GitHub Latest: 1.0.328'), findsOneWidget);
    await dismiss(tester);
    await unmount(tester);
  });

  testWidgets('verified pending update waits for Home, without another lookup',
      (tester) async {
    canPresent.value = false;
    var calls = 0;
    await mount(tester, (_) async {
      calls++;
      return _release('1.0.329');
    });
    await tester.pump(ForegroundUpdateScheduler.startupDelay);
    expect(calls, 1);
    expect(find.byType(Dialog), findsNothing);
    await tester.pump(ForegroundUpdateScheduler.busyInterval);
    expect(calls, 1);
    expect(find.byType(Dialog), findsNothing);
    canPresent.value = true;
    await tester.pump();
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('GitHub Latest: 1.0.329'), findsOneWidget);
    await dismiss(tester);
    await unmount(tester);
  });

  testWidgets('in-flight success pauses pending UI and resumes once',
      (tester) async {
    final result = Completer<AppReleaseCheck>();
    var calls = 0;
    await mount(tester, (_) {
      calls++;
      return result.future;
    });
    await tester.pump(ForegroundUpdateScheduler.startupDelay);
    expect(calls, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    result.complete(_release('1.0.330'));
    await tester.pump();
    await tester.pump(const Duration(minutes: 10));
    expect(calls, 1);
    expect(find.byType(Dialog), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('GitHub Latest: 1.0.330'), findsOneWidget);
    await dismiss(tester);
    await unmount(tester);
  });

  testWidgets('manual check presents same update once and remains immediately accessible',
      (tester) async {
    var calls = 0;
    await mount(tester, (_) async {
      calls++;
      return _release('1.0.331');
    });
    await tester.tap(find.text('App updates'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('GitHub Latest: 1.0.331'), findsOneWidget);
    await tester.pump(ForegroundUpdateScheduler.startupDelay);
    expect(calls, 1, reason: 'an already open dialog blocks automatic lookup');
    await dismiss(tester);
    await tester.pump(ForegroundUpdateScheduler.busyInterval);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing,
        reason: 'same shown version must not pop up automatically');
    await tester.tap(find.text('App updates'));
    await tester.pumpAndSettle();
    expect(find.text('GitHub Latest: 1.0.331'), findsOneWidget);
    await dismiss(tester);
    await unmount(tester);
  });

  test('preview define excludes the production updater entry on Android', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      expect(AppUpdateTile.available,
          !const bool.fromEnvironment('SOULSTREAM_PREVIEW'));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('disabled updater (preview fixture) schedules no checks or native calls',
      (tester) async {
    var calls = 0;
    await mount(tester, (_) async {
      calls++;
      return _release('1.0.332');
    }, enabled: false);
    await tester.pump(const Duration(minutes: 10));
    expect(calls, 0);
    expect(nativeCalls, isEmpty);
    expect(find.byType(Dialog), findsNothing);
    await unmount(tester);
  });

  testWidgets('retries back off and stop entirely while paused/disposed',
      (tester) async {
    var calls = 0;
    final scheduler = ForegroundUpdateScheduler(
      enabled: true,
      now: tester.binding.clock.now,
      attempt: () async {
        calls++;
        return ForegroundUpdateOutcome.retry;
      },
    );
    scheduler.resume();
    await tester.pump(ForegroundUpdateScheduler.startupDelay);
    expect(calls, 1);
    for (final gap in [5, 10, 20, 40, 80, 160, 300, 300]) {
      scheduler.nudgeIfWaitingForUi();
      final before = calls;
      await tester.pump(Duration(seconds: gap - 1));
      expect(calls, before);
      await tester.pump(const Duration(seconds: 1));
      expect(calls, before + 1);
    }
    scheduler.pause();
    final before = calls;
    await tester.pump(const Duration(hours: 24));
    expect(calls, before);
    scheduler.resume();
    await tester.pump(Duration.zero);
    expect(calls, before + 1);
    scheduler.dispose();
    await tester.pump(const Duration(hours: 24));
    expect(calls, before + 1);
  });
}
