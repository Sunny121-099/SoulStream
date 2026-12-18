import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/widgets/square_cover_motion.dart';

void main() {
  testWidgets('square artwork smoothly grows and glows without moving layout', (tester) async {
    final scale = find.byKey(const ValueKey('square_player_cover_scale'));
    final glow = find.byKey(const ValueKey('square_player_cover_glow'));
    const coverKey = ValueKey('art');
    double factor() => tester.widget<Transform>(scale).transform.storage[0];
    int shadows() =>
        (tester.widget<DecoratedBox>(glow).decoration as BoxDecoration).boxShadow!.length;
    Future<void> show(bool playing, {bool reduced = false}) => tester.pumpWidget(
      Directionality(textDirection: TextDirection.ltr, child: Center(
        child: SquareCoverMotion(playing: playing, reduceMotion: reduced,
          accent: Colors.orange, child: const SizedBox(key: coverKey, width: 200, height: 200)),
      )),
    );

    await show(false);
    final anchor = tester.getCenter(find.byKey(coverKey));
    expect(factor(), 1);
    expect(shadows(), 1);
    await show(true);
    await tester.pump(const Duration(milliseconds: 220));
    expect(factor(), inExclusiveRange(1, 1.085));
    await tester.pump(const Duration(milliseconds: 240));
    expect(factor(), closeTo(1.085, .0001));
    expect(shadows(), 2);
    expect(tester.getCenter(find.byKey(coverKey)), anchor);
    expect(tester.getSize(find.byKey(coverKey)), const Size(200, 200));

    await show(false);
    await tester.pump(const Duration(milliseconds: 470));
    expect(factor(), 1);
    expect(shadows(), 1);
    await show(true, reduced: true);
    expect(factor(), 1);
    expect(shadows(), 1);
  });
}
