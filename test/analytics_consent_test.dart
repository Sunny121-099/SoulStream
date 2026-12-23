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
    expect(find.byType(CheckboxListTile), findsNWidgets(2));
    expect(tester.widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
        .every((tile) => tile.value == false), true);
    expect(AnalyticsConsentPrompt.isPresenting, true);
    expect(allow, findsOneWidget);
    expect(deny, findsOneWidget);
    expect(tester.getSize(allow).width, tester.getSize(deny).width);
    expect(consent.enabled, false);
    await tester.pumpWidget(surface());
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsOneWidget);
    await tester.ensureVisible(find.text('Terms & Privacy'));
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
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Allow optional usage & diagnostics'));
    await tester.tap(find.widgetWithText(OutlinedButton, 'Save choices'));
    await tester.pumpAndSettle();
    expect(consent.enabled, true);
    expect(find.byWidgetPredicate((w) => w is AlertDialog), findsNothing);
    await tester.tap(find.text('Play'));
    expect(playPressed, true);
    final restored = AnalyticsConsent();
    await tester.runAsync(() => restored.ready);
    expect(restored.enabled, true);
  });

  for (final analytics in [false, true]) {
    for (final reportName in [false, true]) {
      testWidgets('Independent prompt choices: analytics=$analytics, name=$reportName', (tester) async {
        SharedPreferences.setMockInitialValues({});
        final consent = AnalyticsConsent();
        await consent.ready;
        await tester.pumpWidget(MaterialApp(home: AnalyticsConsentPrompt(
          consent: consent, child: const Scaffold(body: Text('Home')))));
        await tester.pumpAndSettle();
        if (analytics) {
          await tester.tap(find.widgetWithText(CheckboxListTile, 'Allow optional usage & diagnostics'));
          await tester.pump();
        }
        if (reportName) {
          final box = find.widgetWithText(CheckboxListTile, 'Prefer display name in future private bug reports');
          await tester.ensureVisible(box);
          await tester.tap(box);
          await tester.pump();
        }
        expect(consent.enabled, false);
        expect(consent.reportNameEnabled, false);
        await tester.tap(find.widgetWithText(OutlinedButton, 'Save choices'));
        await tester.pumpAndSettle();
        expect(consent.enabled, analytics);
        expect(consent.reportNameEnabled, reportName);
        expect(find.text('Home'), findsOneWidget);
        final restored = AnalyticsConsent();
        await tester.runAsync(() => restored.ready);
        expect(restored.enabled, analytics);
        expect(restored.reportNameEnabled, reportName);
        final prefs = await tester.runAsync(SharedPreferences.getInstance);
        expect(prefs!.getKeys(), {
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
    final analyticsSwitch = find.widgetWithText(SwitchListTile, 'Optional analytics');
    final reportSwitch = find.widgetWithText(SwitchListTile, 'Prefer display name in future private bug reports');
    expect(tester.widget<SwitchListTile>(analyticsSwitch).value, false);
    expect(tester.widget<SwitchListTile>(reportSwitch).value, false);
    await tester.tap(analyticsSwitch);
    await tester.pumpAndSettle();
    expect(consent.enabled, true);
    await tester.ensureVisible(reportSwitch);
    await tester.tap(reportSwitch);
    await tester.pumpAndSettle();
    expect(consent.reportNameEnabled, true);
    await tester.scrollUntilVisible(find.text('Reset local choice'), 150);
    await tester.tap(find.text('Reset local choice'));
    await tester.pumpAndSettle();
    expect(consent.enabled, false);
    expect(consent.decision, isNull);
    expect(consent.reportNameEnabled, true);
    await tester.scrollUntilVisible(find.text('Reset report name preference'), -150);
    await tester.tap(find.text('Reset report name preference'));
    await tester.pumpAndSettle();
    expect(consent.reportNameEnabled, false);
    expect(SettingsRegistry.search('analytics').map((e) => e.id),
        contains('analytics_privacy'));
  });
}
