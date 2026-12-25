import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soulstream/services/app_update.dart';
import 'package:soulstream/services/app_update_poster.dart';

void main() {
  Map<String, Object> release(
    String tag, [
    List<Map<String, Object>> extras = const [],
  ]) =>
      {
        'tag_name': tag,
        'assets': [
          {
            'name': 'app-release.apk',
            'browser_download_url':
                'https://github.com/craftedbysunny/SoulStream/releases/download/$tag/app-release.apk',
          },
          ...extras,
        ],
        'body': '![ignore](https://example.test/poster.png)',
      };

  Map<String, Object> poster(String tag, {String? url, int size = 68}) => {
        'name': 'SoulStream-$tag-poster.png',
        'browser_download_url':
            url ?? AppUpdatePoster.url('craftedbysunny', tag).toString(),
        'size': size,
      };

  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgaGD4DwAChAGA+gVWHQAAAABJRU5ErkJggg==',
  );

  test(
    'exact stable attached release poster, existing releases remain valid',
    () {
      final exact = AppUpdate.fromRelease(
        '1.0.327',
        release('v1.0.328', [poster('v1.0.328', size: 4243422)]),
      );
      expect(exact?.poster, AppUpdatePoster.url('craftedbysunny', 'v1.0.328'));
      expect(
        AppUpdate.fromRelease('1.0.326', release('v1.0.327'))?.poster,
        isNull,
      );
      expect(
        AppUpdate.fromRelease(
          '1.0.328',
          release('v1.0.328', [poster('v1.0.328')]),
        ),
        isNull,
      );
    },
  );

  test(
      'malformed, duplicate, untrusted or oversized artwork cannot block update',
      () {
    const tag = 'v1.0.329';
    for (final assets in [
      [
        poster(
          tag,
          url:
              'http://github.com/craftedbysunny/SoulStream/releases/download/$tag/SoulStream-$tag-poster.png',
        ),
      ],
      [poster(tag, url: 'https://attacker.test/file.png')],
      [
        poster(
          tag,
          url: "${AppUpdatePoster.url('craftedbysunny', tag)}?query=1",
        ),
      ],
      [poster(tag, url: AppUpdatePoster.url('Sunny121-099', tag).toString())],
      [
        poster(
          tag,
          url: AppUpdatePoster.url('craftedbysunny', 'v1.0.328').toString(),
        ),
      ],
      [poster(tag, size: AppUpdatePoster.maxBytes + 1)],
      [poster(tag), poster(tag)],
    ]) {
      final update = AppUpdate.fromRelease('1.0.328', release(tag, assets));
      expect(update?.version, '1.0.329');
      expect(update?.poster, isNull);
    }
  });

  test('bounded trusted redirect, deduplication and process cache', () async {
    final uri = AppUpdatePoster.url('craftedbysunny', 'v1.0.330');
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      expect(request.followRedirects, isFalse);
      expect(request.headers.containsKey('Authorization'), isFalse);
      if (request.url == uri) {
        return http.Response(
          '',
          302,
          headers: {
            'location':
                'https://release-assets.githubusercontent.com/test?sig=fixture',
          },
        );
      }
      return http.Response.bytes(
        png,
        200,
        headers: {'content-type': 'image/png'},
      );
    });
    final results = await http.runWithClient(
      () => Future.wait([AppUpdatePoster.load(uri), AppUpdatePoster.load(uri)]),
      () => client,
    );
    expect(results, [png, png]);
    expect(requests, 2);
    expect(await AppUpdatePoster.load(uri), png);
    expect(requests, 2);
  });

  test(
      'offline, bad redirects or oversized dimensions fall back; later retry works',
      () async {
    final uri = AppUpdatePoster.url('craftedbysunny', 'v1.0.331');
    for (final response in [
      http.Response(
        '',
        302,
        headers: {'location': 'https://attacker.test/image.png'},
      ),
      http.Response('', 404),
      http.Response.bytes(png, 200, headers: {'content-type': 'text/html'}),
      http.Response.bytes(
        [...png]..[16] = 255,
        200,
        headers: {'content-type': 'image/png'},
      ),
    ]) {
      var requests = 0;
      final value = await http.runWithClient(
        () => AppUpdatePoster.load(uri),
        () => MockClient((_) async {
          requests++;
          return response;
        }),
      );
      expect(value, isNull);
      expect(requests, 1);
    }
    expect(
      await http.runWithClient(
        () => AppUpdatePoster.load(uri),
        () => MockClient((_) async => throw http.ClientException('offline')),
      ),
      isNull,
    );
    expect(
      await http.runWithClient(
        () => AppUpdatePoster.load(uri),
        () => MockClient(
          (_) async => http.Response.bytes(
            png,
            200,
            headers: {'content-type': 'image/png'},
          ),
        ),
      ),
      png,
    );
  });
}
