import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/widgets/liquid_glass.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('glass selection has an opaque high-contrast alternative', () {
    expect(LiquidGlassTreatment.resolve(enabled: false, highContrast: false),
        LiquidGlassTreatment.original);
    expect(LiquidGlassTreatment.resolve(enabled: true, highContrast: false),
        LiquidGlassTreatment.glass);
    expect(LiquidGlassTreatment.resolve(enabled: true, highContrast: true),
        LiquidGlassTreatment.opaque);
  });

  test('performance skips only the optional glass backdrop', () {
    expect(LiquidGlassTreatment.backdropEnabled(
      LiquidGlassTreatment.original, performance: true), isTrue);
    expect(LiquidGlassTreatment.backdropEnabled(
      LiquidGlassTreatment.glass, performance: false), isTrue);
    expect(LiquidGlassTreatment.backdropEnabled(
      LiquidGlassTreatment.glass, performance: true), isFalse);
    expect(LiquidGlassTreatment.backdropEnabled(
      LiquidGlassTreatment.opaque, performance: false), isFalse);
  });

  testWidgets('progressive backdrop keeps the edge sharp and blurs the body',
      (tester) async {
    final boundary = GlobalKey();
    Future<(double, double)> render({
      required bool progressive,
      required bool performance,
      LiquidGlassTreatment treatment = LiquidGlassTreatment.glass,
    }) async {
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: boundary,
            child: SizedBox(
              width: 144,
              height: 80,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const CustomPaint(painter: _StripePainter()),
                  ClipRect(
                    child: LiquidGlassBackdrop(
                      treatment: treatment,
                      progressive: progressive,
                      performance: performance,
                      sigma: 6,
                      originalSigma: 10,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      final contrast = await tester.runAsync(() async {
        final box = boundary.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final image = await box.toImage();
        try {
          final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          int red(int x, int y) => bytes.getUint8((y * image.width + x) * 4);
          double atRow(int y) {
            var total = 0;
            for (var x = 27; x < 111; x += 12) {
              total += (red(x, y) - red(x + 6, y)).abs();
            }
            return total / 7;
          }
          return (atRow(3), atRow(54));
        } finally {
          image.dispose();
        }
      });
      return contrast!;
    }

    final uniform = await render(progressive: false, performance: false);
    expect((uniform.$1 - uniform.$2).abs(), lessThan(45));

    final normal = await render(progressive: true, performance: false);
    expect(normal.$1 - normal.$2, greaterThan(80));
    expect(find.byType(BackdropFilter), findsNWidgets(4));

    final fast = await render(progressive: true, performance: true);
    expect(fast.$1 - fast.$2, greaterThan(30));
    expect(fast.$2, greaterThan(normal.$2));
    expect(find.byType(BackdropFilter), findsNWidgets(2));

    await render(progressive: false, performance: true);
    expect(find.byType(BackdropFilter), findsNothing);

    await render(
      progressive: true,
      performance: false,
      treatment: LiquidGlassTreatment.original,
    );
    expect(find.byType(BackdropFilter), findsOneWidget);

    await render(
      progressive: true,
      performance: false,
      treatment: LiquidGlassTreatment.opaque,
    );
    expect(find.byType(BackdropFilter), findsNothing);
  });

  test('glass sub-options persist independently of the parent', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences.instance;
    await prefs.init();
    expect(prefs.glassPerformance, isFalse);
    expect(prefs.glassProgressiveBlur, isTrue);
    await prefs.setGlassPerformance(true);
    await prefs.setGlassProgressiveBlur(false);
    await prefs.setLiquidGlass(false);
    await prefs.init();
    expect(prefs.liquidGlass, isFalse);
    expect(prefs.glassPerformance, isTrue);
    expect(prefs.glassProgressiveBlur, isFalse);
  });

  test('the appearance switch is saved', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences.instance;
    await prefs.init();
    expect(prefs.liquidGlass, isFalse);
    await prefs.setLiquidGlass(true);
    await prefs.init();
    expect(prefs.liquidGlass, isTrue);
    await prefs.setLiquidGlass(false);
    await prefs.init();
    expect(prefs.liquidGlass, isFalse);
  });
}

class _StripePainter extends CustomPainter {
  const _StripePainter();

  @override
  void paint(Canvas canvas, Size size) {
    for (var x = 0; x < size.width; x += 6) {
      canvas.drawRect(
        Rect.fromLTWH(x.toDouble(), 0, 6, size.height),
        Paint()..color = x % 12 == 0 ? Colors.white : Colors.black,
      );
    }
  }

  @override
  bool shouldRepaint(_StripePainter oldDelegate) => false;
}
