import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/widgets/player_status_text.dart';

void main() {
  testWidgets('Inline lyrics fade only on a new line, skipping stale seek previews', (tester) async {
    Future<void> show(String text, int line, {bool reduced = false}) =>
        tester.pumpWidget(MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: InlineLyricStatus(text, line: line, waveActive: false),
          ),
        ));

    await show('Opening line', 0);
    await show('Same line updated', 0);
    expect(find.text('Opening line'), findsNothing);
    expect(find.text('Same line updated'), findsOneWidget);

    await show('Next line', 1);
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Same line updated'), findsOneWidget);
    expect(find.text('Next line'), findsOneWidget);

    await show('Seek destination', 7);
    expect(find.text('Same line updated'), findsNothing);
    expect(find.text('Seek destination'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 320));
    expect(find.text('Next line'), findsNothing);

    await show('Reduced motion line', 8, reduced: true);
    expect(find.byType(AnimatedSwitcher), findsNothing);
    expect(find.text('Reduced motion line'), findsOneWidget);
  });
}
