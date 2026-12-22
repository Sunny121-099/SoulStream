import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import '../lib/widgets/soulmate_entry.dart';
import '../lib/services/soulmate_firebase_transport.dart';

void main() {
  test('Soulmate cooldown follows the real stored attempt time', () {
    expect(soulmateCooldownSeconds(20000, 10000), 0);
    expect(soulmateCooldownSeconds(20000, 20000), 10);
    expect(soulmateCooldownSeconds(20000, 18001), 9);
    expect(soulmateCooldownSeconds(20000, null), 0);
    expect(soulmateCooldownSeconds(20000, double.nan), 0);
  });

  testWidgets('Settings Soulmate entry and mini badge stay hidden even with injected test config', (tester) async {
    const config = SoulmateFirebaseConfig(
      options: FirebaseOptions(apiKey:'local-test-placeholder',appId:'unused',
        messagingSenderId:'unused',projectId:'demo-soulmate-local'),
      databaseUrl:'https://demo-soulmate-local.asia-southeast1.firebasedatabase.app',
    );
    await tester.pumpWidget(const SoulmateConfigScope(config:config,
      child: MaterialApp(home: Scaffold(body:Column(children:[SoulmateEntry(),SoulmateMiniBadge()])))));
    expect(find.byKey(const ValueKey('settings-soulmate')), findsNothing);
    expect(find.byKey(const ValueKey('soulmate-mini-badge')), findsNothing);
  });

  testWidgets('Connected badge stays compact and uses a heart without clipped activity', (tester) async {
    Future<void> show(SoulmateBadgePresentation badge) => tester.pumpWidget(
        MaterialApp(home: Scaffold(body: Align(alignment: Alignment.topLeft, child: badge))));
    await show(const SoulmateBadgePresentation());
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    expect(find.text('Soulmate'), findsNothing);
    // Flutter's deterministic Ahem test font is deliberately wide.
    // Use a short real action to exercise the full actor + action path.
    await show(const SoulmateBadgePresentation(signal: 'A32 · Seek'));
    expect(find.text('A32 · Seek'), findsOneWidget);
    const longSignal = 'A very long participant name · Pause';
    await show(const SoulmateBadgePresentation(signal: longSignal, maxWidth: 94));
    expect(find.text('Pause'), findsOneWidget);
    expect(find.byTooltip(longSignal), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('unverified release gate fails before Firebase initialization', () async {
    expect(soulmateReleaseGate, false);
    const config = SoulmateFirebaseConfig(
      options: FirebaseOptions(apiKey:'local-test-placeholder',appId:'unused',
        messagingSenderId:'unused',projectId:'demo-soulmate-local'),
      databaseUrl:'https://demo-soulmate-local.asia-southeast1.firebasedatabase.app',
    );
    await expectLater(FirebaseSoulmateTransport.open(config), throwsStateError);
  });
}
