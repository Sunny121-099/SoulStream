import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/widgets/samsung_weather_canvas.dart';

void main() {
  testWidgets('render twenty-four hourly views using the actual Home banner',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      final root = Platform.environment['FLUTTER_ROOT'];
      if (root == null) return;
      final assets = '$root/bin/cache/artifacts/material_fonts';
      for (final family in ['Roboto', 'MaterialIcons']) {
        final loader = FontLoader(family);
        final names = family == 'Roboto' ? ['Roboto-Regular.ttf', 'Roboto-Bold.ttf',
          'Roboto-Thin.ttf', 'Roboto-Black.ttf'] : ['MaterialIcons-Regular.otf'];
        for (final name in names) {
          final file = File('$assets/$name');
          if (file.existsSync()) {
            loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
          }
        }
        await loader.load();
      }
    });
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Roboto'),
      ),
      home: MediaQuery(
        data: const MediaQueryData(size: Size(1280, 1200), disableAnimations: true),
        child: Scaffold(body: SingleChildScrollView(
          child: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: const Color(0xff0c111a),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(children: [
                  const Text('SoulStream  |  24-hour sky reference',
                      style: TextStyle(fontSize: 22)),
                  const Text('Greenwich sample • 3 March 2026 • UTC • Illustrative landscape'),
                  for (var row = 0; row < 6; row++)
                    Row(children: [
                      for (var column = 0; column < 4; column++)
                        Expanded(child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: SamsungWeatherBanner(
                            onSearch: () {},
                            compactHomeHeader: true,
                            localLakeScene: true,
                            sceneCoordinates: const (latitude: 51.48, longitude: 0.0),
                            sceneClock: () => DateTime.utc(2026, 3, 3, row * 4 + column),
                          ),
                        )),
                    ]),
                ]),
              ),
            ),
          ),
        )),
      ),
    ));
    await tester.pump();
    final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    await tester.runAsync(() async {
      final image = await box.toImage();
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        Directory('build/lake-day').createSync(recursive: true);
        File('build/lake-day/SoulStream-24-Hour-Sky.png')
            .writeAsBytesSync(png!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
    await tester.pumpWidget(const SizedBox());
  });
}
