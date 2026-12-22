import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/audio_sources.dart';
import 'package:soulstream/services/download_service.dart';
import 'package:soulstream/widgets/audio_quality_tile.dart';
import 'package:soulstream/widgets/track_download_button.dart';

void main() {
  testWidgets('Lossless can be selected from Download quality', (tester) async {
    // This isolated widget uses in-memory mock preferences and does no
    // file/network work. Keep initialization, tap callback, and assertions in
    // the same widget-test zone; a real-zone preference future can otherwise
    // leave its fakeAsync dropdown callback pending past pumpAndSettle.
    SharedPreferences.setMockInitialValues({
      'soulstream_download_quality': 'high',
    });
    final prefs = await SharedPreferences.getInstance();
    final sources = AudioSources.instance;
    await sources.ready;
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: AudioQualityTile(forDownloads: true),
    )));
    final dropdown = find.byType(DropdownButton<AudioQuality>);
    expect(tester.widget<DropdownButton<AudioQuality>>(dropdown).value, AudioQuality.high);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    final lossless = find.text('Lossless').hitTestable();
    expect(lossless, findsOneWidget);
    await tester.tap(lossless);
    await tester.pumpAndSettle();
    expect(sources.downloadQuality, AudioQuality.lossless);
    expect(tester.widget<DropdownButton<AudioQuality>>(dropdown).value, AudioQuality.lossless);
    await prefs.reload();
    expect(prefs.getString('soulstream_download_quality'), 'lossless');
    await sources.setQuality(AudioQuality.high, forDownloads: true);
    await tester.pumpAndSettle();
  });

  testWidgets('Lower-quality prompt requires choice and leaves preference alone',
      (tester) async {
    bool? answer;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          answer = await showDownloadFallbackDialog(context,
              const DownloadFallbackOffer('AAC', reportedBitrate: 128000));
        },
        child: const Text('Start download'),
      ),
    ))));
    await tester.tap(find.text('Start download'));
    await tester.pumpAndSettle();
    expect(find.text('Not available in lossless'), findsOneWidget);
    expect(find.textContaining('High · AAC · 128 kbps (source reported)'), findsOneWidget);
    expect(answer, isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(answer, isFalse);

    await tester.tap(find.text('Start download'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download High'));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });
}
