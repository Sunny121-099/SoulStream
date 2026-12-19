import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/widgets/queue_player_style.dart';

void main() {
  test('queue palette follows the artwork while controls remain bright', () {
    const red = Color(0xFFB51C34);
    const blue = Color(0xFF4941B5);
    final redSurface = queueArtworkGradient(red, red).colors[1];
    final blueSurface = queueArtworkGradient(blue, blue).colors[1];
    expect(redSurface, isNot(blueSurface));
    expect(queueControlAccent(red).computeLuminance(),
        greaterThan(redSurface.computeLuminance()));
  });

  testWidgets('queue pill toggles and distinguishes selected state', (tester) async {
    var selected = false;
    const accent = Color(0xFFC7B8FF);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (_, setState) => QueueModePill(
        label: 'AutoPlay', icon: Icons.all_inclusive_rounded, accent: accent,
        selected: selected, onPressed: () => setState(() => selected = !selected),
      ),
    ))));
    final pill = find.byType(IconButton);
    expect(tester.widget<IconButton>(pill).isSelected, isFalse);
    await tester.tap(find.byTooltip('AutoPlay'));
    await tester.pump();
    expect(tester.widget<IconButton>(pill).isSelected, isTrue);
    expect(tester.widget<IconButton>(pill).style!.backgroundColor!.resolve({}), accent);
  });

  testWidgets('queue fade is removed in high contrast', (tester) async {
    Widget surface(bool highContrast) => MaterialApp(home: MediaQuery(
      data: MediaQueryData(highContrast: highContrast),
      child: const QueueBottomFade(child: SizedBox.square(dimension: 100)),
    ));
    await tester.pumpWidget(surface(false));
    expect(find.byType(ShaderMask), findsOneWidget);
    await tester.pumpWidget(surface(true));
    expect(find.byType(ShaderMask), findsNothing);
  });
}
