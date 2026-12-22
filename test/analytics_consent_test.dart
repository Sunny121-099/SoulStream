import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/analytics_consent.dart';
import 'package:soulstream/services/settings_registry.dart';
import 'package:soulstream/widgets/analytics_consent_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Consent is false before and after loading without an opt-in', () async {
    SharedPreferences.setMockInitialValues({});
    final consent = AnalyticsConsent();
    expect(consent.enabled, false);
    await consent.ready;
    expect(consent.enabled, false);
    expect(consent.decision, isNull);
  });

  test('Opt-in persists, revoke and reset fail closed until affirmative consent', () async {
    SharedPreferences.setMockInitialValues({});
    final first = AnalyticsConsent();
    await first.ready;
    await first.setDecision(true);
    expect(first.enabled, true);
    final restored = AnalyticsConsent();
    expect(restored.enabled, false);
    await restored.ready;
    expect(restored.enabled, true);
    await restored.setDecision(false);
    expect(restored.enabled, false);
    final denied = AnalyticsConsent();
    await denied.ready;
    expect(denied.decision, false);
    expect(denied.enabled, false);
    await denied.resetChoice();
    final reset = AnalyticsConsent();
    await reset.ready;
    expect(reset.decision, isNull);
    expect(reset.enabled, false);
  });

  testWidgets('First launch modal offers equal choice, terms and no stacked popup',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final consent = AnalyticsConsent();
    await consent.ready;
    var playPressed = false;
    Widget surface() => MaterialApp(home: AnalyticsConsentPrompt(
      consent: consent,
      child: Scaffold(body: TextButton(onPressed: () => playPressed = true,
          child: const Text('Play'))),
    ));
    await tester.pumpWidget(surface());
    await tester.pumpAndSettle();
    final allow = find.widgetWithText(OutlinedButton, 'Allow');
    final deny = find.widgetWithText(OutlinedButton, 'Don’t allow');
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsOneWidget);
    expect(AnalyticsConsentPrompt.isPresenting, true);
    expect(allow, findsOneWidget);
    expect(deny, findsOneWidget);
    expect(tester.getSize(allow).width, tester.getSize(deny).width);
    expect(consent.enabled, false);
    await tester.pumpWidget(surface());
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsOneWidget);
    await tester.tap(find.text('Terms & Privacy'));
    await tester.pumpAndSettle();
    expect(find.textContaining('does not send analytics'), findsOneWidget);
    expect(consent.enabled, false);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsOneWidget);
    await tester.tap(deny);
    await tester.pumpAndSettle();
    expect(consent.enabled, false);
    expect(consent.decision, false);
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsNothing);
    expect(AnalyticsConsentPrompt.isPresenting, false);
    await tester.tap(find.text('Play'));
    expect(playPressed, true);
    await tester.pumpWidget(const SizedBox.shrink());
    final restored = AnalyticsConsent();
    await tester.runAsync(() => restored.ready);
    expect(restored.decision, false);
    await tester.pumpWidget(MaterialApp(home: AnalyticsConsentPrompt(
      consent: restored, child: const Scaffold(body: Text('Home')))));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsNothing);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('Allow persists, closes modal and leaves playback usable', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final consent = AnalyticsConsent();
    await consent.ready;
    var playPressed = false;
    await tester.pumpWidget(MaterialApp(home: AnalyticsConsentPrompt(
      consent: consent,
      child: Scaffold(body: TextButton(onPressed: () => playPressed = true,
          child: const Text('Play'))),
    )));
    await tester.pumpAndSettle();
    expect(consent.enabled, false);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Allow'));
    await tester.pumpAndSettle();
    expect(consent.enabled, true);
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsNothing);
    await tester.tap(find.text('Play'));
    expect(playPressed, true);
    final restored = AnalyticsConsent();
    await tester.runAsync(() => restored.ready);
    expect(restored.enabled, true);
  });

  testWidgets('Tap outside defaults to persisted deny and does not recur', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final consent = AnalyticsConsent();
    await consent.ready;
    await tester.pumpWidget(MaterialApp(home: AnalyticsConsentPrompt(
      consent: consent, child: const Scaffold(body: Text('Home')))));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(consent.enabled, false);
    expect(consent.decision, false);
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsNothing);
    final restored = AnalyticsConsent();
    await tester.runAsync(() => restored.ready);
    expect(restored.decision, false);
  });

  testWidgets('Settings enables explicitly and reset clears local choice', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final consent = AnalyticsConsent();
    await consent.ready;
    await tester.pumpWidget(MaterialApp(home: AnalyticsPrivacyScreen(consent: consent)));
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, false);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(consent.enabled, true);
    await tester.tap(find.text('Reset local choice'));
    await tester.pumpAndSettle();
    expect(consent.enabled, false);
    expect(consent.decision, isNull);
    expect(SettingsRegistry.search('analytics').map((e) => e.id),
        contains('analytics_privacy'));
  });
}
