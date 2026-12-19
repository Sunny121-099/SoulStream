import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/app_logo_service.dart';
import 'package:soulstream/widgets/home_refresh_music.dart';
import 'package:soulstream/widgets/soul_refresh_stage.dart';
import 'package:soulstream/widgets/soulstream_logo.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> mount(
    WidgetTester tester,
    Future<void> Function() refresh, {
    bool reducedMotion = false,
    Color? sky,
  }) => tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reducedMotion),
        child: Scaffold(
          body: SoulRefreshWrapper(
            musicNotes: true,
            homeSkyEdgeColor: sky,
            onRefresh: refresh,
            child: ListView(
              physics: const ClampingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              children: const [SizedBox(height: 900)],
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> pull(
    WidgetTester tester, {
    Duration wait = const Duration(milliseconds: 400),
  }) async {
    final drag = await tester.startGesture(const Offset(200, 30));
    for (var i = 0; i < 7; i++) {
      await drag.moveBy(const Offset(0, 44));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump();
    await drag.up();
    await tester.pump(wait);
  }

  testWidgets('gathers until picks are ready, then reveals once', (
    tester,
  ) async {
    final pending = Completer<void>();
    var calls = 0;
    await mount(tester, () {
      calls++;
      return pending.future;
    });
    await pull(tester);
    expect(calls, 1);
    expect(find.text('Gathering your picks'), findsOneWidget);
    expect(
      tester.widget<SoulStreamLogo>(find.byType(SoulStreamLogo)).showBackdrop,
      isFalse,
    );
    expect(find.byType(HomeMusicRefreshReveal), findsNothing);

    pending.complete();
    await tester.pump();
    expect(find.byType(HomeMusicRefreshReveal), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(HomeMusicRefreshStage), findsNothing);
    expect(find.byType(HomeMusicRefreshReveal), findsNothing);
  });

  testWidgets('quick results start settling without an artificial gathering delay', (tester) async {
    await mount(tester, () async {});
    await pull(tester, wait: const Duration(milliseconds: 100));
    expect(find.text('Gathering your picks'), findsNothing);
    expect(find.byType(HomeMusicRefreshReveal), findsOneWidget);
    // The earlier pump starts the ticker; this advances through the 220 ms settle.
    await tester.pump(const Duration(milliseconds: 235));
    expect(find.byType(HomeMusicRefreshStage), findsNothing);
    expect(find.byType(HomeMusicRefreshReveal), findsNothing);
  });

  testWidgets('Home pull fills the exposed strip with the actual hero sky edge',
      (tester) async {
    const sky = Color(0xff3897da);
    final refresh = Completer<void>();
    await mount(tester, () => refresh.future, sky: sky);
    await pull(tester);
    final strip = find.byKey(const ValueKey('home-refresh-sky'));
    expect(strip, findsOneWidget);
    final decoration = tester.widget<DecoratedBox>(strip).decoration as BoxDecoration;
    expect((decoration.gradient as LinearGradient).colors.last, sky);
    expect(find.text('Gathering your picks'), findsOneWidget);
    refresh.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(strip, findsNothing);
  });

  testWidgets('failure does not show a success reveal', (tester) async {
    final pending = Completer<void>();
    await mount(tester, () => pending.future);
    await pull(tester);
    pending.completeError(StateError('No songs'));
    await tester.pump();
    expect(find.byType(HomeMusicRefreshReveal), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(HomeMusicRefreshStage), findsNothing);
  });

  testWidgets('the app mark follows the selected launcher colors', (
    tester,
  ) async {
    final selected = AppLogoService.currentLogo;
    final original = selected.value;
    addTearDown(() => selected.value = original);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SoulStreamLogo())),
    );
    selected.value = AppLogoService.options[1];
    await tester.pump();
    final icon = tester.widget<SoulStreamLogoIcon>(
      find.byType(SoulStreamLogoIcon),
    );
    expect(icon.option, AppLogoService.options[1]);
    expect(icon.showBackdrop, isFalse);
  });

  testWidgets('reduced motion still refreshes but skips the toss', (
    tester,
  ) async {
    final pending = Completer<void>();
    await mount(tester, () => pending.future, reducedMotion: true);
    await pull(tester);
    expect(find.text('Gathering your picks'), findsOneWidget);
    pending.complete();
    await tester.pump();
    expect(find.byType(HomeMusicRefreshReveal), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(HomeMusicRefreshStage), findsNothing);
  });
}
