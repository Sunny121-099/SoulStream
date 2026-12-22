import 'dart:async';

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/lossless_offer_probe.dart';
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
      if (method == 'upgradeCapability') return {'maxDepth': 16, 'rate': 44100, 'channels': 2};
      if (method == 'upgradeStatus' && playing && live >= 98000) {
        return {'active': true, 'codec': 'FLAC', 'rate': 44100, 'bitDepth': 16};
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
    await tester.pump(const Duration(milliseconds: 450));
    expect(playing, isFalse);
    playing = true;
    await tester.pump(const Duration(milliseconds: 450));
    expect(upgrade.active, isFalse);
    live = 99000;
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    expect(upgrade.active, isTrue, reason: 'Calls $calls, reason ${upgrade.reason}');
    expect(payloads.every((payload) => payload['session'] == 15 && !payload.containsKey('position')), isTrue);
    expect(upgrade.rate, 44100);
    expect(speed, 1.5);
    expect(calls.toSet(), {'upgradeCapability', 'prepareUpgrade', 'upgradeStatus'});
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
      if (method == 'upgradeCapability') return {'maxDepth': 16};
      return {};
    });
    final old = start(upgrade, Stream.fromFuture(ready.future));
    upgrade.cancel();
    ready.complete(audio);
    await old;
    expect(calls, ['upgradeCapability', 'cancelUpgrade']);
    expect(upgrade.active || upgrade.preparing, isFalse);
    upgrade.dispose();
  });

  test('No match, load errors and refused alignment keep the original stream', () async {
    final upgrade = LosslessUpgrade(send: (method, _) async =>
      method == 'upgradeCapability' ? {'maxDepth': 16} :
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

  test('Background availability never starts native decoding until accepted', () async {
    final commands = <String>[];
    final hires = (uri: audio.uri, source: audio.source, codec: audio.codec,
        bitrate: audio.bitrate, bitDepth: 24, sampleRate: 44100);
    final upgrade = LosslessUpgrade(
      probe: (_) async => (codec: 'FLAC', bitDepth: 24, rate: 44100, channels: 2),
      send: (method, args) async {
        commands.add(method);
        if (method == 'upgradeCapability') {
          expect(args['background'], true);
          return {'maxDepth': 24, 'rate': 44100, 'channels': 2};
        }
        if (method == 'prepareUpgrade') expect(args['bitDepth'], 24);
        if (method == 'upgradeStatus') {
          return {'active': true, 'codec': 'FLAC', 'rate': 44100, 'bitDepth': 24};
        }
        return {};
      },
    );
    addTearDown(upgrade.dispose);
    await upgrade.offer(song: recording, session: 15, duration: recording.duration,
        allowed: true, candidates: () => Stream.value(hires));
    expect(upgrade.available, isTrue);
    expect(upgrade.active, isFalse);
    expect(commands, ['upgradeCapability']);
    await upgrade.acceptOffer();
    expect(upgrade.available, isFalse);
    expect(upgrade.active, isTrue);
    expect(upgrade.bitDepth, 24);
    expect(commands, ['upgradeCapability', 'upgradeCapability', 'prepareUpgrade', 'upgradeStatus']);
  });

  test('24-bit offer is rejected on PCM16 or false metadata; no decoder starts', () async {
    var depth = 16;
    var queried = 0;
    final commands = <String>[];
    final upgrade = LosslessUpgrade(
      probe: (_) async {
        queried++;
        return (codec: 'FLAC', bitDepth: 24, rate: 44100, channels: 2);
      },
      send: (method, args) async {
        commands.add(method);
        return {'maxDepth': depth, 'rate': 44100, 'channels': 2};
      },
    );
    addTearDown(upgrade.dispose);
    final hires = (uri: audio.uri, source: audio.source, codec: audio.codec,
        bitrate: audio.bitrate, bitDepth: 24, sampleRate: 44100);
    Future<void> offer(ProviderAudio candidate) => upgrade.offer(song: recording,
        session: 15, duration: recording.duration, allowed: true,
        candidates: () => Stream.value(candidate));
    await offer(hires);
    expect(upgrade.available, false);
    expect(queried, 0);
    depth = 24;
    await offer(audio); // Actual header disagrees with advertised 16-bit.
    expect(upgrade.available, false);
    expect(commands.every((method) => method == 'upgradeCapability'), true);
  });

  test('Cancellation during background header check never creates stale offer', () async {
    final ready = Completer<LosslessGeometry?>();
    final started = Completer<void>();
    final upgrade = LosslessUpgrade(
      probe: (_) { started.complete(); return ready.future; },
      send: (method, args) async => {'maxDepth': 16, 'rate': 44100, 'channels': 2},
    );
    addTearDown(upgrade.dispose);
    final job = upgrade.offer(song: recording, session: 15, duration: recording.duration,
        allowed: true, candidates: () => Stream.value(audio));
    await started.future;
    upgrade.cancel();
    ready.complete((codec: 'FLAC', bitDepth: 16, rate: 44100, channels: 2));
    await job;
    expect(upgrade.available || upgrade.active, false);
  });

  test('Header parser reads actual FLAC depth and refuses mislabeled data', () {
    final bytes = Uint8List(42);
    final data = ByteData.sublistView(bytes);
    data.setUint32(0, 0x664c6143);
    bytes[7] = 34;
    data.setUint32(18, (44100 << 12) | (1 << 9) | (23 << 4));
    expect(readLosslessHeader(bytes),
      (codec: 'FLAC', bitDepth: 24, rate: 44100, channels: 2));
    expect(readLosslessHeader(Uint8List(42)), isNull);
    expect(readLosslessHeader(bytes.sublist(0, 24)), isNull);
  });
}
