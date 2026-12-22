import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/widgets/glass_overlays.dart';
import 'package:soulstream/widgets/liquid_glass.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Anchored card is bounded and its last row wins over the dock', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    int selected = 0, dock = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Stack(children: [
      Navigator(onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (context) =>
        Scaffold(body: Align(alignment: const Alignment(.8, .0), child: Builder(
          builder: (anchor) => IconButton(icon: const Icon(Icons.more_vert),
            tooltip: 'Three dots', onPressed: () => showSoulGlassAnchored<void>(
              context: context, anchorContext: anchor, builder: (sheet) =>
                ListView(shrinkWrap: true, children: [
                  for (int i = 0; i < 12; i++)
                    ListTile(title: Text('Action $i'), onTap: () {
                      selected = i; Navigator.pop(sheet);
                    }),
                ]),
            )),
        ))))),
      Positioned(bottom: 0, left: 0, right: 0, height: 100,
        child: Material(child: InkWell(onTap: () => dock++, child: const Text('Dock')))),
    ]))));
    await tester.tap(find.byTooltip('Three dots'));
    await tester.pumpAndSettle();
    final card = tester.getRect(find.byType(SoulGlassSurface));
    expect(card.left, greaterThanOrEqualTo(8));
    expect(card.right, lessThanOrEqualTo(352));
    expect(card.bottom, lessThanOrEqualTo(472));
    await tester.scrollUntilVisible(find.text('Action 11'), 240,
      scrollable: find.byType(Scrollable));
    await tester.tap(find.text('Action 11'));
    await tester.pumpAndSettle();
    expect(selected, 11);
    expect(dock, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Account-style card is centered and high contrast uses opaque material', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(highContrast: true),
        child: child!,
      ),
      home: Scaffold(body: Builder(builder: (context) => Center(child: TextButton(
        onPressed: () => showSoulGlassCentered<void>(context, (dialog) =>
          ListTile(title: const Text('Account action'), onTap: () => Navigator.pop(dialog))),
        child: const Text('Account'),
      )))),
    ));
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    final card = tester.getRect(find.byType(SoulGlassSurface));
    expect(card.center.dy, closeTo(300, 2));
    expect(find.byType(LiquidGlassRim), findsNothing);
    final backdrop = tester.widget<LiquidGlassBackdrop>(find.byType(LiquidGlassBackdrop));
    expect(backdrop.treatment, LiquidGlassTreatment.opaque);
    await tester.tap(find.text('Account action'));
    await tester.pumpAndSettle();
    expect(find.byType(SoulGlassSurface), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
