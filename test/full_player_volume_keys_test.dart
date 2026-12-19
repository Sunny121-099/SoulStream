import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/widgets/full_player_volume_keys.dart';

void main() {
  testWidgets('arms only the visible, opted-in, resumed full player',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    addTearDown(() => tester.binding
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed));

    const channel = MethodChannel('com.soulstream.app/local_audio');
    final calls = <bool>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'setFullPlayerVolumeKeys');
      calls.add((call.arguments as Map)['enabled'] as bool);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final navigator = GlobalKey<NavigatorState>();
    final active = ValueNotifier(false);
    addTearDown(active.dispose);
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigator,
      home: ValueListenableBuilder<bool>(
        valueListenable: active,
        builder: (context, value, child) => FullPlayerVolumeKeys(
          active: value,
          prototype: true,
          child: const Scaffold(body: Text('Now Playing')),
        ),
      ),
    ));
    expect(calls, isEmpty);

    active.value = true;
    await tester.pump();
    expect(calls, [true]);

    navigator.currentState!.push<void>(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('Other page')),
    ));
    await tester.pumpAndSettle();
    expect(calls, [true, false]);

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(calls, [true, false, true]);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(calls, [true, false, true, false]);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(calls, [true, false, true, false, true]);

    active.value = false;
    await tester.pump();
    expect(calls, [true, false, true, false, true, false]);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
