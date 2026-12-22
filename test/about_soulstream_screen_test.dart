import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/screens/about_soulstream_screen.dart';
import 'package:soulstream/services/settings_registry.dart';

void main() {
  testWidgets('About credits developer and shows installed version; links require a tap',
      (tester) async {
    final opened = <Uri>[];
    var versionCalls = 0;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: AboutSoulStreamScreen(
        loadVersion: () async {
          versionCalls++;
          return '1.0.30305';
        },
        openLink: (uri) async {
          opened.add(uri);
          return true;
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Meet the Developer'), findsOneWidget);
    expect(find.text('Sunny Das'), findsOneWidget);
    expect(find.text('Creator & Developer'), findsOneWidget);
    expect(opened, isEmpty);
    for (final (label, url) in [
      ('GitHub profile', 'https://github.com/Sunny121-099'),
      ('SoulStream source code', 'https://github.com/Sunny121-099/SoulStream'),
      ('Report a bug', 'https://github.com/Sunny121-099/SoulStream/issues/new'),
      ('Privacy & listening context',
        'https://github.com/Sunny121-099/SoulStream#the-listening-experience'),
    ]) {
      final tile = find.text(label);
      await tester.scrollUntilVisible(tile, 100);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(opened.last.toString(), url);
    }
    await tester.scrollUntilVisible(find.text('1.0.30305'), 100);
    expect(find.text('App version'), findsOneWidget);
    expect(find.text('1.0.30305'), findsOneWidget);
    expect(versionCalls, 1);
    expect(opened, hasLength(4));
    expect(find.textContaining('LinkedIn'), findsNothing);
  });

  testWidgets('About handles unavailable version and browser without error',
      (tester) async {
    await tester.pumpWidget(MaterialApp(home: AboutSoulStreamScreen(
      loadVersion: () async => throw StateError('missing version'),
      openLink: (_) async => false,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GitHub profile'));
    await tester.pump();
    expect(find.text('Could not open GitHub. Please try again.'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Unavailable'), 100);
    expect(find.text('Unavailable'), findsOneWidget);
  });

  test('Settings search finds About for creator and bug queries', () {
    for (final query in ['About SoulStream', 'Sunny Das', 'developer', 'report a bug']) {
      expect(SettingsRegistry.search(query).map((entry) => entry.id),
          contains('about_soulstream'));
    }
  });
}
