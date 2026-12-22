import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/download_audio_inspection.dart';
import 'fixtures/download_audio_fixture.dart';

void main() {
  test('reads actual FLAC depth/rate and duration; never verifies the master', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final file = await File('${dir.path}/sample.flac').writeAsBytes(fixtureFlac);
    final quality = await inspectDownloadedAudio(file, 'flac');
    expect(quality?.codec, 'FLAC');
    expect(quality?.bitDepth, 24);
    expect(quality?.sampleRate, 48000);
    expect(quality?.duration, const Duration(seconds: 2));
    expect(quality?.bitrate, (fixtureFlac.length - 90) * 4);
    expect(quality?.label, contains('Master unverified'));
    await file.writeAsBytes([0x66, 0x4c, 0x61, 0x43, 0, 0, 0, 0]);
    expect(await inspectDownloadedAudio(file, 'flac'), isNull);
  });

  test('WAV validates structure and flags only credible sampled 24-bit padding', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/sample.wav');
    await file.writeAsBytes(fixtureWav(bits: 24, frames: 4096, padded: true));
    final padded = await inspectDownloadedAudio(file, 'wav');
    expect(padded?.bitDepth, 24);
    expect(padded?.possiblePadding, isTrue);
    expect(padded?.bitrate, 24 * 48000);
    expect(padded?.warning, contains('Possible 16-bit padding'));
    final native = fixtureWav(bits: 24, frames: 4096);
    await file.writeAsBytes(native);
    expect((await inspectDownloadedAudio(file, 'wav'))?.possiblePadding, isFalse);
    ByteData.sublistView(native).setUint32(40, native.length, Endian.little);
    await file.writeAsBytes(native);
    expect(await inspectDownloadedAudio(file, 'wav'), isNull);
  });

  test('ALAC codec config verifies bit depth/rate without claiming original master', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final file = await File('${dir.path}/sample.m4a').writeAsBytes(fixtureAlac);
    final quality = await inspectDownloadedAudio(file, 'm4a');
    expect(quality?.codec, 'ALAC');
    expect(quality?.bitDepth, 24);
    expect(quality?.sampleRate, 48000);
    expect(quality?.duration, const Duration(milliseconds: 20));
    expect(quality?.bitrate, 983 * 400);
    expect(quality?.label, contains('Master unverified'));
  });
}
