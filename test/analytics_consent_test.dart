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
    expect(consent.reportNameEnabled, false);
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
    final allow = find.widgetWithText(OutlinedButton, 'Save choices');
    final deny = find.widgetWithText(OutlinedButton, 'Not now');
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(AnalyticsConsentPrompt.isPresenting, true);
    expect(allow, findsOneWidget);
    expect(deny, findsOneWidget);
    expect(tester.getSize(allow).width, tester.getSize(deny).width);
    expect(consent.enabled, false);
    expect(consent.reportNameEnabled, false);
    await tester.pumpWidget(surface());
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsOneWidget);
    await tester.ensureVisible(find.text('Terms & Privacy'));
    await tester.tap(find.text('Terms & Privacy'));
    await tester.pumpAndSettle();
    expect(find.textContaining('does not send analytics'), findsOneWidget);
    expect(consent.enabled, false);
    expect(consent.reportNameEnabled, false);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsOneWidget);
    await tester.tap(deny);
    await tester.pumpAndSettle();
    expect(consent.enabled, false);
    expect(consent.decision, false);
    expect(consent.reportNameEnabled, false);
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsNothing);
    expect(AnalyticsConsentPrompt.isPresenting, false);
    await tester.tap(find.text('Play'));
    expect(playPressed, true);
    await tester.pumpWidget(const SizedBox.shrink());
    final restored = AnalyticsConsent();
    await tester.runAsync(() => restored.ready);
    expect(restored.decision, false);
    expect(restored.enabled, false);
    expect(restored.reportNameEnabled, false);
    await tester.pumpWidget(MaterialApp(home: AnalyticsConsentPrompt(
      consent: restored, child: const Scaffold(body: Text('Home')))));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsNothing);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('Save choices accepts and persists both, closes modal and leaves playback usable', (tester) async {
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
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(consent.enabled, false);
    expect(consent.reportNameEnabled, false);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Save choices'));
    await tester.pumpAndSettle();
    expect(consent.enabled, true);
    expect(consent.reportNameEnabled, true);
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsNothing);
    await tester.tap(find.text('Play'));
    expect(playPressed, true);
    final restored = AnalyticsConsent();
    await tester.runAsync(() => restored.ready);
    expect(restored.enabled, true);
    expect(restored.reportNameEnabled, true);
    final prefs = await tester.runAsync(SharedPreferences.getInstance);
    expect(prefs!.getKeys(), {
      AnalyticsConsent.storageKey, AnalyticsConsent.reportNameStorageKey,
    });
  });

  for (final analytics in [false, true]) {
    for (final reportName in [false, true]) {
      test('Independent state persists across reload: analytics=$analytics, name=$reportName', () async {
        SharedPreferences.setMockInitialValues({});
        final consent = AnalyticsConsent();
        await consent.ready;
        await consent.setDecision(analytics);
        await consent.setReportNameDecision(reportName);
        expect(consent.enabled, analytics);
        expect(consent.reportNameEnabled, reportName);
        final restored = AnalyticsConsent();
        await restored.ready;
        expect(restored.enabled, analytics);
        expect(restored.reportNameEnabled, reportName);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getKeys(), {
          AnalyticsConsent.storageKey, AnalyticsConsent.reportNameStorageKey,
        });
      });
    }
  }

  test('Existing analytics consent restores without granting name preference', () async {
    SharedPreferences.setMockInitialValues({AnalyticsConsent.storageKey: true});
    final consent = AnalyticsConsent();
    await consent.ready;
    expect(consent.enabled, true);
    expect(consent.reportNameEnabled, false);
    await consent.setReportNameDecision(true);
    expect(consent.enabled, true);
    await consent.setReportNameDecision(false);
    expect(consent.enabled, true);
    await consent.setReportNameDecision(true);
    await consent.setDecision(false);
    expect(consent.reportNameEnabled, true);
  });

  testWidgets('Tap outside defaults to persisted deny for both and does not recur', (tester) async {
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
    expect(consent.reportNameEnabled, false);
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsNothing);
    final restored = AnalyticsConsent();
    await tester.runAsync(() => restored.ready);
    expect(restored.decision, false);
    expect(restored.enabled, false);
    expect(restored.reportNameEnabled, false);
    await tester.pumpWidget(MaterialApp(home: AnalyticsConsentPrompt(
      consent: restored, child: const Scaffold(body: Text('Home')))));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsNothing);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('Settings uses single toggle for both preferences and reset clears both', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final consent = AnalyticsConsent();
    await consent.ready;
    await tester.pumpWidget(MaterialApp(home: AnalyticsPrivacyScreen(consent: consent)));
    expect(find.byType(SwitchListTile), findsOneWidget);
    expect(find.text('Reset report name preference'), findsNothing);
    final analyticsSwitch = find.widgetWithText(SwitchListTile, 'Optional analytics');
    expect(analyticsSwitch, findsOneWidget);
    expect(find.textContaining('display name in future private bug reports'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(analyticsSwitch).value, false);

    // Toggling ON enables both.
    await tester.tap(analyticsSwitch);
    await tester.pumpAndSettle();
    expect(consent.enabled, true);
    expect(consent.reportNameEnabled, true);
    expect(tester.widget<SwitchListTile>(analyticsSwitch).value, true);

    // Toggling OFF revokes both when both were ON.
    await tester.tap(analyticsSwitch);
    await tester.pumpAndSettle();
    expect(consent.enabled, false);
    expect(consent.reportNameEnabled, false);
    expect(tester.widget<SwitchListTile>(analyticsSwitch).value, false);

    // Toggling OFF revokes both when only analytics was ON.
    await consent.setDecision(true);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(analyticsSwitch).value, true);
    await tester.tap(analyticsSwitch);
    await tester.pumpAndSettle();
    expect(consent.enabled, false);
    expect(consent.reportNameEnabled, false);

    // Toggling OFF revokes both when only reportName was ON.
    await consent.setReportNameDecision(true);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(analyticsSwitch).value, true);
    await tester.tap(analyticsSwitch);
    await tester.pumpAndSettle();
    expect(consent.enabled, false);
    expect(consent.reportNameEnabled, false);

    // Reset local choice clears both preferences.
    await consent.setDecision(true);
    await consent.setReportNameDecision(true);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Reset local choice'), 150);
    await tester.tap(find.text('Reset local choice'));
    await tester.pumpAndSettle();
    expect(consent.decision, isNull);
    expect(consent.enabled, false);
    expect(consent.reportNameEnabled, false);
    expect(SettingsRegistry.search('analytics').map((e) => e.id),
        contains('analytics_privacy'));
  });
}
