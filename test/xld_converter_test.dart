import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/screens/audio_converter_screen.dart';
import 'package:soulstream/services/xld_converter.dart';

void main() {
  test('XldFormat exposes expected extensions, labels, and FFmpeg codec args', () {
    expect(XldFormat.alac.ext, 'm4a');
    expect(XldFormat.alac.codecArgs, ['-c:a', 'alac']);
    expect(XldFormat.flac.ext, 'flac');
    expect(XldFormat.flac.codecArgs, ['-c:a', 'flac', '-compression_level', '8']);
    expect(XldFormat.wav.ext, 'wav');
    expect(XldFormat.wav.codecArgs, ['-c:a', 'pcm_s24le']);
    expect(XldFormat.mp3.ext, 'mp3');
    expect(XldFormat.mp3.codecArgs, ['-c:a', 'libmp3lame', '-q:a', '0']);
    expect(XldFormat.aac.ext, 'm4a');
    expect(XldFormat.aac.codecArgs, ['-c:a', 'aac', '-b:a', '256k']);
    expect(XldFormat.opus.ext, 'opus');
    expect(XldFormat.opus.codecArgs, ['-c:a', 'libopus', '-b:a', '192k']);
    expect(kXldInputExtensions, containsAll(['flac', 'm4a', 'wav', 'aiff', 'ape', 'wv', 'mp3']));
  });

  testWidgets('AudioConverterScreen renders all format chips and updates selection', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AudioConverterScreen()));
    expect(find.text('Audio Converter'), findsOneWidget);
    expect(find.text('Pick & Convert Audio File'), findsOneWidget);
    for (final fmt in XldFormat.values) {
      expect(find.text(fmt.label), findsOneWidget);
    }
    final flacChip = find.widgetWithText(ChoiceChip, XldFormat.flac.label);
    await tester.tap(flacChip);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(flacChip).selected, isTrue);
  });
}
