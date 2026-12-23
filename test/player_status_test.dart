import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/widgets/output_controls.dart';
import 'package:soulstream/services/app_haptics.dart';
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

  testWidgets('full-player volume taps pulse only for changed steps, rate limited and opt-out aware',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    const events = EventChannel('com.soulstream.app/media_volume');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    MockStreamHandlerEventSink? sink;
    var level = 7;
    var haptics = 0;
    final haptic = AppHaptics();
    final originalStrength = haptic.strength;
    final originalEnabled = haptic.playerVibration;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics++;
      return null;
    });
    messenger.setMockStreamHandler(events, MockStreamHandler.inline(
      onListen: (_, data) { sink = data; },
      onCancel: (_) { sink = null; },
    ));
    messenger.setMockMethodCallHandler(playerChannel, (call) async {
      final requested = (call.arguments as Map?)?['level'];
      if (requested is int) level = requested;
      return {'level': level, 'max': 15, 'fixed': false, 'route': 'Test device'};
    });
    await haptic.setStrength(HapticStrength.soft);
    await haptic.setPlayerVibration(true);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: OutputControls(
      onPipeline: () {}, leading: const SizedBox(), trailing: const SizedBox(),
    ))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    haptics = 0;

    final slider = find.byType(Slider);
    Future<void> tapAt(double fraction) async {
      final rect = tester.getRect(slider);
      await tester.tapAt(Offset(rect.left + rect.width * fraction, rect.center.dy));
      await tester.pump();
    }
    await tapAt(.2);
    expect(haptics, 1);
    final firstLevel = level;
    await tapAt(.8);
    expect(level, isNot(firstLevel));
    expect(haptics, 1, reason: 'rapid crossing is rate limited');
    await tester.pump(const Duration(milliseconds: 100));
    await tapAt(.4);
    expect(haptics, 2);
    await tester.pump(const Duration(milliseconds: 220));
    await tapAt(.4);
    expect(haptics, 2, reason: 'no pulse for the same rounded device step');

    // A hardware volume update moves the slider but never vibrates.
    level = 11;
    sink!.success(level);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(haptics, 2);
    await haptic.setPlayerVibration(false);
    await tapAt(.2);
    expect(haptics, 2);
    await tester.pumpWidget(const SizedBox());
    await haptic.setPlayerVibration(originalEnabled);
    await haptic.setStrength(originalStrength);
    await tester.pump(const Duration(milliseconds: 100));
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    messenger.setMockMethodCallHandler(playerChannel, null);
    messenger.setMockStreamHandler(events, null);
  });
}
