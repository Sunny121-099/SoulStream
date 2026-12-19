import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/widgets/output_controls.dart';
import 'package:soulstream/widgets/player_status_text.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('format labels use actual codec and bitrate without guessing lossless', () {
    expect(describePlaybackFormat(codec: 'opus', bitrate: 130200),
        'Opus · 130 kbps');
    expect(describePlaybackFormat(codec: 'mp4a.40.2', bitrate: 128000),
        'AAC · 128 kbps');
    expect(describePlaybackFormat(codec: 'flac', bitDepth: 24, sampleRate: 44100),
        'FLAC · 24-bit · 44.1 kHz');
    expect(describePlaybackFormat(), 'Audio format unavailable');
  });

  testWidgets('phone volume events update the slider without waiting for polling',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    const events = EventChannel('com.soulstream.app/media_volume');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    MockStreamHandlerEventSink? sink;
    var level = 7;
    messenger.setMockStreamHandler(events, MockStreamHandler.inline(
      onListen: (_, data) { sink = data; },
      onCancel: (_) { sink = null; },
    ));
    messenger.setMockMethodCallHandler(playerChannel, (_) async => {
      'level': level, 'max': 15, 'fixed': false, 'route': 'Test device',
    });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: OutputControls(
      onPipeline: () {}, leading: const SizedBox(), trailing: const SizedBox(),
    ))));
    await tester.pump();
    expect(tester.widget<Slider>(find.byType(Slider)).value, 7);
    level = 4;
    sink!.success(level);
    await tester.pump();
    await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
    expect(tester.widget<Slider>(find.byType(Slider)).value, 4);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    messenger.setMockMethodCallHandler(playerChannel, null);
    messenger.setMockStreamHandler(events, null);
  });
}
