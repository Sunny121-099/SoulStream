import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/screens/about_soulstream_screen.dart';
import 'package:soulstream/services/settings_registry.dart';

void main() {
  testWidgets('About shows one installed version line and four footer links',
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
    expect(find.text('Meet the Developer'), findsNothing);
    expect(find.text('SoulStream 1.0.30305'), findsOneWidget);
    expect(find.byType(TextButton), findsNWidgets(4));
    expect(find.text('LinkedIn'), findsNothing);
    expect(find.text('Website'), findsNothing);
    expect(find.text('Credits'), findsNothing);
    expect(find.text('Legal'), findsOneWidget);
    expect(opened, isEmpty);
    for (final (label, url) in [
      ('Developer', 'https://github.com/craftedbysunny'),
      ('GitHub', 'https://github.com/craftedbysunny/SoulStream'),
      ('Report a Bug', 'https://github.com/craftedbysunny/SoulStream/issues/new'),
    ]) {
      final tile = find.text(label);
      await tester.scrollUntilVisible(tile, 100);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(opened.last.toString(), url);
    }
    await tester.scrollUntilVisible(find.text('SoulStream 1.0.30305'), 100);
    expect(find.text('SoulStream 1.0.30305'), findsOneWidget);
    expect(versionCalls, 1);
    expect(opened, hasLength(3));
  });

  testWidgets('Legal retains licenses and mandatory source acknowledgements',
      (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(MaterialApp(home:AboutSoulStreamScreen(
      loadVersion:() async=>'test',
      openLink:(url) async { opened.add(url); return true; },
    )));
    await tester.pumpAndSettle();
    final legal = find.text('Legal');
    await tester.scrollUntilVisible(legal,100);
    await tester.ensureVisible(legal);
    await tester.pumpAndSettle();
    await tester.tap(legal);
    await tester.pumpAndSettle();
    expect(find.text('Lyrics sources'),findsOneWidget);
    expect(opened,isEmpty);
    final licenses = find.text('Open-source licenses');
    expect(licenses, findsOneWidget);
    await tester.tap(licenses);
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final lrc = find.text('lrc.red').first;
    await tester.scrollUntilVisible(lrc, 100);
    await tester.ensureVisible(lrc);
    await tester.pumpAndSettle();
    await tester.tap(lrc);
    await tester.pumpAndSettle();
    expect(opened.single.host,'lrc.red');
    final unison = find.text('Unison');
    await tester.scrollUntilVisible(unison, 100);
    await tester.ensureVisible(unison);
    await tester.pumpAndSettle();
    await tester.tap(unison);
    await tester.pumpAndSettle();
    expect(opened.last.host,'unison.betterlyrics.org');
  });

  testWidgets('About handles unavailable version and browser without error',
      (tester) async {
    await tester.pumpWidget(MaterialApp(home: AboutSoulStreamScreen(
      loadVersion: () async => throw StateError('missing version'),
      openLink: (_) async => false,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GitHub'));
    await tester.pump();
    expect(find.text('Could not open the link. Please try again.'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('SoulStream Unavailable'), 100);
    expect(find.text('SoulStream Unavailable'), findsOneWidget);
  });

  testWidgets('Compact footer wraps links without overflow at larger text size',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: SizedBox(
        width: 280,
        child: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: SoulStreamAboutFooter(
            loadVersion: () async => '1.0.319-private-test',
            openLink: (_) async => true,
          ),
        ),
      ))),
    ));
    await tester.pumpAndSettle();
    final header = tester.widget<Text>(
      find.text('SoulStream 1.0.319-private-test'));
    expect(header.maxLines, 1);
    expect(tester.takeException(), isNull);
    expect(find.byType(TextButton), findsNWidgets(4));
    for (final label in ['GitHub', 'Developer', 'Report a Bug', 'Legal']) {
      final button = find.widgetWithText(TextButton, label);
      expect(button, findsOneWidget);
      final size = tester.getSize(button);
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    }
  });

  test('Settings search finds About for creator and bug queries', () {
    for (final query in ['About SoulStream', 'Sunny Das', 'developer', 'report a bug', 'credits', 'lyrics attribution']) {
      expect(SettingsRegistry.search(query).map((entry) => entry.id),
          contains('about_soulstream'));
    }
  });
}
