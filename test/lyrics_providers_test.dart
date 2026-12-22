import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/lyrics_service.dart';

const video = 'a0123456789';
const xml = '<tt><body><div><p begin="0:01.2">'
    '<span begin="00:00:01.200">Blue</span> '
    '<span begin="1.75s">sky</span></p></div></body></tt>';
const lrc = '[00:01.20]Blue sky';
const isrc = 'XYABC1200001';

http.Response json(Object data) => http.Response(jsonEncode(data), 200,
    headers: {'Content-Type': 'application/json; charset=utf-8'});

Future<LyricsResult> load(LyricsService service, {LyricsProvider? only, String id = video}) =>
    service.fetchLyrics(title: 'Clouds', artist: 'Cloud artist', album: 'Sky',
      duration: const Duration(seconds: 172), videoId: id, only: only);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final config = LyricsSourcesConfig.instance;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await config.init();
  });

  test('LRC repeated and enhanced markers never leak into displayed text', () {
    final lines = LyricsService.parseLrc(
      '[00:01.20][00:03.40]Blue [Chorus] 1999 at [12:34]\n'
      '[00:04.00][00:08.00]<00:04.00>Blue <00:04.80>sky\n'
      '[00:09.00] [12:34] (1999) [Verse 1]\n'
      '[00:10.00]<00:11.00>Wrong <00:10.50>order');
    expect(lines.map((l)=>l.timestamp.inMilliseconds),[1200,3400,4000,8000,9000,10000]);
    expect(lines[0].text,'Blue [Chorus] 1999 at [12:34]');
    expect(lines[1].text,lines[0].text);
    expect(lines[2].text,'Blue sky');
    expect(lines[2].hasWordTiming,true);
    expect(lines[2].words.map((w)=>w.timestamp.inMilliseconds),[4000,4800]);
    expect(lines[3].text,'Blue sky');
    expect(lines[3].words,isEmpty,reason:'do not fabricate shifted repeated word offsets');
    expect(lines[4].text,'[12:34] (1999) [Verse 1]');
    expect(lines[5].text,'Wrong order');
    expect(lines[5].words,isEmpty,reason:'invalid word chronology uses line timing only');
  });

  test('Structured provider markers are stripped only with corroborating timing', () {
    final plus = LyricsService.parseLyricsPlus({'lyrics':[{
      'time':1200,'text':'[00:01.20]<00:01.20>Blue <00:01.75>sky [Chorus]',
      'syllabus':[
        {'time':1200,'text':'<00:01.20>Blue '},
        {'time':1750,'text':'<00:01.75>sky [Chorus]'},
      ],
    }]});
    expect(plus.syncedLines.single.text,'Blue sky [Chorus]');
    expect(plus.syncedLines.single.words.map((w)=>w.timestamp.inMilliseconds),[1200,1750]);
    expect(plus.syncedLines.single.hasWordTiming,true);
    final ttml = LyricsFormats.ttml(
      '<tt><body><p begin="00:00:01.200"><span begin="00:00:01.200">'
      '&lt;00:00:01.200&gt;Blue </span><span begin="00:00:01.750">'
      '&lt;00:00:01.750&gt;sky</span></p></body></tt>');
    expect(ttml.syncedLines.single.text,'Blue sky');
    expect(ttml.syncedLines.single.words.map((w)=>w.timestamp.inMilliseconds),[1200,1750]);
    expect(ttml.plainLyrics,'Blue sky');
    final literal = LyricsService.normalizeTimedLine(const LyricLine(
      timestamp:Duration(seconds:1),text:'[12:34] at <12:34.5> (1999)'));
    expect(literal.text,'[12:34] at <12:34.5> (1999)');
  });

  test('Unison wrapped ELRC with an offset and closing stamp stays clean', () {
    const raw = '<00:29.95>Mai <00:30.18>piche <00:30.59>tere <00:31.00>awaan <00:33.31>';
    final data = LyricsResult(provider: LyricsProvider.unison, isSynced: true,
      syncedLines: const [LyricLine(timestamp: Duration(milliseconds: 29900),
        text: raw, words: [LyricWord(timestamp: Duration(milliseconds: 29900), text: raw)])]);
    final line = LyricsService.normalizeTimedResult(data).syncedLines.single;
    expect(line.text, 'Mai piche tere awaan');
    expect(line.timestamp.inMilliseconds, 29900);
    expect(line.hasWordTiming, true);
    expect(line.words.map((w) => w.timestamp.inMilliseconds), [29950, 30180, 30590, 31000]);
    expect(line.words.map((w) => w.text).join(), line.text);
  });

  test('Previously stored LRCLIB repeated timestamps are recovered, not displayed', () {
    final old = LyricsResult(provider:LyricsProvider.lrclib,
      match:LyricsMatch.recording,isSynced:true,syncedLines:const[
        LyricLine(timestamp:Duration(milliseconds:1200),text:'[00:03.40]Blue sky'),
      ]);
    final repaired = LyricsService.normalizeTimedResult(old);
    expect(repaired.provider,LyricsProvider.lrclib);
    expect(repaired.match,LyricsMatch.recording);
    expect(repaired.syncedLines.map((l)=>l.timestamp.inMilliseconds),[1200,3400]);
    expect(repaired.syncedLines.map((l)=>l.text),['Blue sky','Blue sky']);
    expect(repaired.syncedLines.every((l)=>l.words.isEmpty),true);
  });

  test('All eleven sources are selectable and legacy settings migrate', () async {
    expect(config.enabled, hasLength(11));
    SharedPreferences.setMockInitialValues({
      'lyrics_sources_order_v1': ['lrclibSearch','lrclibExact','lyricsPlus'],
      'lyrics_sources_enabled_v1': ['lrclibSearch'],
    });
    await config.init();
    expect(config.order.first, LyricsProvider.lrclib);
    expect(config.order.toSet(), hasLength(11));
    expect(config.enabled, isNot(contains(LyricsProvider.lyricsPlus)));
    expect(config.enabled, contains(LyricsProvider.biniLyrics));
  });

  for (final provider in LyricsProvider.values) {
    test('Decodes ${provider.label} into player lyrics', () async {
      final requests = <Uri>[];
      String? captionId;
      String? tabId;
      final service = LyricsService(
        client: MockClient((req) async {
          final url = req.url;
          requests.add(url);
          switch (url.host) {
            case 'lrc.red':
              if (url.path == '/s/$isrc.ttml') return http.Response(xml, 200);
              return json({'hits': [
                {'isrc': 'BADAA1234567','artist':'Another','title':'Clouds','duration':172},
                {'isrc': isrc,'artist':'Cloud artist','title':'Clouds','duration':172},
              ]});
            case 'lyrics-api.binimum.org':
              return json({'results': [
                {'lyricsUrl':'https://lrc.red/s/$isrc.ttml','duration':172,'timing_type':'word'},
              ]});
            case 'api.betterlyrics.org':
              return json({'ttml':xml});
            case 'lyrics-api.boidu.dev':
              return json({'lyrics':'<QrcInfos><Lyric_1 LyricContent="[1200,800]Blue (1200,550)sky(1750,250)"/></QrcInfos>'});
            case 'lyricsplus.binimum.org':
              return http.Response('offline', 503);
            case 'lyricsplus.prjktla.my.id':
              return json({'lyrics': [
                {'time':1200, 'text':'Blue sky', 'syllabus': [
                  {'text':'Blue ','time':1200}, {'text':'sky','time':1750},
                ]},
              ]});
            case 'unison.betterlyrics.org':
              return json({'success':true, 'data': {
                'lyrics':xml,'format':'ttml','videoId':video,
                'submitter':{'displayName':'Curator','keyId':'abc'},
              }});
            case 'lyrics.kugou.com':
              if (url.path == '/search') {
                return json({'candidates':[
                  {'id':'7','accesskey':'example','song':'Clouds','singer':'Cloud artist','duration':172000},
                ]});
              }
              return json({'content':base64Encode(utf8.encode(lrc))});
            case 'lrclib.net':
              if (url.path == '/api/get') return http.Response('',404);
              return json([
                {'trackName':'Clouds','artistName':'Other','syncedLyrics':'[00:01]Other'},
                {'trackName':'Clouds','artistName':'Cloud artist','syncedLyrics':lrc},
              ]);
            case 'genius.com':
              if (url.path.endsWith('-lyrics')) {
                return http.Response('<div data-lyrics-container="true">Blue <a>sky</a><br>Clouds</div>',200);
              }
              return json({'response':{'sections':[{'hits':[{'result':{
                'title':'Clouds','primary_artist':{'name':'Cloud artist'},
                'url':'https://genius.com/Cloud-artist-clouds-lyrics',
              }}]}]}});
          }
          return http.Response('',404);
        }),
        captions: (id) async {
          captionId = id;
          return LyricsResult(isSynced:true, syncedLines:LyricsService.parseLrc(lrc));
        },
        music: (path,fields) async {
          if (path == 'next') {
            captionId = fields['videoId'] as String;
            return json({'tabs':[
              {'tabRenderer':{'title':'Related','endpoint':{'browseEndpoint':{'browseId':'XYZ'}}}},
              {'tabRenderer':{'title':'Lyrics','endpoint':{'browseEndpoint':{'browseId':'MPLY123'}}}},
            ]});
          }
          tabId = fields['browseId'] as String;
          return json({'timedLyricsData':[
            {'lyricLine':'Blue sky','cueRange':{'startTimeMilliseconds':'1200'}},
          ]});
        },
      );
      final result = await load(service, only: provider);
      expect(result.provider, provider);
      if (provider == LyricsProvider.genius) {
        expect(result.plainLyrics,'Blue sky\nClouds');
        expect(result.isSynced,isFalse);
        return;
      }
      expect(result.syncedLines.single.text,'Blue sky');
      expect(result.syncedLines.single.timestamp.inMilliseconds,1200);
      if (provider.index < 6) {
        expect(result.syncedLines.single.words.last.timestamp.inMilliseconds,1750);
      }
      if (provider == LyricsProvider.unison) {
        expect(result.credit,'Curator');
        expect(result.authorLink?.path,'/curator/abc');
      }
      if (provider == LyricsProvider.betterLyrics) {
        expect(requests.single.queryParameters,{'s':'Clouds','a':'Cloud artist','al':'Sky','d':'172'});
      }
      if (provider == LyricsProvider.youtubeMusic) expect(tabId,'MPLY123');
      if (provider == LyricsProvider.youtubeMusic || provider == LyricsProvider.youtubeCaptions) {
        expect(captionId,video);
        expect(requests,isEmpty);
      }
    });
  }

  test('Compact alternate is existing exact-recording data only, never a new fetch', () async {
    const candidate = LyricsResult(isSynced:true, syncedLines:[
      LyricLine(timestamp:Duration(seconds:1),text:'Exact video line'),
    ]);
    final requests = <Uri>[];
    final captionsCalls = <String>[];
    final service = LyricsService(captions:(id) async {
      captionsCalls.add(id);
      return candidate;
    }, client:MockClient((request) async {
      requests.add(request.url);
      if (request.url.host == 'lrc.red') {
        if (request.url.path.endsWith('.ttml')) return http.Response(xml,200);
        return json({'hits':[{'isrc':isrc,'title':'Clouds',
          'artist':'Cloud artist','duration':172}]});
      }
      if (request.url.host == 'lrclib.net') {
        return json({'trackName':'Clouds','artistName':'Cloud artist',
          'duration':172,'syncedLyrics':'[00:01.20]Different recording'});
      }
      return http.Response('missing',404);
    }));
    final first = await load(service, only:LyricsProvider.lrcRed);
    expect(first.needsCredit,true);
    expect(first.compactPreview,isNull);
    final initialRequests = requests.length;
    await load(service, only:LyricsProvider.youtubeCaptions, id:'b0123456789');
    expect((await load(service, only:LyricsProvider.lrcRed)).compactPreview,isNull,
        reason:'a different video ID must not fill this compact preview');
    expect(requests.length,initialRequests);
    await load(service, only:LyricsProvider.lrclib);
    expect((await load(service, only:LyricsProvider.lrcRed)).compactPreview,isNull,
        reason:'metadata and duration without a matching timeline do not suffice');
    await load(service, only:LyricsProvider.youtubeCaptions);
    final before = requests.length;
    final result = await load(service, only:LyricsProvider.lrcRed);
    expect(requests.length,before);
    expect(captionsCalls,['b0123456789',video]);
    expect(result.provider,LyricsProvider.lrcRed);
    expect(result.syncedLines.single.text,'Blue sky');
    expect(result.requiredCreditLink?.host,'lrc.red');
    expect(result.compactPreview?.provider,LyricsProvider.youtubeCaptions);
    expect(result.compactPreview?.syncedLines.single.text,'Exact video line');
    expect(result.compactPreview?.needsCredit,false);
    await config.toggle(LyricsProvider.youtubeCaptions);
    expect((await load(service, only:LyricsProvider.lrcRed)).compactPreview,isNull,
        reason:'disabled provider must not reappear');
  });

  test('Video cache separates two different recordings and refuses missing IDs', () async {
    final calls = <String>[];
    final service = LyricsService(captions: (id) async {
      calls.add(id);
      return LyricsResult(plainLyrics:id);
    });
    for (final id in [video,video,'b0123456789','']) {
      final lyrics = await load(service, only: LyricsProvider.youtubeCaptions, id:id);
      expect(lyrics.plainLyrics,id);
    }
    expect(calls, [video,'b0123456789']);
  });

  test('Prefer timing, respect disabled sources and clear stale cache', () async {
    final service = LyricsService(client: MockClient((r) async {
      if (r.url.host == 'lrc.red') return http.Response('invalid',200);
      if (r.url.host == 'api.betterlyrics.org') return json({'ttml':xml});
      if (r.url.host == 'unison.betterlyrics.org') {
        return json({'data':{'lyrics':'Plain','format':'plain'}});
      }
      if (r.url.host == 'lrclib.net') return json({'syncedLyrics':lrc});
      return http.Response('',404);
    }));
    expect((await load(service,id:'')).provider,LyricsProvider.betterLyrics);
    await config.toggle(LyricsProvider.betterLyrics);
    expect((await load(service,id:'')).provider,LyricsProvider.lrclib);
    await config.setPrioritizeSyllable(false);
    expect((await load(service,id:'')).provider,LyricsProvider.unison);
    for (final p in config.enabled.toList()) {
      await config.toggle(p);
    }
    expect((await load(service,id:'')).isEmpty,isTrue);
  });

  Future<void> enable(List<LyricsProvider> selected) async {
    SharedPreferences.setMockInitialValues({
      'lyrics_sources_order_v1': LyricsProvider.values.map((p) => p.name).toList(),
      'lyrics_sources_enabled_v1': selected.map((p) => p.name).toList(),
    });
    await config.init();
  }

  test('A recording match outranks unrelated and unconfirmed word timing', () async {
    await enable([LyricsProvider.betterLyrics, LyricsProvider.unison, LyricsProvider.youtubeCaptions]);
    final service = LyricsService(
      client: MockClient((r) async {
        if (r.url.host == 'api.betterlyrics.org') return json({'ttml': xml});
        return json({'data': {'videoId': 'b0123456789', 'lyrics': xml}});
      }),
      captions: (id) async => LyricsResult(isSynced: true, syncedLines: LyricsService.parseLrc(lrc)),
    );
    final result = await load(service);
    expect(result.provider, LyricsProvider.youtubeCaptions);
    expect(result.match, LyricsMatch.recording);
    expect(result.hasWords, isFalse);
  });

  test('Equal matches prefer word, then line, then plain even after an upstream error', () async {
    await enable([LyricsProvider.lrcRed, LyricsProvider.betterLyrics,
      LyricsProvider.unison, LyricsProvider.youtubeCaptions]);
    for (final response in ['word','line','plain']) {
      LyricsService.clearCache();
      final service = LyricsService(
        client: MockClient((r) async {
          if (r.url.host == 'lrc.red') throw http.ClientException('offline');
          if (r.url.host == 'api.betterlyrics.org') {
            if (response != 'word') return http.Response('missing', 404);
            return json({'title':'Clouds', 'artist':'Cloud artist', 'duration':172, 'ttml':xml});
          }
          return json({'data': {'videoId':video, 'lyrics':'Plain', 'format':'plain'}});
        }),
        captions: (id) async {
          if (response == 'plain') throw StateError('No captions');
          return LyricsResult(isSynced: true, syncedLines: LyricsService.parseLrc(lrc));
        },
      );
      final result = await load(service);
      expect(result.provider, switch (response) {
        'word' => LyricsProvider.betterLyrics,
        'line' => LyricsProvider.youtubeCaptions,
        _ => LyricsProvider.unison,
      });
    }
  });

  test('Fail closed on different edits, artist substrings, album, timing or empty search identity', () async {
    await enable([LyricsProvider.betterLyrics, LyricsProvider.lrclib]);
    for (final mismatch in [
      {'title': 'Clouds (Live)'},
      {'artist': 'Cloud artist tribute'},
      {'duration': 300},
      {'album': 'Acoustic sessions'},
      {'version': 'Radio edit'},
      {'videoId': 'b0123456789'},
    ]) {
      final service = LyricsService(client: MockClient((r) async {
        if (r.url.host == 'api.betterlyrics.org') return json({'ttml': xml, 'metadata': mismatch});
        if (r.url.path == '/api/get') return json({'syncedLyrics':'[03:20.00]Too late'});
        return json([
          {'syncedLyrics':lrc},
          {'trackName':'Clouds (remix)', 'artistName':'Cloud artist', 'syncedLyrics':lrc},
        ]);
      }));
      expect((await load(service)).isEmpty, isTrue, reason: mismatch.toString());
    }
  });

  test('Automatic player rejects anonymous lyrics unless the verified timeline agrees', () async {
    await enable([LyricsProvider.betterLyrics, LyricsProvider.lrclib]);
    const timed = '<tt><body><div><p begin="1s"><span begin="1s">Day </span>'
        '<span begin="2s">one</span></p><p begin="30s">Noon</p>'
        '<p begin="90s">Night</p></div></body></tt>';
    for (final scenario in ['unknown', 'different', 'same']) {
      LyricsService.clearCache();
      final service = LyricsService(client: MockClient((r) async {
        if (r.url.host == 'api.betterlyrics.org') return json({'ttml': timed});
        if (scenario == 'unknown') return http.Response('', 404);
        return json({
          'trackName':'Clouds', 'artistName':'Cloud artist', 'duration':172,
          'syncedLyrics':scenario == 'different'
              ? '[00:01]Day one\n[00:30]Noon\n[01:40]Night'
              : '[00:01]Day one\n[00:30]Noon\n[01:30]Night',
        });
      }));
      final result = await service.fetchLyrics(title: 'Clouds', artist: 'Cloud artist',
          duration: const Duration(seconds: 172), rankByRecording: true);
      expect(result.isEmpty, scenario == 'unknown');
      expect(result.hasWords, scenario == 'same');
      if (scenario == 'different') expect(result.provider, LyricsProvider.lrclib);
    }
  });

  test('Late lyrics from an earlier recording cannot replace or cache over a new request', () async {
    await enable([LyricsProvider.youtubeCaptions]);
    final slow = Completer<LyricsResult>();
    var calls = 0;
    final service = LyricsService(captions: (id) async {
      calls++;
      return calls == 1 ? slow.future : LyricsResult(plainLyrics:'Current $id');
    });
    final first = load(service);
    final next = await load(service, id:'b0123456789');
    expect(next.plainLyrics, 'Current b0123456789');
    slow.complete(const LyricsResult(plainLyrics:'Stale'));
    expect((await first).isEmpty, isTrue);
    expect((await load(service, id:'b0123456789')).plainLyrics, next.plainLyrics);
    expect((await load(service)).plainLyrics, 'Current $video');
    expect(calls, 3);
  });
}
