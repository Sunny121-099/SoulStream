import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/audio_sources.dart';
import 'package:soulstream/services/higher_lossy_upgrade.dart';
import 'package:soulstream/services/lossless_upgrade.dart';
import 'package:soulstream/services/manual_quality_upgrade.dart';
import 'package:soulstream/services/youtube_public_client.dart';
import 'package:soulstream/widgets/lossless_upgrade_feedback.dart';

const _song = Song(id: 'a', title: 'Recording', artist: 'Artist', album: '',
    imageUrl: '', audioUrl: 'https://example.test/audio',
    youtubeVideoId: 'abcdefghijk', duration: Duration(minutes: 3));
const _notice = ValueKey('lossless_upgrade_notice');
const _menu = ValueKey('lossless_upgrade_menu_tile');

class _CurrentTrack extends ValueNotifier<int> {
  _CurrentTrack() : super(1);
  void pulse() => notifyListeners();
}

Widget _host(ManualQualityUpgrade quality, LosslessUpgradeFeedback feedback,
    _CurrentTrack current, Future<QualityUpgradeResult> Function() run) =>
  MaterialApp(home: Scaffold(body: Builder(builder: (screen) => Column(
    children: [
      const Text('130 kbps'),
      const Text('Lyrics remain in place'),
      TextButton(onPressed: () async {
        feedback.clear();
        await showModalBottomSheet<void>(context: screen,
        builder: (_) => LosslessUpgradeMenuTile(
          quality: quality,
          feedback: feedback,
          onTap: () {
            final track = current.value;
            feedback.request(quality: quality,
              currentChanges: current,
              isCurrent: () => current.value == track,
              run: run);
          },
        ));
        if (screen.mounted) feedback.clear();
      }, child: const Text('Song options')),
    ],
  ))));

ResolvedAudio _candidate(String codec, int bitrate) => (
  uri: Uri.https('test.googlevideo.com', '/$codec-$bitrate'),
  codec: codec, bitrate: bitrate);

Future<void> _menuTap(WidgetTester tester) async {
  await tester.tap(find.text('Song options'));
  await tester.pumpAndSettle();
  expect(tester.widget<ListTile>(find.byKey(_menu)).subtitle, isNull);
  expect(find.text('This song only · Saved quality stays unchanged'), findsNothing);
  await tester.tap(find.byKey(_menu));
  await tester.pump();
}

void _dispose(ManualQualityUpgrade quality, LosslessUpgrade lossless,
    HigherLossyUpgrade higher, LosslessUpgradeFeedback feedback, _CurrentTrack current) {
  feedback.dispose();
  quality.dispose();
  lossless.dispose();
  higher.dispose();
  current.dispose();
}

void main() {
  test('Direct alternatives only use genuine better supported formats', () {
    final opus = _candidate('opus', 180000);
    final lowerOpus = _candidate('opus', 177000);
    final aac = _candidate('mp4a.40.2', 151000);
    expect(rankQualityUpgradeFormats([
      _candidate('aac', 130000), _candidate('aac', 135000),
      _candidate('FLAC', 900000), opus, lowerOpus, aac, opus,
      (uri: Uri.https('untrusted.test', '/x'), bitrate: 500000, codec: 'opus'),
    ], originalBitrate: 130000), [opus, aac]);
    expect(rankQualityUpgradeFormats([lowerOpus, opus], originalBitrate: 130000),
      [opus, lowerOpus]);
  });

  testWidgets('No higher safe route dismisses and can be retried, without lossless-only guidance', (tester) async {
    final current = _CurrentTrack();
    final feedback = LosslessUpgradeFeedback();
    final lossless = LosslessUpgrade(send: (method, _) async => {'maxDepth':16});
    var attempts = 0;
    var failed = false;
    final higher = HigherLossyUpgrade(resolve: (_) async => _candidate('opus', 180000),
      send: (method, _) async {
        if (method == 'higherLossyCapability') return {'eligible':true};
        if (method == 'higherLossyStatus' && failed) return {'reason':'HTTP 403'};
        return {};
      });
    final quality = ManualQualityUpgrade(lossless, higher);
    StreamController<ProviderAudio>? candidates;
    Future<QualityUpgradeResult> run() {
      attempts++;
      final track = current.value;
      candidates = StreamController<ProviderAudio>();
      return quality.start(isCurrent:()=>current.value==track,currentChanges:current,
        runLossless: (_) => lossless.start(song:_song,session:15,duration:_song.duration,
          allowed:true,candidates:()=>candidates!.stream),
        runHigher: (valid,index) async {
          if (index > 0) return false;
          await higher.start(videoId:_song.youtubeVideoId,session:15,
            originalBitrate:130000,eligible:valid);
          return true;
        });
    }
    await tester.pumpWidget(_host(quality,feedback,current,run));
    await _menuTap(tester);
    expect(quality.busy,isTrue);
    expect(find.descendant(of: find.byKey(_menu), matching: find.byKey(_notice)),
        findsOneWidget);
    unawaited(candidates!.close());
    await tester.pump();
    expect(higher.preparing,isTrue);
    expect(find.textContaining('Higher quality unavailable'),findsNothing);
    failed=true;
    await tester.pump(const Duration(milliseconds:500));
    await tester.pump();
    expect(quality.busy,isFalse);
    expect(find.descendant(of: find.byKey(_menu), matching:
        find.text('Higher quality unavailable · Current quality kept')),findsOneWidget);
    expect(find.text('130 kbps',skipOffstage:false),findsOneWidget);
    expect(find.text('Lyrics remain in place',skipOffstage:false),findsOneWidget);
    await tester.pump(const Duration(seconds:1));
    current.pulse();
    await tester.pump(const Duration(milliseconds:1600));
    expect(find.byKey(_notice),findsNothing);
    expect(find.descendant(of:find.byKey(_menu),matching:find.text('Upgrade quality')),findsOneWidget);
    failed=false;
    await tester.tap(find.byKey(_menu));
    await tester.pump();
    expect(attempts,2);
    unawaited(candidates!.close());
    await tester.pump();
    failed=true;
    await tester.pump(const Duration(milliseconds:500));
    await tester.pump();
    expect(find.byKey(_notice),findsOneWidget);
    current.value=2;
    await tester.pump();
    expect(find.byKey(_notice),findsNothing);
    _dispose(quality,lossless,higher,feedback,current);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final format in [('Opus', 'opus', 172000), ('AAC', 'mp4a.40.2', 150000)]) {
    testWidgets('Actual menu verifies ${format.$1} without a configured lossless source', (tester) async {
      final current = _CurrentTrack();
      final feedback = LosslessUpgradeFeedback();
      var losslessCalls=0;
      final lossless=LosslessUpgrade(send: (_,__) async {losslessCalls++; return {};});
      var active=false;
      final calls=<String>[];
      final higher=HigherLossyUpgrade(resolve: (_) async => _candidate(format.$2, format.$3+3000),
        send: (method, _) async {
          calls.add(method);
          if(method=='higherLossyCapability') return {'eligible':true};
          if(method=='higherLossyStatus' && active) return {
            'active':true,'codec':format.$1,'bitrate':format.$3};
          return {};
        });
      final quality=ManualQualityUpgrade(lossless,higher);
      Future<QualityUpgradeResult> run() => quality.start(
        isCurrent:()=>current.value==1,currentChanges:current,
        runLossless: (_) async {}, // No configured direct lossless endpoint.
        runHigher: (valid,index) async {
          await higher.start(videoId:_song.youtubeVideoId,session:15,
            originalBitrate:130000,eligible:valid);
          return true;
        });
      await tester.pumpWidget(_host(quality,feedback,current,run));
      await _menuTap(tester);
      expect(losslessCalls,0);
      expect(higher.preparing,isTrue);
      expect(quality.activeLabel,isNull);
      expect(find.textContaining('Upgraded to'),findsNothing);
      await tester.pump(const Duration(milliseconds:500));
      expect(quality.activeLabel,isNull);
      active=true;
      await tester.pump(const Duration(milliseconds:500));
      await tester.pump();
      final label='${format.$1} · ${format.$3 ~/ 1000} kbps';
      expect(quality.activeLabel,label);
      expect(find.text('Upgraded to $label'),findsOneWidget);
      expect(find.descendant(of:find.byKey(_menu),
        matching:find.text('Upgrade quality')),findsOneWidget);
      expect(find.descendant(of:find.byKey(_menu),matching:find.byKey(_notice)),findsOneWidget);
      expect(tester.widget<ListTile>(find.byKey(_menu)).onTap,isNull);
      expect(calls,isNot(contains('cancelHigherLossy')));
      await tester.pump(const Duration(seconds:3));
      expect(find.byKey(_notice),findsNothing);
      _dispose(quality,lossless,higher,feedback,current);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Failed Opus candidate can fall back to verified higher AAC', (tester) async {
    final current=_CurrentTrack();
    final feedback=LosslessUpgradeFeedback();
    final lossless=LosslessUpgrade(send:(_,__) async=>{});
    String? codec;
    final higher=HigherLossyUpgrade(send:(method,args) async {
      if(method=='higherLossyCapability') return {'eligible':true};
      if(method=='prepareHigherLossy') codec=args['codec'] as String;
      if(method=='higherLossyStatus') return codec=='Opus'
        ? {'reason':'HTTP 403'} : {'active':true,'codec':'AAC','bitrate':151000};
      return {};
    });
    final quality=ManualQualityUpgrade(lossless,higher);
    final attempts=<int>[];
    Future<QualityUpgradeResult> run()=>quality.start(
      isCurrent:()=>current.value==1,currentChanges:current,
      runLossless:(_) async{},
      runHigher:(valid,index) async {
        attempts.add(index);
        await higher.start(videoId:_song.youtubeVideoId,session:15,
          originalBitrate:130000,eligible:valid,resolve:(_) async =>
              index==0 ? _candidate('opus',180000) : _candidate('aac',155000));
        return true;
      });
    await tester.pumpWidget(_host(quality,feedback,current,run));
    await _menuTap(tester);
    await tester.pump(const Duration(milliseconds:500));
    await tester.pump();
    expect(attempts,[0,1]);
    expect(quality.activeLabel,isNull);
    expect(find.textContaining('Higher quality unavailable'),findsNothing);
    await tester.pump(const Duration(milliseconds:500));
    await tester.pump();
    expect(quality.activeLabel,'AAC · 151 kbps');
    expect(find.text('Upgraded to AAC · 151 kbps'),findsOneWidget);
    _dispose(quality,lossless,higher,feedback,current);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('True lossless is preferred if it really activates', (tester) async {
    final current=_CurrentTrack();
    final feedback=LosslessUpgradeFeedback();
    final lossless=LosslessUpgrade(send:(method,_) async {
      if(method=='upgradeCapability') return {'maxDepth':16};
      if(method=='upgradeStatus') {
        return {'active':true,'codec':'FLAC','bitDepth':16,'rate':44100};
      }
      return {};
    });
    final higher=HigherLossyUpgrade();
    final quality=ManualQualityUpgrade(lossless,higher);
    var lossyCalls=0;
    final audio=(uri:Uri.https('example.test','/sample.flac'),source:'Configured',
      codec:'FLAC',bitrate:900000,bitDepth:16,sampleRate:44100);
    final work=quality.start(isCurrent:()=>current.value==1,currentChanges:current,
      runLossless: (_) => lossless.start(song:_song,session:15,duration:_song.duration,
        allowed:true,candidates:()=>Stream.value(audio)),
      runHigher: (_,__) async {lossyCalls++;return false;});
    await tester.pump();
    expect(await work,QualityUpgradeResult.upgraded);
    expect(quality.activeLabel,'Lossless');
    expect(lossyCalls,0);
    _dispose(quality,lossless,higher,feedback,current);
  });

  testWidgets('Manual tap adopts pending automatic work; active quality is never cancelled by retry', (tester) async {
    final current=_CurrentTrack();
    final feedback=LosslessUpgradeFeedback();
    final lossless=LosslessUpgrade();
    final calls=<String>[];
    final higher=HigherLossyUpgrade(resolve:(_)async=>_candidate('opus',180000),
      send:(method,_)async{
        calls.add(method);
        if(method=='higherLossyCapability')return {'eligible':true};
        if(method=='higherLossyStatus')return {'active':true,'codec':'Opus','bitrate':172000};
        return {};
      });
    await higher.start(videoId:_song.youtubeVideoId,session:15,originalBitrate:130000,eligible:()=>true);
    final quality=ManualQualityUpgrade(lossless,higher);
    var routed=0;
    Future<QualityUpgradeResult> run()=>quality.start(
      isCurrent:()=>current.value==1,currentChanges:current,
      runLossless:(_)async{routed++;},runHigher:(_,__)async{routed++;return false;});
    final work=run();
    await tester.pump(const Duration(milliseconds:500));
    expect(await work,QualityUpgradeResult.upgraded);
    expect(await run(),QualityUpgradeResult.alreadyActive);
    expect(routed,0);
    expect(calls,isNot(contains('cancelHigherLossy')));
    _dispose(quality,lossless,higher,feedback,current);
  });

  testWidgets('Late native result after recording changes is cancelled and no stale notice appears', (tester) async {
    final current=_CurrentTrack();
    final feedback=LosslessUpgradeFeedback();
    final pending=Completer<Map>();
    final lossless=LosslessUpgrade();
    final calls=<String>[];
    final higher=HigherLossyUpgrade(resolve:(_)async=>_candidate('opus',180000),
      send:(method,_)async{
        calls.add(method);
        if(method=='higherLossyCapability')return {'eligible':true};
        if(method=='higherLossyStatus')return pending.future;
        return {};
      });
    final quality=ManualQualityUpgrade(lossless,higher);
    Future<QualityUpgradeResult> run()=>quality.start(
      isCurrent:()=>current.value==1,currentChanges:current,
      runLossless:(_)async{},
      runHigher:(valid,index)async{
        await higher.start(videoId:_song.youtubeVideoId,session:15,
          originalBitrate:130000,eligible:valid);
        return true;
      });
    await tester.pumpWidget(_host(quality,feedback,current,run));
    await _menuTap(tester);
    await tester.pump(const Duration(milliseconds:500));
    current.value=2;
    await tester.pump();
    pending.complete({'active':true,'codec':'Opus','bitrate':172000});
    await tester.pump();
    expect(calls,contains('cancelHigherLossy'));
    expect(quality.activeLabel,isNull);
    expect(quality.busy,isFalse);
    expect(find.byKey(_notice),findsNothing);
    _dispose(quality,lossless,higher,feedback,current);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Repeated taps and dismissing the menu never leave a stale notice', (tester) async {
    final current = _CurrentTrack();
    final feedback = LosslessUpgradeFeedback();
    final lossless = LosslessUpgrade();
    final higher = HigherLossyUpgrade();
    final quality = ManualQualityUpgrade(lossless, higher);
    final pending = Completer<QualityUpgradeResult>();
    var attempts = 0;
    await tester.pumpWidget(_host(quality, feedback, current, () {
      attempts++;
      return pending.future;
    }));
    await _menuTap(tester);
    expect(find.descendant(of: find.byKey(_menu), matching: find.byKey(_notice)),
        findsOneWidget);
    expect(tester.widget<ListTile>(find.byKey(_menu)).onTap, isNull);
    await tester.tap(find.byKey(_menu));
    await tester.pump();
    expect(attempts, 1);

    // Pop the same route a user dismisses. No overlay notice remains
    // outside the menu, even when its original task finishes later.
    Navigator.of(tester.element(find.byKey(_menu))).pop();
    await tester.pumpAndSettle();
    pending.complete(QualityUpgradeResult.unavailable);
    await tester.pump();
    expect(find.byKey(_notice), findsNothing);
    await tester.tap(find.text('Song options'));
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(find.byKey(_menu)).subtitle, isNull);
    expect(find.byKey(_notice), findsNothing);
    _dispose(quality, lossless, higher, feedback, current);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
