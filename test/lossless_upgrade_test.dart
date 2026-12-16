import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/audio_sources.dart';
import 'package:soulstream/services/lossless_upgrade.dart';

void main() {
  const recording = Song(id: 'a', title: 'Recording', artist: 'Artist', album: '',
    imageUrl: '', audioUrl: 'https://example.test/audio', duration: Duration(minutes: 4));
  final audio = (uri: Uri.https('example.test', '/source.flac'), source: 'Configured',
      codec: 'FLAC', bitrate: 900000, bitDepth: 16, sampleRate: 44100);
  Future<void> start(LosslessUpgrade upgrade, Stream<ProviderAudio> candidates) =>
      upgrade.start(song: recording, session: 15, duration: recording.duration,
          allowed: true, candidates: () => candidates);

  testWidgets('Delayed preparation keeps the renderer clock, including seek, pause and speed', (tester) async {
    final stream = StreamController<ProviderAudio>();
    final calls = <String>[];
    final payloads = <Map<String, Object>>[];
    var live = 94000;
    var playing = true;
    var speed = 1.0;
    final upgrade = LosslessUpgrade(send: (method, args) async {
      calls.add(method);
      payloads.add(args);
      if (method == 'upgradeStatus' && playing && live >= 98000) {
        return {'active': true, 'codec': 'FLAC', 'rate': 44100};
      }
      return {};
    });
    addTearDown(upgrade.dispose);
    final job = start(upgrade, stream.stream);
    expect(upgrade.preparing, isTrue);
    await start(upgrade, Stream.value(audio));
    await tester.pump(const Duration(seconds: 4));
    live = 98000;
    playing = false;
    stream.add(audio);
    await tester.pump();
    await job;
    expect(upgrade.active, isFalse);
    expect(calls.where((m) => m == 'prepareUpgrade').length, 1);
    live = 33000;
    speed = 1.5;
    await tester.pump(const Duration(milliseconds: 250));
    expect(playing, isFalse);
    playing = true;
    await tester.pump(const Duration(milliseconds: 250));
    expect(upgrade.active, isFalse);
    live = 99000;
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(upgrade.active, isTrue, reason: 'Calls $calls, reason ${upgrade.reason}');
    expect(payloads.every((payload) => payload['session'] == 15 && !payload.containsKey('position')), isTrue);
    expect(upgrade.rate, 44100);
    expect(speed, 1.5);
    expect(calls.toSet(), {'prepareUpgrade', 'upgradeStatus'});
    upgrade.cancel();
    expect(upgrade.active, isFalse);
    expect(calls.last, 'cancelUpgrade');
    unawaited(stream.close());
  });

  test('Song change invalidates a late candidate without touching the next session', () async {
    final ready = Completer<ProviderAudio>();
    final calls = <String>[];
    final upgrade = LosslessUpgrade(send: (method, _) async {
      calls.add(method);
      return {};
    });
    final old = start(upgrade, Stream.fromFuture(ready.future));
    upgrade.cancel();
    ready.complete(audio);
    await old;
    expect(calls, ['cancelUpgrade']);
    expect(upgrade.active || upgrade.preparing, isFalse);
    upgrade.dispose();
  });

  test('No match, load errors and refused alignment keep the original stream', () async {
    final upgrade = LosslessUpgrade(send: (method, _) async =>
      method == 'upgradeStatus' ? {'reason': 'Could not align'} : {});
    await start(upgrade, const Stream.empty());
    expect(upgrade.reason, contains('No matching'));
    await start(upgrade, Stream.error(StateError('unavailable')));
    expect(upgrade.reason, contains('prepare'));
    await start(upgrade, Stream.value(audio));
    expect(upgrade.reason, 'Could not align');
    expect(upgrade.active || upgrade.preparing, isFalse);
    upgrade.dispose();
  });
}
