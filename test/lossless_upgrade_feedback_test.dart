import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/audio_sources.dart';
import 'package:soulstream/services/lossless_upgrade.dart';
import 'package:soulstream/widgets/lossless_upgrade_feedback.dart';

const _song = Song(id: 'a', title: 'Recording', artist: 'Artist', album: '',
  imageUrl: '', audioUrl: 'https://example.test/audio', duration: Duration(minutes: 4));
const _notice = ValueKey('lossless_upgrade_notice');
const _menu = ValueKey('lossless_upgrade_menu_tile');

class _CurrentTrack extends ValueNotifier<int> {
  _CurrentTrack() : super(1);
  void pulse() => notifyListeners();
}

Widget _host(LosslessUpgrade upgrade, LosslessUpgradeFeedback feedback,
    ValueNotifier<int> current, Future<void> Function() run) => MaterialApp(
  home: Scaffold(body: Builder(builder: (screen) => Column(
    children: [
      const Text('132 kbps'),
      const Text('Lyrics remain in place'),
      TextButton(onPressed: () => showModalBottomSheet<void>(context: screen,
        builder: (_) => LosslessUpgradeMenuTile(
          upgrade: upgrade,
          onTap: () {
            final track = current.value;
            feedback.request(screen, upgrade: upgrade,
              currentChanges: current,
              isCurrent: () => current.value == track,
              run: run);
          },
        )), child: const Text('Song options')),
    ],
  ))),
);

void main() {
  testWidgets('Menu failure dismisses without a playhead change and is retryable', (tester) async {
    final current = _CurrentTrack();
    final feedback = LosslessUpgradeFeedback();
    final upgrade = LosslessUpgrade(send: (method, _) async =>
      method == 'upgradeCapability' ? {'maxDepth': 16} : {});
    var calls = 0;
    StreamController<ProviderAudio>? candidates;
    Future<void> run() {
      calls++;
      candidates = StreamController<ProviderAudio>();
      return upgrade.start(song: _song, session: 15, duration: _song.duration,
        allowed: true, candidates: () => candidates!.stream);
    }

    await tester.pumpWidget(_host(upgrade, feedback, current, run));
    await tester.tap(find.text('Song options'));
    await tester.pumpAndSettle();
    final menu = find.byKey(_menu);
    await tester.tap(menu);
    await tester.pump();
    expect(find.descendant(of: menu, matching: find.text('Checking…')), findsOneWidget);
    expect(find.byKey(_notice), findsOneWidget);
    expect(calls, 1);

    unawaited(candidates!.close());
    await tester.pump();
    expect(upgrade.preparing, isFalse);
    expect(find.descendant(of: menu, matching: find.text('Upgrade quality')), findsOneWidget);
    expect(find.text('Lossless not available'), findsOneWidget);
    expect(find.textContaining('No matching lossless recording'), findsNothing);
    expect(find.text('132 kbps', skipOffstage: false), findsOneWidget);
    expect(find.text('Lyrics remain in place', skipOffstage: false), findsOneWidget);

    // Subsequent player events must not renew already consumed feedback.
    await tester.pump(const Duration(seconds: 1));
    current.pulse(); // Same recording; event cannot extend a consumed notice.
    await tester.pump(const Duration(milliseconds: 1600));
    expect(find.byKey(_notice), findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
    expect(upgrade.reason, isNull);
    expect(upgrade.manualAttempt, isFalse);
    expect(find.descendant(of: menu, matching: find.text('Upgrade quality')), findsOneWidget);

    await tester.tap(menu);
    await tester.pump();
    expect(calls, 2);
    unawaited(candidates!.close());
    await tester.pump();
    expect(find.text('Lossless not available'), findsOneWidget);
    current.value = 2;
    await tester.pump();
    expect(find.byKey(_notice), findsNothing);
    feedback.dispose();
    upgrade.dispose();
    current.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('No configured direct server gives brief Settings guidance without lookup', (tester) async {
    final current = _CurrentTrack();
    final feedback = LosslessUpgradeFeedback();
    var nativeCalls = 0;
    var sourceCalls = 0;
    final upgrade = LosslessUpgrade(send: (method, _) async {
      if (method == 'upgradeCapability') nativeCalls++;
      return {'maxDepth': 16};
    });
    await tester.pumpWidget(_host(upgrade, feedback, current, () => upgrade.start(
      song: _song, session: 15, duration: _song.duration, allowed: true,
      hasDirectSource: () async => false,
      candidates: () {
        sourceCalls++;
        return const Stream<ProviderAudio>.empty();
      })));
    await tester.tap(find.text('Song options'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_menu));
    await tester.pump();
    expect(find.text('No direct lossless source configured\nSettings → Playback → Sources'), findsOneWidget);
    expect(nativeCalls, 0);
    expect(sourceCalls, 0);
    expect(upgrade.preparing, isFalse);
    await tester.pump(const Duration(milliseconds: 3100));
    expect(find.byKey(_notice), findsNothing);
    expect(upgrade.reason, isNull);
    expect(find.descendant(of: find.byKey(_menu), matching: find.text('Upgrade quality')), findsOneWidget);
    feedback.dispose();
    upgrade.dispose();
    current.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Native failure after request returns is still one transient notice', (tester) async {
    final current = _CurrentTrack();
    final feedback = LosslessUpgradeFeedback();
    var failNative = false;
    final upgrade = LosslessUpgrade(send: (method, _) async {
      if (method == 'upgradeCapability') return {'maxDepth': 16};
      if (method == 'upgradeStatus' && failNative) return {'reason': 'Could not align'};
      return {};
    });
    final audio = (uri: Uri.https('example.test', '/sample.flac'), source: 'Configured',
      codec: 'FLAC', bitrate: 900000, bitDepth: 16, sampleRate: 44100);
    await tester.pumpWidget(_host(upgrade, feedback, current, () => upgrade.start(
      song: _song, session: 15, duration: _song.duration, allowed: true,
      candidates: () => Stream.value(audio))));
    await tester.tap(find.text('Song options'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_menu));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(upgrade.preparing, isTrue);
    expect(upgrade.active, isFalse);
    failNative = true;
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('Lossless not available'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(_notice), findsNothing);
    expect(upgrade.reason, isNull);
    expect(find.descendant(of: find.byKey(_menu), matching: find.text('Upgrade quality')), findsOneWidget);
    feedback.dispose();
    upgrade.dispose();
    current.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
