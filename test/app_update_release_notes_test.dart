import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/app_release_notes.dart';
import 'package:soulstream/services/app_update.dart' show AppUpdate;

void main() {
  const tag = 'v1.0.326';
  const repo = 'https://github.com/Sunny121-099/SoulStream';
  Map<String, Object?> release(Object? body,
          {String asset = '$repo/releases/download/$tag/app-release.apk'}) =>
      {
        'tag_name': tag,
        'body': body,
        'assets': [
          {'name': 'app-release.apk', 'browser_download_url': asset},
        ],
      };

  test('important metadata identifies a precise topic and strips the marker', () {
    final presentation = parseAppReleasePresentation(
        '\n<!-- soulstream-update: important | Reliable updates -->\r\n'
        '# Changes\n- 🎧 **Playback fix**\n'
        '- [See discussion](https://example.test/private)\n'
        '![Remote image](https://example.test/poster.png)');
    expect(presentation.kind, AppReleaseKind.important);
    expect(presentation.summary, 'Reliable updates');
    expect(presentation.notes, 'Changes\n• 🎧 Playback fix\n• See discussion');
  });

  test('feature metadata accepts a short multilingual topic', () {
    final presentation = parseAppReleasePresentation(
        '<!-- soulstream-update: feature | नई listening controls 🎧 -->\n'
        'A real release-specific improvement.');
    expect(presentation.kind, AppReleaseKind.feature);
    expect(presentation.summary, 'नई listening controls 🎧');
    expect(presentation.notes, 'A real release-specific improvement.');
  });

  test('ordinary prose, malformed, duplicate or unsafe markers stay neutral', () {
    final inputs = [
      'Important security fix',
      '<!-- soulstream-update: urgent | Must install now -->\nChanges',
      '<!-- soulstream-update: feature | https://example.test -->\nChanges',
      '<!-- soulstream-update: feature | **Not plain** -->\nChanges',
      '<!-- soulstream-update: important | Invisible\u202E title -->\nChanges',
      '<!-- soulstream-update: feature |  -->\nChanges',
      '<!-- soulstream-update: feature | ${List.filled(81, 'x').join()} -->\nChanges',
      'First line\n<!-- soulstream-update: important | Later marker -->\nChanges',
      '<!-- soulstream-update: important | First -->\n'
          '<!-- soulstream-update: feature | Second -->\nChanges',
    ];
    for (final input in inputs) {
      final presentation = parseAppReleasePresentation(input);
      expect(presentation.kind, AppReleaseKind.recommended, reason: input);
      expect(presentation.summary, isNull, reason: input);
      expect(presentation.notes,
          isNot(contains('soulstream-update:')), reason: input);
    }
  });

  test('control characters disappear and texts stay bounded', () {
    final presentation = parseAppReleasePresentation(
        'Safe\u0000\u202E note\n${List.filled(30000, 'x').join()}');
    expect(presentation.notes, startsWith('Safe note'));
    expect(presentation.notes!.runes.length, lessThanOrEqualTo(1600));
    expect(presentation.notes, endsWith('…'));
    final rows = parseAppReleasePresentation(
        List.generate(20, (i) => 'Note $i').join('\n'));
    expect(rows.notes!.split('\n').length, lessThanOrEqualTo(12));
    expect(rows.notes, endsWith('…'));
  });

  test('missing, empty and metadata-only body provides no invented notes', () {
    for (final body in [null, 1, '', '   ', '![pic](https://example.test/p.png)']) {
      final presentation = parseAppReleasePresentation(body);
      expect(presentation.kind, AppReleaseKind.recommended);
      expect(presentation.notes, isNull);
      expect(presentation.summary, isNull);
    }
    final metadataOnly = parseAppReleasePresentation(
        '<!-- soulstream-update: feature | New player -->');
    expect(metadataOnly.kind, AppReleaseKind.feature);
    expect(metadataOnly.summary, 'New player');
    expect(metadataOnly.notes, isNull);
  });

  test('official 328 metadata offers 327 an Important update on canonical GitHub', () {
    const canonical = 'https://github.com/craftedbysunny/SoulStream';
    const body = '<!-- soulstream-update: important | More reliable playback and smoother song changes -->\n'
        '- Improved background playback and automatic recovery.\n'
        '- Restore the latest selected song.\n'
        '- Improved Liked Songs import.';
    final release = {
      'tag_name': 'v1.0.328',
      'draft': false,
      'prerelease': false,
      'html_url': '$canonical/releases/tag/v1.0.328',
      'body': body,
      'assets': [
        {'name': 'app-release.apk', 'browser_download_url':
          '$canonical/releases/download/v1.0.328/app-release.apk'},
      ],
    };
    final result = AppUpdate.releaseDetails('1.0.327', release);
    expect(result.update?.version, '1.0.328');
    expect(result.update?.releaseKind, AppReleaseKind.important);
    expect(result.update?.releaseSummary, 'More reliable playback and smoother song changes');
    expect(result.update?.releaseNotes, contains('Restore the latest selected song.'));
    expect(result.update?.releasePage.toString(), '$canonical/releases/tag/v1.0.328');
    expect(AppUpdate.releaseDetails('1.0.328', release).update, isNull);
  });

  test('only a checked stable update receives its own presentation and page', () {
    final body = '<!-- soulstream-update: important | Playback fix -->\n'
        '- Correct resume position';
    final result = AppUpdate.releaseDetails('1.0.325', release(body));
    expect(result.update?.version, '1.0.326');
    expect(result.update?.releaseNotes, '• Correct resume position');
    expect(result.update?.releaseSummary, 'Playback fix');
    expect(result.update?.releaseKind, AppReleaseKind.important);
    expect(result.update?.releasePage.toString(), '$repo/releases/tag/$tag');
    expect(AppUpdate.releaseDetails('1.0.326', release(body)).update, isNull);
    expect(
        () => AppUpdate.releaseDetails('1.0.325',
            release(body, asset: 'https://other.test/app-release.apk')),
        throwsFormatException);
    expect(
        () => AppUpdate.releaseDetails(
            '1.0.325', {...release(body), 'prerelease': true}),
        throwsFormatException);
  });
}
