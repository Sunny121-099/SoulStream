import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/screens/soulmate_screen.dart';
import 'package:soulstream/screens/settings_screen.dart';

// This is intentionally a separate test isolate from the plain account
// tests. Auth and SharedPreferences cache futures; creating them in another
// test's real clock can leave the widget's fake clock waiting indefinitely.
void main() {
  testWidgets('Generate and Join use the actual connected-account resolver and only confirm explicit edits', (tester) async {
    // Seed the same stored session fields the real auth service loads. Do
    // not call auth.ensureLoaded/saveSession before the UI gesture: every
    // mocked platform future below must be created in this widget clock.
    SharedPreferences.setMockInitialValues({
      'ytm_auth_cookie': 'SAPISID=fixture-youtube',
      'ytm_account_name': 'Sunny Das',
      'spotify_sp_dc_token': 'fixture-spotify',
      'soulmate_custom_name_account': 'Galaxy S23',
    });
    const channel = MethodChannel('com.soulstream.app/local_audio');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var modelCalls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getSoulmatePhoneModel') {
        modelCalls++;
        return 'SM-S911B';
      }
      throw PlatformException(code: 'unexpected');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    ({String name,int capacity})? chosen;
    var completed = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => Column(children: [
        const ConnectedSettingsFooter(),
        TextButton(child: const Text('Generate'), onPressed: () async {
          chosen = await showSoulmateNameSheet(context, hosting: true);
          completed++;
        }),
        TextButton(child: const Text('Join'), onPressed: () async {
          chosen = await showSoulmateNameSheet(context, hosting: false);
          completed++;
        }),
      ]),
    ))));

    final input = find.byKey(const ValueKey('soulmate-display-name'));
    final submit = find.byKey(const ValueKey('soulmate-name-submit'));
    Future<void> awaitState(bool Function() ready, String reason) async {
      // Unlike pumpAndSettle, explicitly wait for the next observable state,
      // even when no animation has been scheduled yet; stay in one fake zone.
      for (var i = 0; i < 80 && !ready(); i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(ready(), isTrue, reason: reason);
      await tester.pump(const Duration(milliseconds: 450));
    }

    await awaitState(() => find.bySemanticsLabel('Crafted for Sunny by Sunny ♡').evaluate().isNotEmpty,
        'real account footer uses connected profile');
    await tester.tap(find.text('Generate'));
    await awaitState(() => input.evaluate().isNotEmpty, 'Generate name sheet opened');
    expect(tester.widget<TextField>(input).controller!.text, 'Sunny');
    expect(completed, 0, reason: 'prefill alone does not confirm the room');
    expect(chosen, isNull);
    expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
    await tester.enterText(input, 'Sunny custom');
    await tester.pump();
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await awaitState(() => completed == 1 && input.evaluate().isEmpty,
        'Generate confirmed edit persisted and returned');
    expect(chosen, (name: 'Sunny custom', capacity: 2));

    await tester.tap(find.text('Join'));
    await awaitState(() => input.evaluate().isNotEmpty, 'Join name sheet opened');
    expect(tester.widget<TextField>(input).controller!.text, 'Sunny custom');
    expect(completed, 1, reason: 'opening Join does not confirm the room');
    expect(find.byKey(const ValueKey('soulmate-capacity-plus')), findsNothing);
    await tester.enterText(input, 'Discard me');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await awaitState(() => completed == 2 && input.evaluate().isEmpty,
        'Join cancel returned without confirmation');
    expect(chosen, isNull);

    // Open the real helper again rather than reading mock storage directly:
    // cancellation must leave the last confirmed label intact.
    await tester.tap(find.text('Join'));
    await awaitState(() => input.evaluate().isNotEmpty, 'Join reopened');
    expect(tester.widget<TextField>(input).controller!.text, 'Sunny custom');
    expect(find.byKey(const ValueKey('soulmate-capacity-plus')), findsNothing);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await awaitState(() => completed == 3 && input.evaluate().isEmpty,
        'Join explicit confirmation returned');
    expect(chosen, (name: 'Sunny custom', capacity: 2));
    expect(modelCalls, 1, reason: 'device model is read only to reject the legacy saved fallback');
    expect(find.bySemanticsLabel('Crafted for Sunny by Sunny ♡'), findsOneWidget,
        reason: 'explicit room alias does not change developer credit');
  });
}
