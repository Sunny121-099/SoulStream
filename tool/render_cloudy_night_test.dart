import 'dart:ui' as ui;
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/widgets/samsung_weather_canvas.dart';

void main() {
  testWidgets("render actual Home banner", (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      Directory('build/night').createSync(recursive: true);
      final path = '${Platform.environment['FLUTTER_ROOT']!}/bin/cache/artifacts/material_fonts/';
      for (final family in ['Roboto', 'MaterialIcons']) {
        final loader = FontLoader(family);
        for (final file in family == 'Roboto'
            ? [
                'Roboto-Regular.ttf',
                'Roboto-Thin.ttf',
                'Roboto-Bold.ttf',
                'Roboto-Black.ttf'
              ]
            : ['MaterialIcons-Regular.otf']) {
          loader.addFont(Future.value(
              ByteData.sublistView(File(path + file).readAsBytesSync())));
        }
        await loader.load();
      }
    });
    const key = ValueKey('preview');
    final theme = ThemeData.dark(useMaterial3: true);
    await tester.pumpWidget(MaterialApp(
        theme: theme.copyWith(
            textTheme: theme.textTheme.apply(fontFamily: 'Roboto')),
        home: MediaQuery(
            data: MediaQueryData(
                size: Size(390, 844), padding: EdgeInsets.only(top: 28)),
            child: Scaffold(
                body: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                        width: 390,
                        child: RepaintBoundary(
                            key: key,
                            child: SamsungWeatherBanner(
                                onSearch: () {},
                                compactHomeHeader: true,
                                cloudyNightPreview: true))))))));
    await tester.pump();
    final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    // Exactly one 24-second loop at 25 fps. Leave out the repeated last frame.
    for (int i = 0; i < 600; i++) {
      if (i > 0) await tester.pump(const Duration(milliseconds: 40));
      await tester.runAsync(() async {
        final image = await box.toImage(pixelRatio: 3);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('build/night/$i.png').writeAsBytesSync(png!.buffer.asUint8List());
        image.dispose();
      });
    }
    await tester.pumpWidget(const SizedBox());
  });
}
