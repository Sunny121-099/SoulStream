import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/widgets/design_effects.dart';

void main() {
  test('both ends of the shimmer cycle paint only the skeleton base', () {
    for (final width in [40.0, 390.0, 1080.0]) {
      final start = skeletonShimmerGradient(width, 0);
      final middle = skeletonShimmerGradient(width, .5);
      final end = skeletonShimmerGradient(width, 1);
      expect(start.end.resolve(TextDirection.ltr).x, lessThanOrEqualTo(-.999999));
      expect(end.begin.resolve(TextDirection.ltr).x, greaterThanOrEqualTo(.999999));
      expect(middle.begin.resolve(TextDirection.ltr).x, lessThan(0));
      expect(middle.end.resolve(TextDirection.ltr).x, greaterThan(0));
      expect(start.colors.last, end.colors.first);
    }
  });

  testWidgets('Reduce Animation leaves a static skeleton', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MediaQuery(
      data: MediaQueryData(disableAnimations: true),
      child: ShimmerSkeleton(child: SkeletonBox(width: 72, height: 24)),
    )));
    await tester.pump();
    expect(find.byType(ShaderMask), findsNothing);
  });
}
