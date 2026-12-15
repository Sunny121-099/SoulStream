import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/lyrics_appearance.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/lyrics_credit.dart';

void main() {
  testWidgets('Sources changes lyrics style without retrying the provider', (tester) async {
    SharedPreferences.setMockInitialValues({'lyrics_appearance_v1': 'classic'});
    final appearance = LyricsAppearance.instance;
    var providerChanges = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricsCredit(
            const LyricsResult(provider: LyricsProvider.betterLyrics),
            onSelect: (_) => providerChanges++,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Sources'));
    await tester.pumpAndSettle();
    expect(find.text('Retry automatically'), findsOneWidget);
    await tester.tap(find.text('Lyrics Style · Classic'));
    await tester.pumpAndSettle();
    expect(find.text('Lyrics Style'), findsOneWidget);
    expect(find.text('Minimal'), findsOneWidget);
    expect(find.text('Cinematic'), findsOneWidget);
    expect(find.text('Duet'), findsOneWidget);
    await tester.tap(find.text('Karaoke'));
    await tester.pumpAndSettle();
    expect(appearance.value, LyricsStyle.karaoke);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('lyrics_appearance_v1'), 'karaoke');
    expect(providerChanges, 0);
    await tester.tap(find.text('Sources'));
    await tester.pumpAndSettle();
    expect(find.text('Lyrics Style · Karaoke'), findsOneWidget);
  });
}
