import 'package:flutter_test/flutter_test.dart';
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
}
