import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/weather_mood.dart';
import 'package:soulstream/services/soul/ranking.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/widgets/cloudy_night.dart';
import 'package:soulstream/widgets/soul_discovery_view.dart';

// Display fixture only. Titles/credits transcribed from the Android #307 Home
// accessibility dump. IDs are test indexes and never go to a music service.
const tracks = [
  ('Jiya (Acoustic)', 'Anubha Bajaj'),
  ('Tu hai kahan', 'AUR'),
  ('Alfaaz', 'Hamza Malik'),
  ('Shattered Glass and Wine Stains', 'Lumivox'),
  ('Midnight Memory', 'Forrest Rose'),
  ('The Lights Are Still On', 'Ryzen'),
  ('Where I Found Myself', 'August Church'),
  ('Wasta E Mera', 'Asa Singh Mastana'),
];

SoulPage demo({bool empty = false}) {
  if (empty) return const SoulPage({});
  SoulPick item(int id, String why) => SoulPick(
    YouTubeVideoItem(
      videoId: '$id',
      title: tracks[id].$1,
      channelTitle: tracks[id].$2,
      thumbnailUrl: '',
    ),
    why,
  );
  return SoulPage({
    SoulShelf.mix: [
      item(1, 'In your likes'),
      item(0, 'From “Tu hai kahan” radio'),
      item(2, 'From your listening'),
      item(3, 'From your listening'),
    ],
    SoulShelf.time: [
      item(6, 'From your listening'),
      item(4, 'In your likes'),
      item(7, 'In your likes'),
    ],
    SoulShelf.location: [item(5, 'In your likes')],
  }, anchor: 'AUR');
}

Future<void> fonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    final root = Platform.environment['FLUTTER_ROOT'];
    if (root == null) return;
    for (final family in ['Roboto', 'MaterialIcons']) {
      final loader = FontLoader(family);
      for (final file
          in family == 'Roboto'
              ? ['Roboto-Regular.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf']
              : ['MaterialIcons-Regular.otf']) {
        final data = File('$root/bin/cache/artifacts/material_fonts/$file');
        if (data.existsSync())
          loader.addFont(Future.value(ByteData.sublistView(data.readAsBytesSync())));
      }
      await loader.load();
    }
  });
}

void main() {
  testWidgets('Soul location controls stay visible with populated music and after denial',
      (tester) async {
    var calls = 0;
    Future<void> show({bool enabled = false, bool busy = false,
        bool recommendations = true, String? error}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SoulDiscoveryView(
            moment: SoulMoment(DateTime(2026, 12, 22, 12)),
            page: demo(), loading: false, reduced: true,
            enabled: recommendations,
            artwork: (_, __) => const SizedBox(),
            menu: (_) => const SizedBox(), play: (_, __) {},
            chat: () {}, retry: () {},
            locate: () => calls++,
            locationEnabled: enabled, locationBusy: busy,
            locationError: error,
            locationLabel: recommendations ? 'Enable location' : 'Enable Soul recommendations',
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    await show();
    expect(find.byKey(const Key('soul_location_permission_card')), findsOneWidget);
    await tester.tap(find.text('Enable location'));
    expect(calls, 1);
    await show(error: 'Location unavailable. Retry.');
    expect(find.text('Location unavailable. Retry.'), findsOneWidget);
    await tester.tap(find.text('Enable location'));
    expect(calls, 2);
    await show(busy: true);
    expect(tester.widget<FilledButton>(find.ancestor(of: find.text('Enable location'), matching: find.byWidgetPredicate((w) => w is FilledButton))).onPressed, isNull);
    await show(enabled: true);
    expect(find.byKey(const Key('soul_location_permission_card')), findsNothing);
    expect(find.byTooltip('Refresh location'), findsOneWidget);
    await tester.tap(find.byTooltip('Refresh location'));
    expect(calls, 3);
    await show(recommendations: false);
    expect(find.text('Enable Soul recommendations'), findsOneWidget);
    await tester.tap(find.text('Enable Soul recommendations'));
    expect(calls, 4);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  final out = Platform.environment['SOUL_RENDER_DIR'];
  for (final (width, height, hour, code, reduce, scale) in [
    (320, 700, 8, 0, true, 1.0),
    (390, 844, 19, 63, false, 1.0),
    (480, 940, 23, 3, true, 1.0),
    (320, 760, 19, 63, true, 1.7),
    (600, 960, 12, 0, false, 1.0),
  ]) {
    testWidgets('Soul at $width, text $scale, reduced $reduce', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width.toDouble(), height.toDouble());
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await fonts(tester);
      final images = <int, ui.Image>{};
      if (out != null) {
        await tester.runAsync(() async {
          for (var i = 0; i < tracks.length; i++) {
            final file = File('$out/tiles/$i.png');
            if (!file.existsSync()) continue;
            final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
            images[i] = (await codec.getNextFrame()).image;
            codec.dispose();
          }
        });
        addTearDown(() {
          for (final image in images.values) {
            image.dispose();
          }
        });
      }
      final key = GlobalKey();
      final at = DateTime(2026, 12, 22, hour);
      final moment = SoulMoment(
        at,
        permitted: true,
        report: WeatherData.fromWmoCode(temperature: 21, code: code, cityName: 'Silchar', now: at),
      );
      var chats = 0;
      SoulShelf? started;
      SoulPick? selected;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(useMaterial3: true)
              .copyWith(textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Roboto')),
          debugShowCheckedModeBanner: false,
          home: MediaQuery(
            data: MediaQueryData(
              size: tester.view.physicalSize,
              disableAnimations: reduce,
              textScaler: TextScaler.linear(scale),
            ),
            child: RepaintBoundary(
              key: key,
              child: Scaffold(
                backgroundColor: const Color(0xff101115),
                body: SoulDiscoveryView(
                  page: demo(),
                  moment: moment,
                  loading: false,
                  reduced: reduce,
                  menu: (p) =>
                      IconButton(onPressed: () {}, icon: const Icon(Icons.more_vert_rounded)),
                  artwork: (p, size) {
                    final image = images[int.parse(p.item.videoId)];
                    return image == null
                        ? const ColoredBox(color: Color(0xff4f5162))
                        : RawImage(image: image, fit: BoxFit.cover);
                  },
                  chat: () {
                    chats++;
                  },
                  retry: () {},
                  play: (s, p) {
                    started = s;
                    selected = p;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(find.byType(CloudyNightScene), findsOneWidget);
      if (reduce) {
        expect(
          tester
              .widgetList<AnimatedSwitcher>(find.byType(AnimatedSwitcher))
              .every((w) => w.duration == Duration.zero),
          isTrue,
        );
        expect(tester.binding.transientCallbackCount, 0);
      }
      if (out != null) {
        await tester.runAsync(() async {
          final render = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await render.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$out/Soul-$width-$scale.png').writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.tap(find.text('Chat with Soul AI'));
      expect(chats, 1);
      await tester.tap(find.byKey(const Key('soul_play_mix')));
      expect(started, SoulShelf.mix);
      expect(selected, isNull);
      await tester.ensureVisible(find.text('See all 4'));
      await tester.tap(find.text('See all 4'));
      await tester.pumpAndSettle();
      expect(find.text(tracks[3].$1), findsOneWidget);
      await tester.ensureVisible(find.text('Tu hai kahan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tu hai kahan'));
      expect(selected?.item.channelTitle, 'AUR');
      await tester.scrollUntilVisible(
        find.byKey(const Key('soul_section_weather')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
