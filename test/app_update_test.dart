import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soulstream/services/app_update.dart';
import 'package:soulstream/services/github_repo_identity.dart';

void main() {
  Map<String, Object> release(String tag, {String owner = 'Sunny121-099', String? assetUrl}) => {
        'tag_name': tag,
        'html_url': 'https://github.com/$owner/SoulStream/releases/tag/$tag',
        'assets': [
          {
            'name': 'app-release.apk',
            'browser_download_url': assetUrl ??
                'https://github.com/$owner/SoulStream/releases/download/$tag/app-release.apk',
          },
        ],
      };

  test('compares the installed version and finds the APK on GitHub', () {
    final update = AppUpdate.fromRelease('1.0.9+9', release('v1.0.10'));
    expect(update?.version, '1.0.10');
    expect(update?.apk.pathSegments.last, 'app-release.apk');
    expect(AppUpdate.fromRelease('1.0.10', release('v1.0.10')), isNull);
    expect(AppUpdate.fromRelease('2.0.0', release('v1.10.100')), isNull);
  });

  test('reports current stable release even when the app is newer', () {
    final state = AppUpdate.releaseDetails('1.0.245', release('v1.0.136'));
    expect(state.latestVersion, '1.0.136');
    expect(state.update, isNull);
  });

  test('rejects Preview 216 even when named like a regular release', () async {
    const payload = '{"name":"SoulStream v1.0.137",'
        '"tag_name":"soulstream-preview-216","prerelease":false,'
        '"assets":[{"name":"app-release.apk","browser_download_url":'
        '"https://github.com/Sunny121-099/SoulStream/releases/download/'
        'soulstream-preview-216/app-release.apk"}]}';
    final client = MockClient((request) async {
      expect(request.url, SoulStreamGitHub.latest);
      expect(request.followRedirects,isFalse);
      return http.Response(payload, 200);
    });
    await expectLater(
      http.runWithClient(() => AppUpdate.checkRelease('1.0.245'), () => client),
      throwsA(isA<AppReleaseUnavailable>().having(
        (error) => error.message,
        'message',
        contains('not a regular'),
      )),
    );
  });

  test('rejects release downloads outside the official repository', () {
    expect(
      () => AppUpdate.fromRelease(
        '1.0.9',
        release(
          'v1.0.10',
          assetUrl:
              'https://github.com/other/SoulStream/releases/app-release.apk',
        ),
      ),
      throwsFormatException,
    );
  });

  test('checks the official release page if the GitHub API is rate limited',
      () async {
    final client = MockClient((request) async {
      final url = request.url;
      if (url == SoulStreamGitHub.latest) return http.Response('', 429);
      if (url == SoulStreamGitHub.metadata) return http.Response(jsonEncode({
        'id':1358941411,'name':'SoulStream','full_name':'Sunny121-099/SoulStream',
        'owner':{'id':146862231,'login':'Sunny121-099'}
      }),200);
      expect(request.method, 'HEAD');
      expect(request.followRedirects, isFalse);
      if (url.path.endsWith('/latest')) {
        return http.Response('', 302, headers: {
          'location': '/Sunny121-099/SoulStream/releases/tag/v1.0.10',
        });
      }
      expect(url.path,
          '/Sunny121-099/SoulStream/releases/download/v1.0.10/app-release.apk');
      return http.Response('', 302,headers:{
        'location':'https://release-assets.githubusercontent.com/fixture?sig=test'
      });
    });

    final update = await http.runWithClient(
      () => AppUpdate.check('1.0.9 (9)'),
      () => client,
    );
    expect(update?.version, '1.0.10');
  });

  test('numeric endpoint finds post-rename APK, no old owner query', () async {
    final client=MockClient((req) async {
      expect(req.url,SoulStreamGitHub.latest);
      expect(req.followRedirects,isFalse);
      return http.Response(jsonEncode(release('v1.0.326',owner:'craftedbysunny')),200);
    });
    final update=await http.runWithClient(()=>AppUpdate.check('1.0.325'),()=>client);
    expect(update?.apk.toString(),'https://github.com/craftedbysunny/SoulStream/releases/download/v1.0.326/app-release.apk');
    expect(update?.releasePage.toString(),'https://github.com/craftedbysunny/SoulStream/releases/tag/v1.0.326');
  });

  test('strict APK route rejects impostor owner, repo, version and URL decoration', () {
    const good='https://github.com/craftedbysunny/SoulStream/releases/download/v1.0.10/app-release.apk';
    for(final bad in [
      good.replaceFirst('craftedbysunny','other'),good.replaceFirst('SoulStream','Other'),
      good.replaceFirst('v1.0.10','v1.0.99'),good.replaceFirst('https:','http:'),
      good.replaceFirst('github.com','github.com:444'),good.replaceFirst('github.com','x@github.com'),
      good.replaceFirst('github.com','github.com.evil.test'),'$good?x=1','$good#bad'
    ]) {
      expect(()=>AppUpdate.fromRelease('1.0.9',release('v1.0.10',owner:'craftedbysunny',assetUrl:bad)),
        throwsFormatException,reason:bad);
    }
    expect(()=>AppUpdate.fromRelease('1.0.9',{
      ...release('v1.0.10'),'html_url':'https://evil.test/page'
    }),throwsFormatException);
    expect(()=>AppUpdate.fromRelease('1.0.9',{
      ...release('v1.0.10'),'assets':[
        {'name':'app-release.apk','browser_download_url':good},
        {'name':'app-release.apk','browser_download_url':good}
      ]
    }),throwsFormatException);
  });

  test('API redirect and reclaimed old owner never result in a web download', () async {
    final calls=<Uri>[];
    final client=MockClient((req)async{
      calls.add(req.url);
      expect(req.followRedirects,isFalse);
      if(req.url==SoulStreamGitHub.latest)return http.Response('',301,headers:{
        'location':'https://api.github.com/repos/other/SoulStream/releases/latest'});
      expect(req.url,SoulStreamGitHub.metadata);
      return http.Response(jsonEncode({
        'id':999,'name':'SoulStream','full_name':'Sunny121-099/SoulStream',
        'owner':{'id':123,'login':'Sunny121-099'}
      }),200);
    });
    await expectLater(http.runWithClient(()=>AppUpdate.check('1.0.9'),()=>client),throwsStateError);
    expect(calls,[SoulStreamGitHub.latest,SoulStreamGitHub.metadata]);
  });

  test('fallback new owner path accepted only after identity; CDN redirect checked', () async {
    for(final redirect in ['https://evil.test/file',
      'https://release-assets.githubusercontent.com/fixture?signature=test']) {
      final client=MockClient((req)async{
        expect(req.followRedirects,isFalse);
        if(req.url==SoulStreamGitHub.latest)return http.Response('',429);
        if(req.url==SoulStreamGitHub.metadata)return http.Response(jsonEncode({
          'id':1358941411,'name':'SoulStream','full_name':'craftedbysunny/SoulStream',
          'owner':{'id':146862231,'login':'craftedbysunny'}
        }),200);
        if(req.url.path.endsWith('/latest')){
          expect(req.url.path,'/craftedbysunny/SoulStream/releases/latest');
          return http.Response('',302,headers:{'location':'/craftedbysunny/SoulStream/releases/tag/v1.0.10'});
        }
        expect(req.url.path,'/craftedbysunny/SoulStream/releases/download/v1.0.10/app-release.apk');
        return http.Response('',302,headers:{'location':redirect});
      });
      final work=http.runWithClient(()=>AppUpdate.check('1.0.9'),()=>client);
      if(redirect.contains('evil.test')) {
        await expectLater(work,throwsA(isA<AppReleaseUnavailable>()));
      } else {
        final update=await work;
        expect(update?.version,'1.0.10');
        expect(update?.releaseNotes,isNull);
        expect(update?.releasePage.toString(),'https://github.com/craftedbysunny/SoulStream/releases/tag/v1.0.10');
      }
    }
  });
  test('concurrent manual and automatic lookups share one verified request', () async {
    final response = Completer<http.Response>();
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      expect(req.url, SoulStreamGitHub.latest);
      return response.future;
    });
    final results = await http.runWithClient(() async {
      final first = AppUpdate.checkRelease('1.0.326');
      final second = AppUpdate.checkRelease('1.0.326');
      expect(identical(first, second), isTrue);
      response.complete(http.Response(
        jsonEncode(release('v1.0.327', owner: 'craftedbysunny')), 200,
      ));
      return Future.wait([first, second]);
    }, () => client);
    expect(calls, 1);
    expect(results.map((result) => result.latestVersion), ['1.0.327', '1.0.327']);
  });

  test('failed lookup lease is cleared so a new manual retry succeeds', () async {
    var calls = 0;
    await expectLater(http.runWithClient(
      () => AppUpdate.checkRelease('1.0.326'),
      () => MockClient((req) async {
        calls++;
        return http.Response('', 503);
      }),
    ), throwsStateError);
    final after = await http.runWithClient(
      () => AppUpdate.checkRelease('1.0.326'),
      () => MockClient((req) async {
        calls++;
        return http.Response(
          jsonEncode(release('v1.0.327', owner: 'craftedbysunny')), 200,
        );
      }),
    );
    expect(calls, 3);
    expect(after.latestVersion, '1.0.327');
  });

}
