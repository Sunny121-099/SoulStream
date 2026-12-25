import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../lib/services/soul_color_mode.dart';

double contrast(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  return l1 >= l2 ? (l1 + .05) / (l2 + .05) : (l2 + .05) / (l1 + .05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Original is untouched, midnight colors meet WCAG text contrast', () {
    final base = ThemeData.dark(useMaterial3: true).copyWith(
      scaffoldBackgroundColor: Colors.black,
      colorScheme: const ColorScheme.dark(
        primary: Colors.white, surface: Color(0xFF141418),
      ),
    );
    expect(SoulPalette.apply(base, SoulColorMode.original), same(base));
    final midnight = SoulPalette.apply(base, SoulColorMode.midnightAura);
    expect(midnight.scaffoldBackgroundColor, SoulPalette.background);
    expect(midnight.extension<SoulPalette>()?.midnight, true);
    expect(midnight.colorScheme.primary, SoulPalette.accent);
    for (final c in [SoulPalette.background, SoulPalette.surface, SoulPalette.elevated]) {
      expect(contrast(midnight.colorScheme.onSurface, c), greaterThan(4.5));
      expect(contrast(midnight.colorScheme.onSurfaceVariant, c), greaterThan(4.5));
      expect(contrast(midnight.colorScheme.primary, c), greaterThan(4.5));
    }
    expect(contrast(midnight.colorScheme.onPrimary, midnight.colorScheme.primary),
      greaterThan(4.5));
  });

  test('preference is original on fresh install, persists and reverts', () async {
    SharedPreferences.setMockInitialValues({});
    final pref = SoulColorPreference();
    await pref.init();
    expect(pref.value, SoulColorMode.original);
    expect(await pref.select(SoulColorMode.midnightAura), isTrue);
    final restored = SoulColorPreference();
    await restored.init();
    expect(restored.value, SoulColorMode.midnightAura);
    expect(await restored.select(SoulColorMode.original), isTrue);
    await pref.init();
    expect(pref.value, SoulColorMode.original);
    pref.dispose();
    restored.dispose();
  });

  testWidgets('Appearance tile switches on a narrow static reduced-motion view and returns',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final pref = SoulColorPreference();
    await tester.binding.setSurfaceSize(const Size(320, 640));
    final key = GlobalKey();
    final base = ThemeData.dark(useMaterial3: true).copyWith(
      scaffoldBackgroundColor: Colors.black,
      colorScheme: const ColorScheme.dark(primary: Colors.white, surface: Color(0xFF141418)),
    );
    await tester.pumpWidget(ValueListenableBuilder<SoulColorMode>(
      valueListenable: pref,
      builder: (_, mode, child) => MaterialApp(
        theme: SoulPalette.apply(base, mode),
        themeAnimationDuration: Duration.zero,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: RepaintBoundary(key: key,
          child: Scaffold(
            appBar: AppBar(title: const Text('Appearance')),
            body: Builder(builder: (context) => DecoratedBox(
              decoration: BoxDecoration(
                gradient: SoulPalette.enabled(context) ? SoulPalette.aura : null,
              ),
              child: ListView(padding: const EdgeInsets.all(12), children: [
                Material(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(24),
                  child: SoulColorModeTile(preference: pref),
                ),
                const SizedBox(height: 20),
                const Text('Preview colors'),
                const SizedBox(height: 8),
                Material(color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  child: ListTile(
                    leading: Icon(Icons.music_note, color: Theme.of(context).colorScheme.primary),
                    title: const Text('Music card'),
                    subtitle: const Text('Readable in either palette'),
                  ),
                ),
              ]),
            )),
          ),
        ),
      ),
    ));
    expect(find.text('Original'), findsOneWidget);
    expect(Theme.of(tester.element(find.text('Original'))).scaffoldBackgroundColor, Colors.black);
    await tester.tap(find.text('Midnight Aura'));
    await tester.pumpAndSettle();
    expect(pref.value, SoulColorMode.midnightAura);
    expect(Theme.of(tester.element(find.text('Midnight Aura'))).scaffoldBackgroundColor, SoulPalette.background);
    expect(tester.takeException(), isNull);

    if (const bool.fromEnvironment('RENDER_THEME_PREVIEW')) {
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('build/theme-preview/midnight-aura.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await tester.tap(find.text('Original'));
    await tester.pumpAndSettle();
    expect(pref.value, SoulColorMode.original);
    expect(Theme.of(tester.element(find.text('Original'))).scaffoldBackgroundColor, Colors.black);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.binding.setSurfaceSize(null);
    pref.dispose();
  });
}
