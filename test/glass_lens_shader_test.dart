import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/widgets/glass_lens_backdrop.dart';

const _w = 360;
const _h = 64;
const _rect = Rect.fromLTWH(0, 0, 360, 64);

ui.Image _testBackdrop(double shift) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final paint = Paint()
    ..shader = const LinearGradient(
      colors: [Color(0xFF15223F), Color(0xFF11545B), Color(0xFF401A50)],
    ).createShader(_rect);
  canvas.drawRect(_rect, paint);
  paint
    ..shader = null
    ..color = const Color(0xFFE2EFFF)
    ..strokeWidth = 1.7;
  for (var x = -_h; x < _w + _h; x += 16) {
    canvas.drawLine(Offset(shift + x, 0), Offset(shift + x + _h, _h.toDouble()), paint);
  }
  for (var y = 2; y < _h; y += 8) {
    canvas.drawLine(Offset(0, y.toDouble()), Offset(_w.toDouble(), y.toDouble()), paint);
  }
  final picture = recorder.endRecording();
  final image = picture.toImageSync(_w, _h);
  picture.dispose();
  return image;
}

ui.Image _lens(ui.FragmentProgram program, ui.Image backdrop) {
  final shader = program.fragmentShader()
    ..setFloat(0, _w.toDouble())
    ..setFloat(1, _h.toDouble())
    ..setFloat(2, 0)
    ..setImageSampler(0, backdrop);
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(_rect, Paint()..shader = shader);
  final picture = recorder.endRecording();
  final image = picture.toImageSync(_w, _h);
  picture.dispose();
  shader.dispose();
  return image;
}

Future<Uint8List> _pixelBytes(ui.Image image) async =>
    (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
        .buffer.asUint8List();

double _signal(Uint8List a, Uint8List b, {required int from, required int to}) {
  var difference = 0;
  var count = 0;
  for (var y = from; y < to; y++) {
    for (var x = 60; x < _w - 60; x++) {
      final i = 4 * (x + _w * y);
      for (var c = 0; c < 3; c++) {
        difference += (a[i + c] - b[i + c]).abs();
        count++;
      }
    }
  }
  return difference / count;
}

Future<void> _comparison(ui.Image a, ui.Image b, int sample) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const panel = Rect.fromLTWH(12, 12, 360, 64);
  canvas.drawColor(const Color(0xFF101423), BlendMode.src);
  for (final (image, dy) in [(a, 0.0), (b, 84.0)]) {
    canvas.save();
    canvas.translate(0, dy);
    canvas.clipRRect(RRect.fromRectAndRadius(panel, const Radius.circular(32)));
    canvas.drawImage(image, panel.topLeft, Paint());
    canvas.restore();
  }
  final picture = recorder.endRecording();
  final image = picture.toImageSync(_w + 24, 172);
  final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  await File('build/glass-lens/reference-$sample.png')
      .writeAsBytes(png.buffer.asUint8List());
  image.dispose();
  picture.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('the runtime shader bends the grid at the rim but leaves center clear',
      () async {
    final program = await ui.FragmentProgram.fromAsset(glassLensAsset);
    final render = Platform.environment['RENDER_GLASS_LENS'] == '1';
    if (render) await Directory('build/glass-lens').create(recursive: true);
    for (var sample = 0; sample < 2; sample++) {
      final backdrop = _testBackdrop(sample * 6.0);
      final lens = _lens(program, backdrop);
      final raw = await _pixelBytes(backdrop);
      final bent = await _pixelBytes(lens);
      expect(_signal(raw, bent, from: 3, to: 13), greaterThan(12));
      expect(_signal(raw, bent, from: 24, to: 40), lessThan(4));
      if (render) await _comparison(backdrop, lens, sample);
      lens.dispose();
      backdrop.dispose();
    }
  });
}
