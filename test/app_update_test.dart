import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soulstream/services/app_update.dart';

void main() {
  Map<String, Object> release(String tag, {String? assetUrl}) => {
        'tag_name': tag,
        'assets': [
          {
            'name': 'app-release.apk',
            'browser_download_url': assetUrl ??
                'https://github.com/Sunny121-099/SoulStream/releases/download/$tag/app-release.apk',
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
      expect(request.url.host, 'api.github.com');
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
      if (url.host == 'api.github.com') return http.Response('', 429);
      expect(request.method, 'HEAD');
      expect(request.followRedirects, isFalse);
      if (url.path.endsWith('/latest')) {
        return http.Response('', 302, headers: {
          'location': '/Sunny121-099/SoulStream/releases/tag/v1.0.10',
        });
      }
      expect(url.path,
          '/Sunny121-099/SoulStream/releases/download/v1.0.10/app-release.apk');
      return http.Response('', 302);
    });

    final update = await http.runWithClient(
      () => AppUpdate.check('1.0.9 (9)'),
      () => client,
    );
    expect(update?.version, '1.0.10');
  });
}
