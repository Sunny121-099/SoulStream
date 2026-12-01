import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/widgets/track_slider.dart';

void main() {
  testWidgets('Animated track slider seeks and remains accessible',
      (tester) async {
    final seeks = <double>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TrackSlider(
          position: 20000,
          maximum: 100000,
          playing: true,
          enabled: true,
          onSeek: seeks.add,
        ),
      ),
    ));
    final slider = find.byType(Slider);
    expect(tester.widget<Slider>(slider).semanticFormatterCallback!(62000),
        '1 minutes 2 seconds');
    await tester.tapAt(tester.getCenter(slider));
    await tester.pump();
    expect(seeks, hasLength(1));
    expect(seeks.single, closeTo(50000, 500));
  });
}
