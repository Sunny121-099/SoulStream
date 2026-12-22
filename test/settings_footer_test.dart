import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/screens/settings_screen.dart';
import 'package:soulstream/services/youtube_music_auth.dart';

void main() {
  testWidgets('Footer follows account changes, protects names and pulses once',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final auth = YouTubeMusicAuth();
    await auth.ensureLoaded();
    Future<void> show(bool reduced) => tester.pumpWidget(MaterialApp(
          home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Scaffold(
                  body: ListenableBuilder(
                listenable: auth,
                builder: (_, __) => SettingsFooter(name: auth.listenerName),
              ))),
        ));
    void check(String name) {
      expect(find.bySemanticsLabel('Crafted for $name by Sunny ♡'),
          findsOneWidget);
      expect(find.textContaining('Sharma'), findsNothing);
      expect(find.textContaining('@'), findsNothing);
    }

    await show(false);
    check('you');
    await auth.saveSession(
        cookie: 'SAPISID=fixture', accountName: '  Rohit Sharma  ');
    await tester.pump();
    check('Rohit');
    await auth.saveSession(cookie:'SAPISID=fixture');
    await tester.pump();
    check('Rohit');
    final tween = find.byKey(const ValueKey('Rohit'));
    double scale() => tester
        .widget<Transform>(
            find.descendant(of: tween, matching: find.byType(Transform)))
        .transform
        .storage[0];
    await tester.pump(const Duration(milliseconds: 260));
    expect(scale(), greaterThan(1));
    await tester.pump(const Duration(milliseconds: 390));
    expect(scale(), 1);
    await tester.pump(const Duration(milliseconds: 260));
    expect(scale(), 1);
    await show(true);
    await auth.saveSession(
        cookie: 'SAPISID=new',
        givenName: 'Riya',
        accountName: 'Different Last');
    await tester.pump();
    check('Riya');
    expect(find.byType(TweenAnimationBuilder<double>), findsNothing);
    await auth.saveSession(
        cookie: 'SAPISID=third', accountName: 'private@example.test');
    await tester.pump();
    check('you');
    await auth.saveSession(cookie: 'SAPISID=fourth', accountName: 'Anil Kumar');
    await tester.pump();
    check('Anil');
    await auth.signOut();
    await tester.pump();
    check('you');
  });
}
