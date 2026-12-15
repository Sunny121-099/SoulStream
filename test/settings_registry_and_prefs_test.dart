import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/audio_sources.dart';
import 'package:soulstream/services/settings_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppPreferences', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await AppPreferences.instance.init();
    });

    test('init() defaults are all false', () {
      final prefs = AppPreferences.instance;
      expect(prefs.hideStatusBarInPlayer, isFalse);
      expect(prefs.hideRecents, isFalse);
      expect(prefs.hideVideosFromHome, isFalse);
      expect(prefs.hideTopPicks, isFalse);
      expect(prefs.hideFindYourMood, isFalse);
      expect(prefs.squareVideoThumbnails, isFalse);
      expect(prefs.showTotalDuration, isFalse);
      expect(prefs.blurUnfocusedLyrics, isFalse);
      expect(prefs.noRepeatInSession, isFalse);
      expect(prefs.hideSongStatus, isFalse);
      expect(prefs.showStatsForNerds, isFalse);
    });

    test('setters persist to SharedPreferences', () async {
      final prefs = AppPreferences.instance;
      await prefs.setHideStatusBarInPlayer(true);
      await prefs.setHideRecents(true);
      await prefs.setBlurUnfocusedLyrics(true);
      await prefs.setShowStatsForNerds(true);

      expect(prefs.hideStatusBarInPlayer, isTrue);
      expect(prefs.hideRecents, isTrue);
      expect(prefs.blurUnfocusedLyrics, isTrue);
      expect(prefs.showStatsForNerds, isTrue);

      await prefs.init();
      expect(prefs.hideStatusBarInPlayer, isTrue);
      expect(prefs.hideRecents, isTrue);
      expect(prefs.blurUnfocusedLyrics, isTrue);
      expect(prefs.showStatsForNerds, isTrue);

      final sp = await SharedPreferences.getInstance();
      expect(sp.getBool('hide_status_bar_in_player_v1'), isTrue);
      expect(sp.getBool('content_hide_recents_v1'), isTrue);
      expect(sp.getBool('appearance_blur_unfocused_lyrics_v1'), isTrue);
      expect(sp.getBool('misc_show_stats_for_nerds_v1'), isTrue);
    });

    test('exportBackup() returns schemaVersion 1 and only safe preference booleans', () async {
      final prefs = AppPreferences.instance;
      await prefs.setHideTopPicks(true);
      await prefs.setNoRepeatInSession(true);

      final backup = prefs.exportBackup();
      expect(backup['schemaVersion'], 1);

      final exportedPrefs = backup['preferences'] as Map<dynamic, dynamic>;
      expect(exportedPrefs, isNotEmpty);
      expect(exportedPrefs.values.every((v) => v is bool || v is String || v is List), isTrue);
      expect(
        exportedPrefs.keys.any((k) {
          final lower = k.toString().toLowerCase();
          return lower.contains('token') ||lower.contains('cookie') ||  lower.contains('secret');
        }),
        isFalse,
      );
      expect(exportedPrefs['hideTopPicks'], isTrue);
      expect(exportedPrefs['noRepeatInSession'], isTrue);
    });

    test('importBackup() restores valid booleans, ignores unknown/token keys, and returns 0 on invalid schemaVersion', () async {
      final prefs = AppPreferences.instance;

      final invalidCount = await prefs.importBackup({
        'schemaVersion': 99,
        'preferences': {
          'hideRecents': true,
        },
      });
      expect(invalidCount, 0);
      expect(prefs.hideRecents, isFalse);

      final importedCount = await prefs.importBackup({
        'schemaVersion': 1,
        'preferences': {
          'hideRecents': true,
          'showStatsForNerds': true,
          'unknown_setting': true,
          'access_token': 'secret_token_value',
          'clientSecret': 'secret_value',
        },
      });
      expect(importedCount, 2);
      expect(prefs.hideRecents, isTrue);
      expect(prefs.showStatsForNerds, isTrue);

      final sp = await SharedPreferences.getInstance();
      expect(sp.containsKey('unknown_setting'), isFalse);
      expect(sp.containsKey('access_token'), isFalse);
      expect(sp.containsKey('clientSecret'), isFalse);
    });
  });

  group('AudioSources', () {
    test('directSourceStream defaults to false and persists when toggled', () async {
      SharedPreferences.setMockInitialValues({});
      final audio = AudioSources.instance;
      await audio.ready;

      expect(audio.directSourceStream, isFalse);

      await audio.setDirectSourceStream(true);
      expect(audio.directSourceStream, isTrue);

      final sp = await SharedPreferences.getInstance();
      expect(sp.getBool('soulstream_direct_source_stream_v1'), isTrue);

      await audio.setDirectSourceStream(false);
      expect(audio.directSourceStream, isFalse);
      expect(sp.getBool('soulstream_direct_source_stream_v1'), isFalse);
    });

    test('setNetworkStreamQuality and effectiveStreamQuality handle Wi-Fi and mobile independently', () async {
      final audio = AudioSources.instance;
      await audio.ready;

      await audio.setNetworkStreamQuality(AudioQuality.low, forWifi: true);
      await audio.setNetworkStreamQuality(AudioQuality.lossless, forWifi: false);

      expect(audio.effectiveStreamQuality(onWifi: true), AudioQuality.low);
      expect(audio.effectiveStreamQuality(onWifi: false), AudioQuality.lossless);

      await audio.setNetworkStreamQuality(AudioQuality.high, forWifi: true);
      expect(audio.effectiveStreamQuality(onWifi: true), AudioQuality.high);
      expect(audio.effectiveStreamQuality(onWifi: false), AudioQuality.lossless);
    });
  });

  group('SettingsRegistry', () {
    test('search matches crossfade in SettingsCategory.playback', () {
      final results = SettingsRegistry.search('crossfade');
      expect(
        results.any(
          (entry) =>
              entry.id == 'crossfade' &&
              entry.category == SettingsCategory.playback,
        ),
        isTrue,
      );
    });

    test('search matches USB DAC with non-null unavailableReason', () {
      final results = SettingsRegistry.search('USB DAC');
      final entry = results.firstWhere(
        (e) => e.id == 'usb_dac_bit_perfect',
      );
      expect(entry.unavailableReason, isNotNull);
      expect(entry.unavailableReason, isNotEmpty);
    });

    test('search matches lyrics sources in SettingsCategory.appearance', () {
      final results = SettingsRegistry.search('lyrics sources');
      expect(
        results.any(
          (entry) =>
              entry.id == 'lyrics_sources' &&
              entry.category == SettingsCategory.appearance,
        ),
        isTrue,
      );
    });

    test('search synonym nerds matches show_stats_for_nerds in SettingsCategory.misc', () {
      final results = SettingsRegistry.search('nerds');
      expect(
        results.any(
          (entry) =>
              entry.id == 'show_stats_for_nerds' &&
              entry.category == SettingsCategory.misc,
        ),
        isTrue,
      );
    });
  });
}
