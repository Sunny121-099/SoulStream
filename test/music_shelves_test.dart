import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/home_recommendations.dart';
import 'package:soulstream/widgets/music_shelves.dart';

void main() {
  testWidgets('Mood covers and Show all use existing mood selections', (tester) async {
    SharedPreferences.setMockInitialValues({});
    HomeMood? chosen;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: SingleChildScrollView(child: SizedBox(width: 310,
        child: MusicShelves(tracks: const [], onMood: (mood) => chosen = mood))),
    )));
    await tester.tap(find.text('Energy'));
    expect(chosen, HomeMood.energize);
    await tester.tap(find.text('Show all'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.spa_outlined).last);
    await tester.pumpAndSettle();
    expect(chosen, HomeMood.chill);
    expect(tester.takeException(), isNull);
  });
}
