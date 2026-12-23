import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/motion_lyric_text.dart';

const fixtureLine = LyricLine(
  timestamp: Duration(seconds: 2),
  text: 'Meet me where the daylight falls',
  words: [
    LyricWord(timestamp: Duration(seconds: 2), text: 'Meet '),
    LyricWord(timestamp: Duration(milliseconds: 2370), text: 'me '),
    LyricWord(timestamp: Duration(milliseconds: 2740), text: 'where '),
    LyricWord(timestamp: Duration(milliseconds: 3180), text: 'the '),
    LyricWord(timestamp: Duration(milliseconds: 3470), text: 'daylight '),
    LyricWord(timestamp: Duration(milliseconds: 4070), text: 'falls'),
  ],
);

const overlayKey = ValueKey('motion_lyric_overlay');

void main() {
  test('Uses exact nonuniform word times, no invented terminal end', () {
    final before = LyricMotionFrame.at(
        fixtureLine, const Duration(milliseconds: 1999));
    expect(before.hasActive, isFalse);
    final first = LyricMotionFrame.at(
        fixtureLine, const Duration(milliseconds: 2185));
    expect(first.firstActive, 0);
    expect(first.lastActive, 0);
    expect(first.progress, closeTo(.5, .001));
    final next = LyricMotionFrame.at(
        fixtureLine, const Duration(milliseconds: 2370));
    expect(next.firstActive, 1);
    expect(next.progress, 0);
    final last = LyricMotionFrame.at(
        fixtureLine, const Duration(seconds: 6));
    expect(last.lastActive, 5);
    expect(last.hasEnd, isFalse);
    expect(last.progress, 1);
  });

  test('Equal-time syllable groups are emphasized together', () {
    const duplicate = LyricLine(
      timestamp: Duration.zero,
      text: 'Shimmer',
      words: [
        LyricWord(timestamp: Duration.zero, text: 'Shim'),
        LyricWord(timestamp: Duration.zero, text: 'mer'),
        LyricWord(timestamp: Duration(seconds: 1), text: ''),
      ],
    );
    final frame = LyricMotionFrame.at(
        duplicate, const Duration(milliseconds: 250));
    expect(frame.firstActive, 0);
    expect(frame.lastActive, 1);
    expect(frame.progress, .25);
  });

  testWidgets('Both modes keep identical row geometry and semantics on seek',
      (tester) async {
    final semantics = tester.ensureSemantics();
    Future<void> set(LyricMotionMode mode, int ms) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 170,
              child: DefaultTextStyle(
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  height: 1.35,
                ),
                child: MotionLyricText(
                  key: const ValueKey('row'),
                  line: fixtureLine,
                  position: Duration(milliseconds: ms),
                  mode: mode,
                  accent: Colors.cyan,
                ),
              ),
            ),
          ),
          backgroundColor: Colors.black,
        ),
      ));
      await tester.pump();
    }

    Size? size;
    for (final mode in LyricMotionMode.values) {
      await set(mode, 2200);
      final initial = tester.widget<CustomPaint>(find.byKey(overlayKey))
          .foregroundPainter! as MotionLyricPainter;
      expect(initial.mode, mode);
      expect(initial.frame.firstActive, 0);
      size ??= tester.getSize(find.byKey(const ValueKey('row')));
      expect(tester.getSize(find.byKey(const ValueKey('row'))), size);
      expect(find.bySemanticsLabel(fixtureLine.text), findsOneWidget);
      await set(mode, 3500);
      final later = tester.widget<CustomPaint>(find.byKey(overlayKey))
          .foregroundPainter! as MotionLyricPainter;
      expect(later.frame.firstActive, 4);
      expect(tester.getSize(find.byKey(const ValueKey('row'))), size);
      await set(mode, 2200);
      final rewound = tester.widget<CustomPaint>(find.byKey(overlayKey))
          .foregroundPainter! as MotionLyricPainter;
      expect(rewound.frame.firstActive, initial.frame.firstActive);
      expect(rewound.frame.progress, initial.frame.progress);
      expect(tester.getSize(find.byKey(const ValueKey('row'))), size);
      expect(tester.takeException(), isNull);
    }
    semantics.dispose();
  });

  testWidgets('Line-only fallback and reduced motion leave text readable',
      (tester) async {
    for (final mode in LyricMotionMode.values) {
      for (final reduce in [false, true]) {
        final line = reduce
            ? fixtureLine
            : const LyricLine(
                timestamp: Duration(seconds: 2),
                text: 'Line timed lyrics only',
              );
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: MotionLyricText(
              line: line,
              position: const Duration(milliseconds: 2500),
              mode: mode,
              accent: Colors.amber,
              reduceMotion: reduce,
            ),
          ),
        ));
        expect(find.byKey(overlayKey), findsNothing);
        expect(find.text(line.text), findsOneWidget);
      }
    }
  });

  testWidgets('Platform reduce motion, wrapped RTL and large text remain safe',
      (tester) async {
    const rtl = LyricLine(
      timestamp: Duration.zero,
      text: 'يا هلا يا نور عيني',
      words: [
        LyricWord(timestamp: Duration.zero, text: 'يا هلا '),
        LyricWord(timestamp: Duration(milliseconds: 450), text: 'يا نور '),
        LyricWord(timestamp: Duration(milliseconds: 900), text: 'عيني'),
      ],
    );
    for (final disable in [false, true]) {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            disableAnimations: disable,
            textScaler: TextScaler.linear(2),
          ),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: SizedBox(
                width: 110,
                child: MotionLyricText(
                  line: rtl,
                  position: const Duration(milliseconds: 500),
                  mode: LyricMotionMode.cinematicFlow,
                  accent: Colors.purple,
                ),
              ),
            ),
          ),
        ),
      ));
      expect(find.byKey(overlayKey), disable ? findsNothing : findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Provider boundary whitespace preserves real word animation',
      (tester) async {
    const padded = LyricLine(
      timestamp: Duration.zero,
      text: 'Hello sky',
      words: [
        LyricWord(timestamp: Duration.zero, text: '  Hello '),
        LyricWord(timestamp: Duration(seconds: 1), text: 'sky   '),
      ],
    );
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: MotionLyricText(
          line: padded,
          position: Duration(milliseconds: 200),
          mode: LyricMotionMode.kinetic,
          accent: Colors.cyan,
        ),
      ),
    ));
    final overlay = tester.widget<CustomPaint>(find.byKey(overlayKey))
        .foregroundPainter! as MotionLyricPainter;
    expect(overlay.line.words.map((word) => word.text).join(), padded.text);
    expect(overlay.frame.firstActive, 0);
    expect(overlay.frame.progress, .2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Bounded interpolation never invents a word or runs when paused',
      (tester) async {
    Future<void> set(bool playing, {int ms = 2370, double speed = 4}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MotionLyricText(
            line: fixtureLine,
            position: Duration(milliseconds: ms),
            mode: LyricMotionMode.kinetic,
            accent: Colors.cyan,
            playing: playing,
            playbackSpeed: speed,
          ),
        ),
      ));
      await tester.pump();
    }
    LyricMotionFrame frame() =>
        (tester.widget<CustomPaint>(find.byKey(overlayKey))
            .foregroundPainter! as MotionLyricPainter).frame;
    await set(true);
    final initial = frame();
    expect(initial.firstActive, 1);
    expect(initial.progress, 0);
    await tester.pump(const Duration(milliseconds: 40));
    expect(frame().progress, greaterThan(0));
    expect(frame().firstActive, 1);
    await tester.pump(const Duration(milliseconds: 300));
    expect(frame().firstActive, 1);
    expect(frame().progress, lessThan(1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await set(false);
    expect(frame().firstActive, 1);
    expect(frame().progress, 0);
    await tester.pump(const Duration(milliseconds: 300));
    expect(frame().progress, 0);
    await set(true, ms: 2000, speed: .5);
    expect(frame().firstActive, 0);
    await tester.pump(const Duration(milliseconds: 80));
    expect(frame().progress, greaterThan(0));
    expect(frame().progress, lessThan(.2));
    await set(false, ms: 2000);
  });

  testWidgets('Paints distinct motion frames and rewinds deterministically',
      (tester) async {
    final boundaryKey = GlobalKey();
    Future<List<int>> snapshot(LyricMotionMode mode, int ms) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: RepaintBoundary(
              key: boundaryKey,
              child: ColoredBox(
                color: Colors.black,
                child: SizedBox(
                  width: 290,
                  child: DefaultTextStyle(
                    style: const TextStyle(color: Colors.white, fontSize: 27),
                    child: MotionLyricText(
                      line: fixtureLine,
                      position: Duration(milliseconds: ms),
                      mode: mode,
                      accent: Colors.orange,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      return (await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
        image.dispose();
        return bytes;
      }))!;
    }
    final kineticStart = await snapshot(LyricMotionMode.kinetic, 2370);
    final kineticLater = await snapshot(LyricMotionMode.kinetic, 2510);
    final cinematic = await snapshot(LyricMotionMode.cinematicFlow, 2510);
    final rewind = await snapshot(LyricMotionMode.kinetic, 2370);
    expect(kineticLater, isNot(orderedEquals(kineticStart)));
    expect(cinematic, isNot(orderedEquals(kineticLater)));
    expect(rewind, orderedEquals(kineticStart));
    expect(tester.takeException(), isNull);
  });
  
  // Reference frames from the actual Flutter widget, not a reconstructed
  // web/Cairo approximation. The fixed original phrase is test-only.
  testWidgets('Render actual widget reference panel', (tester) async {
    if (!const bool.fromEnvironment('MOTION_RENDER_EVIDENCE')) return;
    final font = File('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf');
    if (font.existsSync()) {
      final bytes = font.readAsBytesSync();
      await tester.runAsync(() async {
        await (FontLoader('MotionEvidence')
              ..addFont(Future.value(bytes.buffer.asByteData())))
            .load();
      });
    }
    final key = GlobalKey();
    final root = Directory('motion-evidence')..createSync(recursive: true);
    final view = tester.view;
    view.devicePixelRatio = 1;
    view.physicalSize = const Size(360, 740);
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);

    Future<void> render(LyricMotionMode mode, int ms, int index) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: key,
            child: Container(
              padding: const EdgeInsets.fromLTRB(24, 54, 24, 30),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xff293850), Color(0xff161c2b), Color(0xff0d1018)],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.graphic_eq_rounded, color: Colors.white70),
                      SizedBox(width: 10),
                      Text('SOULSTREAM / LYRICS',
                          style: TextStyle(color: Colors.white70, fontSize: 10,
                              fontFamily: 'MotionEvidence')),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Text(mode == LyricMotionMode.kinetic ? 'Kinetic' : 'Cinematic Flow',
                      style: const TextStyle(
                          color: Colors.white, fontSize: 23,
                          fontFamily: 'MotionEvidence')),
                  const SizedBox(height: 36),
                  const Text('Let the quiet pull us through',
                      style: TextStyle(color: Colors.white38, fontSize: 21,
                          fontFamily: 'MotionEvidence', height: 1.4)),
                  const SizedBox(height: 24),
                  DefaultTextStyle(
                    style: const TextStyle(color: Colors.white, fontSize: 32,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'MotionEvidence', height: 1.35),
                    child: SizedBox(
                      width: double.infinity,
                      child: MotionLyricText(
                          line: fixtureLine,
                          position: Duration(milliseconds: ms),
                          mode: mode,
                          accent: const Color(0xff88c8ff)),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text('We will carry every light',
                      style: TextStyle(color: Colors.white38, fontSize: 21,
                          fontFamily: 'MotionEvidence', height: 1.4)),
                  const Spacer(),
                  LinearProgressIndicator(value: (ms - 2000) / 2300,
                      minHeight: 3, color: const Color(0xff88c8ff)),
                  const SizedBox(height: 22),
                  const Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    Icon(Icons.skip_previous, color: Colors.white70, size: 29),
                    Icon(Icons.pause_circle_filled, color: Colors.white, size: 49),
                    Icon(Icons.skip_next, color: Colors.white70, size: 29),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.runAsync(() async {
        final layer = key.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final image = await layer.toImage();
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        File('${root.path}/${mode.name}_${index.toString().padLeft(3, '0')}.png')
            .writeAsBytesSync(bytes.buffer.asUint8List());
        image.dispose();
      });
      expect(tester.takeException(), isNull);
    }
    for (final mode in LyricMotionMode.values) {
      for (var i = 0; i < 66; i++) {
        await render(mode, 2000 + i * 33, i);
      }
    }
  });
}
