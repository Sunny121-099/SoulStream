import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/widgets/track_slider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await WeatherAtmosphere.instance.ready;
  });

  testWidgets('Full player waves move at zero progress and resume on expansion',
      (tester) async {
    const key = ValueKey('wave-frame');
    Future<void> showSlider({
      bool expanded = true,
      bool playing = true,
      bool reducedMotion = false,
      bool seekable = true,
    }) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(disableAnimations: reducedMotion),
            child: TickerMode(
              enabled: expanded,
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: 320,
                  child: TrackSlider(
                    position: 0,
                    maximum: seekable ? 180000 : 1,
                    playing: playing,
                    enabled: seekable,
                    onSeek: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));
    }

    Future<List<int>> pixels() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
      final frame = await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final data = await image.toByteData();
          return data!.buffer.asUint8List();
        } finally {
          image.dispose();
        }
      });
      return frame!;
    }

    Future<bool> moves() async {
      final first = await pixels();
      await tester.pump(const Duration(milliseconds: 240));
      return !listEquals(first, await pixels());
    }

    await showSlider(expanded: false);
    expect(await moves(), isFalse);
    await showSlider(seekable: false);
    expect(await moves(), isTrue);
    await showSlider();
    expect(await moves(), isTrue);
    await showSlider(playing: false);
    expect(await moves(), isFalse);
    await showSlider(reducedMotion: true);
    expect(await moves(), isFalse);
    await showSlider();
    expect(await moves(), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
