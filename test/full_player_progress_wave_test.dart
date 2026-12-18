import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/widgets/track_slider.dart';

class _RailCanvas implements Canvas {
  final rails = <RRect>[];
  final waves = <Rect>[];

  @override
  void drawRRect(RRect rrect, Paint paint) => rails.add(rrect);

  @override
  void drawPath(Path path, Paint paint) => waves.add(path.getBounds());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('only played audio has a wave; buffered audio stays flat',
      (tester) async {
    Widget screen(double played) => MaterialApp(
          home: Scaffold(
            body: TrackSlider(
              position: played,
              buffered: 80,
              maximum: 100,
              playing: true,
              enabled: true,
              onSeek: (_) {},
            ),
          ),
        );

    _RailCanvas paintWave() {
      final painter = tester
          .widget<CustomPaint>(find.descendant(
            of: find.byKey(const ValueKey('playback_wave')),
            matching: find.byType(CustomPaint),
          ).first)
          .painter!;
      final canvas = _RailCanvas();
      painter.paint(canvas, const Size(300, 54));
      return canvas;
    }

    await tester.pumpWidget(screen(43));
    await tester.pump(const Duration(milliseconds: 500));
    final canvas = paintWave();
    expect(canvas.waves, isNotEmpty);
    expect(canvas.waves.every((wave) => wave.right <= 129), isTrue);
    expect(canvas.rails.map((rail) => rail.right), [300, 240, 129]);
    expect(canvas.rails[0].height, canvas.rails[1].height);

    await tester.pumpWidget(screen(0));
    final empty = paintWave();
    expect(empty.waves, isEmpty);
    expect(empty.rails.map((rail) => rail.right), [300, 240]);
  });
}
