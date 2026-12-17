import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/widgets/track_slider.dart';

void main() {
  final wave = find.byKey(const ValueKey('playback_wave'));
  final slider = find.byType(Slider);
  const duration = 180000.0;
  Future<void> show(
    WidgetTester tester, {
    bool reduced = false,
    bool playing = true,
    double position = 90000,
    ValueChanged<double?>? preview,
    ValueChanged<double>? seek,
  }) =>
      tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Scaffold(
              body: Center(
                  child: SizedBox(
            width: 348,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TrackSlider(
                position: position,
                maximum: duration,
                playing: playing,
                enabled: true,
                buffered: 120000,
                onScrub: preview,
                onSeek: seek ?? (v) {},
              ),
              const Text('Next control'),
            ]),
          ))),
        ),
      ));

  // Read real rasterized pixels, including the unplayed and buffered sections.
  Future<Uint8List> pixels(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(wave);
    return (await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return data!.buffer.asUint8List();
    }))!;
  }

  int thickness(Uint8List data, int x) => [
        for (int i = 4 * x + 3; i < data.length; i += 4 * 320)
          if (data[i] > 42) i
      ].length;

  testWidgets(
      'Loop wraps continuously through three cycles including the shadow',
      (tester) async {
    await show(tester);
    await tester.pump();
    final first = await pixels(tester);
    // Both sides of the core must have real wave pixels, not just a thicker track.
    int crests(int y) => [
          for (int x = 22; x < 135; x++)
            if (first[(320 * y + x) * 4 + 3] > 48) x
        ].length;
    expect(crests(20), greaterThan(8));
    expect(crests(33), greaterThan(8));
    for (var i = 0; i < 3; ++i) {
      await tester.pump(const Duration(milliseconds: 850));
      expect(await pixels(tester), isNot(orderedEquals(first)));
      await tester.pump(const Duration(milliseconds: 2550));
      final after = await pixels(tester);
      var diff = 0;
      for (var j = 0; j < first.length; ++j) {
        diff += (first[j] - after[j]).abs();
      }
      expect(diff, lessThan(2000));
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'Paused and near zero keep a thick base. Press swells without layout movement',
      (tester) async {
    await show(tester, position: 1, playing: false);
    final before = await pixels(tester);
    expect(thickness(before, 50), greaterThan(6));
    expect(thickness(before, 300), greaterThan(6));
    final y = tester.getTopLeft(find.text('Next control'));
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    final held = await pixels(tester);
    expect(thickness(held, 300), greaterThan(thickness(before, 300)));
    expect(tester.getTopLeft(find.text('Next control')), y);
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(await pixels(tester), orderedEquals(before));
    expect(tester.getTopLeft(find.text('Next control')), y);
  });

  testWidgets(
      'Reduced motion freezes the wave and responds immediately to cancellation',
      (tester) async {
    final seeks = <double>[];
    await show(tester, reduced: true, seek: seeks.add);
    final before = await pixels(tester);
    await tester.pump(const Duration(milliseconds: 830));
    expect(await pixels(tester), orderedEquals(before));
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await tester.pump();
    expect(thickness(await pixels(tester), 300),
        greaterThan(thickness(before, 300)));
    await gesture.moveBy(const Offset(70, 0));
    await tester.pump();
    await gesture.cancel();
    await tester.pump();
    expect(await pixels(tester), orderedEquals(before));
    expect(seeks, isEmpty);
  });

  for (final reduced in [true, false]) {
    testWidgets(
        'Tap and drag seek once at both ends and middle, reduced=$reduced',
        (tester) async {
      final seeks = <double>[];
      double? preview;
      await show(tester,
          reduced: reduced, preview: (v) => preview = v, seek: seeks.add);
      final rect = tester.getRect(slider);
      expect(rect.height, greaterThanOrEqualTo(48));
      expect(SliderTheme.of(tester.element(slider)).thumbShape,
          SliderComponentShape.noThumb);
      expect(tester.widget<Slider>(slider).semanticFormatterCallback!(90000),
          '1 minutes 30 seconds');
      for (final fraction in [0.0, .5, .9999]) {
        final point = rect.centerLeft + Offset(fraction * rect.width, 0);
        await tester.tapAt(point);
        await tester.pump();
        expect(seeks.single, closeTo(duration * fraction, .5));
        seeks.clear();
        final gesture =
            await tester.startGesture(rect.centerLeft + const Offset(80, 0));
        await gesture.moveTo(point);
        await tester.pump();
        expect(preview, closeTo(duration * fraction, .5));
        expect(tester.widget<Slider>(slider).value,
            closeTo(duration * fraction, .5));
        expect(seeks, isEmpty);
        await gesture.up();
        await tester.pump();
        expect(seeks.single, closeTo(duration * fraction, .5));
        expect(preview, isNull);
        seeks.clear();
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
