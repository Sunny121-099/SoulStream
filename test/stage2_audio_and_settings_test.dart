import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/local_audio_service.dart';
import 'package:soulstream/services/settings_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Stage 2 AppPreferences', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await AppPreferences.instance.init();
    });

    test('Stage 2 defaults match specification', () {
      final prefs = AppPreferences.instance;
      expect(prefs.loudnessNormalization, isFalse);
      expect(prefs.disableLoudnessOnSpeaker, isTrue);
      expect(prefs.spatialAudio, isFalse);
      expect(prefs.eqEnabled, isFalse);
      expect(prefs.playerTheme, 'default');
      expect(prefs.fullScreenCoverArt, isFalse);
      expect(prefs.reduceDynamicBlur, isFalse);
      expect(prefs.lowResourceMode, isFalse);
      expect(prefs.playNextOnSwipe, isFalse);
      expect(prefs.stopOnTaskRemoved, isFalse);
      expect(prefs.showQueueHistory, isFalse);
    });

    test('Stage 2 setters persist across init()', () async {
      final prefs = AppPreferences.instance;
      await prefs.setLoudnessNormalization(true);
      await prefs.setDisableLoudnessOnSpeaker(false);
      await prefs.setSpatialAudio(true);
      await prefs.setEqEnabled(true);
      await prefs.setEqBandLevelsMb([150, -200, 300]);
      await prefs.setPlayerTheme('simple');
      await prefs.setFullScreenCoverArt(true);
      await prefs.setReduceDynamicBlur(true);
      await prefs.setLowResourceMode(true);
      await prefs.setPlayNextOnSwipe(true);
      await prefs.setStopOnTaskRemoved(true);
      await prefs.setShowQueueHistory(true);

      await prefs.init();
      expect(prefs.loudnessNormalization, isTrue);
      expect(prefs.disableLoudnessOnSpeaker, isFalse);
      expect(prefs.spatialAudio, isTrue);
      expect(prefs.eqEnabled, isTrue);
      expect(prefs.eqBandLevelsMb, [150, -200, 300]);
      expect(prefs.playerTheme, 'simple');
      expect(prefs.fullScreenCoverArt, isTrue);
      expect(prefs.reduceDynamicBlur, isTrue);
      expect(prefs.lowResourceMode, isTrue);
      expect(prefs.playNextOnSwipe, isTrue);
      expect(prefs.stopOnTaskRemoved, isTrue);
      expect(prefs.showQueueHistory, isTrue);
    });

    test('exportBackup() and importBackup() round-trip Stage 2 preferences', () async {
      final prefs = AppPreferences.instance;
      await prefs.setLoudnessNormalization(true);
      await prefs.setDisableLoudnessOnSpeaker(false);
      await prefs.setSpatialAudio(true);
      await prefs.setEqEnabled(true);
      await prefs.setEqBandLevelsMb([100, 200]);
      await prefs.setPlayerTheme('legacy');
      await prefs.setFullScreenCoverArt(true);
      await prefs.setReduceDynamicBlur(true);
      await prefs.setLowResourceMode(true);
      await prefs.setPlayNextOnSwipe(true);
      await prefs.setStopOnTaskRemoved(true);
      await prefs.setShowQueueHistory(true);

      final backup = prefs.exportBackup();
      expect(backup['schemaVersion'], AppPreferences.backupSchemaVersion);

      SharedPreferences.setMockInitialValues({});
      await prefs.init();
      expect(prefs.loudnessNormalization, isFalse);
      expect(prefs.playerTheme, 'default');

      final imported = await prefs.importBackup(backup);
      expect(imported, greaterThan(0));
      expect(prefs.loudnessNormalization, isTrue);
      expect(prefs.disableLoudnessOnSpeaker, isFalse);
      expect(prefs.spatialAudio, isTrue);
      expect(prefs.eqEnabled, isTrue);
      expect(prefs.eqBandLevelsMb, [100, 200]);
      expect(prefs.playerTheme, 'legacy');
      expect(prefs.fullScreenCoverArt, isTrue);
      expect(prefs.reduceDynamicBlur, isTrue);
      expect(prefs.lowResourceMode, isTrue);
      expect(prefs.playNextOnSwipe, isTrue);
      expect(prefs.stopOnTaskRemoved, isTrue);
      expect(prefs.showQueueHistory, isTrue);
    });
  });

  group('LocalAudioService excluded folders', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('excludeFolder, getExcludedFolders, and restoreFolder persist without touching files', () async {
      final service = LocalAudioService();
      expect(await service.getExcludedFolders(), isEmpty);

      await service.excludeFolder('/storage/emulated/0/Ringtones');
      await service.excludeFolder('/storage/emulated/0/Notifications');
      expect(
        await service.getExcludedFolders(),
        {'/storage/emulated/0/Ringtones', '/storage/emulated/0/Notifications'},
      );

      await service.restoreFolder('/storage/emulated/0/Ringtones');
      expect(
        await service.getExcludedFolders(),
        {'/storage/emulated/0/Notifications'},
      );
    });
  });

  group('Stage 2 SettingsRegistry.search', () {
    test('finds Stage 2 entries by search terms', () {
      expect(
        SettingsRegistry.search('loudness').any((e) => e.id == 'loudness_normalization'),
        isTrue,
      );
      expect(
        SettingsRegistry.search('speaker').any((e) => e.id == 'disable_loudness_on_speaker'),
        isTrue,
      );
      expect(
        SettingsRegistry.search('equalizer').any((e) => e.id == 'in_app_equalizer'),
        isTrue,
      );
      expect(
        SettingsRegistry.search('local music').any((e) => e.id == 'local_music_folders' && e.category == SettingsCategory.localMusic),
        isTrue,
      );
      expect(
        SettingsRegistry.search('performance').any((e) => e.id == 'performance_low_resource' && e.category == SettingsCategory.performance),
        isTrue,
      );
      expect(
        SettingsRegistry.search('queue history').any((e) => e.id == 'show_queue_history'),
        isTrue,
      );
      expect(
        SettingsRegistry.search('swipe').any((e) => e.id == 'play_next_on_swipe'),
        isTrue,
      );
    });
  });
}
