import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/widgets/sweet_buttons.dart';

void main() {
  for (final reduce in [false, true]) {
    testWidgets('liquid Like respects reduced motion: $reduce', (tester) async {
      var liked = false;
      await tester.pumpWidget(MaterialApp(home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: StatefulBuilder(builder: (context, setState) =>
          Center(child: SweetHeartButton(
            liquid: true, risingHearts: true, isFavorite: liked,
            onToggle: () => setState(() => liked = !liked),
          )),
        )),
      )));
      final burst = find.byKey(const ValueKey('rising-like-hearts'));
      await tester.tap(find.byTooltip('Favorite'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.byTooltip('Remove favorite'), findsOneWidget);
      expect(burst, reduce ? findsNothing : findsOneWidget);
      await tester.tap(find.byTooltip('Remove favorite'));
      await tester.pump();
      expect(find.byTooltip('Favorite'), findsOneWidget);
      expect(burst, findsNothing);
      await tester.tap(find.byTooltip('Favorite'));
      await tester.pumpAndSettle();
      expect(burst, findsNothing);
    });
  }
}
