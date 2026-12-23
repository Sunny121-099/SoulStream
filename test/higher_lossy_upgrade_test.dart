import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/higher_lossy_upgrade.dart';
import 'package:soulstream/services/youtube_public_client.dart';

void main() {
  const video = 'abcdefghijk';
  final candidate = (uri: Uri.https('test.googlevideo.com','/audio'),
    bitrate: 178000, codec: 'opus');

  testWidgets('no badge until native sink confirms actual bitrate, cancel restores labels', (tester) async {
    int step = 0;
    final calls = <String>[];
    final job = HigherLossyUpgrade(resolve: (_) async => candidate, send: (m,args) async {
      calls.add(m);
      if (m=='higherLossyCapability') return {'eligible':true};
      if (m=='higherLossyStatus' && step>0) return {'active':true,'codec':'Opus','bitrate':172000};
      return {};
    });
    await job.start(videoId: video,session: 3,originalBitrate:130000,eligible:()=>true);
    expect(job.codec,isNull);
    await tester.pump(const Duration(milliseconds:400));
    expect(job.codec,isNull);
    step=1;
    await tester.pump(const Duration(milliseconds:400));
    expect(job.codec,'Opus');
    expect(job.bitrate,172000);
    job.cancel();
    expect(job.codec,isNull);
    expect(job.bitrate,isNull);
    expect(calls,contains('cancelHigherLossy'));
    job.dispose();
  });

  testWidgets('native rejection and stale song never activate', (tester) async {
    var active=true;
    final pending=Completer<ResolvedAudio>();
    final calls=<String>[];
    final job=HigherLossyUpgrade(resolve: (_) => pending.future,send:(m,a) async {
      calls.add(m);
      return {'eligible':true};
    });
    final work=job.start(videoId: video,session: 3,originalBitrate:130000,eligible:()=>active);
    await tester.pump();
    active=false;
    job.cancel();
    pending.complete(candidate);
    await work;
    expect(calls,isNot(contains('prepareHigherLossy')));
    expect(job.codec,isNull);
    job.dispose();
  });

  testWidgets('ineligible Low/room/network/no improvement has no prepare', (tester) async {
    final calls=<String>[];
    var resolved=0;
    final job=HigherLossyUpgrade(resolve: (_) async { resolved++; return candidate; },send:(m,a) async {
      calls.add(m);
      return {'eligible':false};
    });
    await job.start(videoId: video,session: 3,originalBitrate:130000,eligible:()=>false);
    expect(calls,isEmpty);
    await job.start(videoId: video,session: 3,originalBitrate:130000,eligible:()=>true);
    expect(resolved,0);
    expect(calls,isNot(contains('prepareHigherLossy')));
    job.dispose();
  });

  testWidgets('403 or incorrect native codec/bitrate is never shown', (tester) async {
    for (final status in [{'reason':'HTTP 403'}, {'active':true,'codec':'FLAC','bitrate':178000},
      {'active':true,'codec':'Opus','bitrate':130000}]) {
      final job=HigherLossyUpgrade(resolve: (_) async=>candidate,send:(m,a) async {
        if(m=='higherLossyCapability') return {'eligible':true};
        if(m=='higherLossyStatus') return status;
        return {};
      });
      await job.start(videoId:video,session:3,originalBitrate:130000,eligible:()=>true);
      await tester.pump(const Duration(milliseconds:400));
      expect(job.codec,isNull);
      expect(job.busy,isFalse);
      job.dispose();
    }
  });
}
