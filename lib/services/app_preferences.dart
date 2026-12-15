import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppPreferences extends ChangeNotifier {
  AppPreferences._();
  static final AppPreferences instance = AppPreferences._();

  static const int backupSchemaVersion = 1;
  static const Set<String> validPlayerThemes = <String>{
    'default',
    'legacy',
    'simple',
  };

  static const _hideStatusBarKey = 'hide_status_bar_in_player_v1';
  static const _hideRecentsKey = 'content_hide_recents_v1';
  static const _hideVideosFromHomeKey = 'content_hide_videos_home_v1';
  static const _hideTopPicksKey = 'content_hide_top_picks_v1';
  static const _hideFindYourMoodKey = 'content_hide_find_mood_v1';
  static const _squareVideoThumbnailsKey = 'content_square_video_thumbs_v1';
  static const _showTotalDurationKey = 'appearance_show_total_duration_v1';
  static const _blurUnfocusedLyricsKey = 'appearance_blur_unfocused_lyrics_v1';
  static const _noRepeatInSessionKey = 'misc_no_repeat_session_v1';
  static const _hideSongStatusKey = 'misc_hide_song_status_v1';
  static const _showStatsForNerdsKey = 'misc_show_stats_for_nerds_v1';

  static const _loudnessNormalizationKey = 'playback_loudness_norm_v1';
  static const _disableLoudnessOnSpeakerKey =
      'playback_loudness_disable_speaker_v1';
  static const _spatialAudioKey = 'playback_spatial_audio_v1';
  static const _eqEnabledKey = 'playback_eq_enabled_v1';
  static const _eqBandLevelsMbKey = 'playback_eq_bands_mb_v1';
  static const _playNextOnSwipeKey = 'misc_play_next_on_swipe_v1';
  static const _stopOnTaskRemovedKey = 'misc_stop_on_task_removed_v1';
  static const _showQueueHistoryKey = 'misc_show_queue_history_v1';
  static const _fullScreenCoverArtKey = 'appearance_fullscreen_cover_art_v1';
  static const _reduceDynamicBlurKey = 'appearance_reduce_dynamic_blur_v1';
  static const _disableBlendEffectsKey = 'appearance_disable_blend_v1';
  static const _playerThemeKey = 'appearance_player_theme_v1';
  static const _lowResourceModeKey = 'perf_low_resource_mode_v1';

  bool _hideStatusBarInPlayer = false;
  bool get hideStatusBarInPlayer => _hideStatusBarInPlayer;

  bool _hideRecents = false;
  bool get hideRecents => _hideRecents;

  bool _hideVideosFromHome = false;
  bool get hideVideosFromHome => _hideVideosFromHome;

  bool _hideTopPicks = false;
  bool get hideTopPicks => _hideTopPicks;

  bool _hideFindYourMood = false;
  bool get hideFindYourMood => _hideFindYourMood;

  bool _squareVideoThumbnails = false;
  bool get squareVideoThumbnails => _squareVideoThumbnails;

  bool _showTotalDuration = false;
  bool get showTotalDuration => _showTotalDuration;

  bool _blurUnfocusedLyrics = false;
  bool get blurUnfocusedLyrics => _blurUnfocusedLyrics;

  bool _noRepeatInSession = false;
  bool get noRepeatInSession => _noRepeatInSession;

  bool _hideSongStatus = false;
  bool get hideSongStatus => _hideSongStatus;

  bool _showStatsForNerds = false;
  bool get showStatsForNerds => _showStatsForNerds;

  bool _loudnessNormalization = false;
  bool get loudnessNormalization => _loudnessNormalization;

  bool _disableLoudnessOnSpeaker = true;
  bool get disableLoudnessOnSpeaker => _disableLoudnessOnSpeaker;

  bool _spatialAudio = false;
  bool get spatialAudio => _spatialAudio;

  bool _eqEnabled = false;
  bool get eqEnabled => _eqEnabled;

  List<int> _eqBandLevelsMb = const [];
  List<int> get eqBandLevelsMb => List<int>.unmodifiable(_eqBandLevelsMb);

  bool _playNextOnSwipe = false;
  bool get playNextOnSwipe => _playNextOnSwipe;

  bool _stopOnTaskRemoved = false;
  bool get stopOnTaskRemoved => _stopOnTaskRemoved;

  bool _showQueueHistory = false;
  bool get showQueueHistory => _showQueueHistory;

  bool _fullScreenCoverArt = false;
  bool get fullScreenCoverArt => _fullScreenCoverArt;

  bool _reduceDynamicBlur = false;
  bool get reduceDynamicBlur => _reduceDynamicBlur;

  bool _disableBlendEffects = false;
  bool get disableBlendEffects => _disableBlendEffects;

  String _playerTheme = 'default';
  String get playerTheme => _playerTheme;

  bool _lowResourceMode = false;
  bool get lowResourceMode => _lowResourceMode;

  static String _normalizePlayerTheme(String? value) =>
      value != null && validPlayerThemes.contains(value) ? value : 'default';

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _hideStatusBarInPlayer = prefs.getBool(_hideStatusBarKey) ?? false;
      _hideRecents = prefs.getBool(_hideRecentsKey) ?? false;
      _hideVideosFromHome = prefs.getBool(_hideVideosFromHomeKey) ?? false;
      _hideTopPicks = prefs.getBool(_hideTopPicksKey) ?? false;
      _hideFindYourMood = prefs.getBool(_hideFindYourMoodKey) ?? false;
      _squareVideoThumbnails =
          prefs.getBool(_squareVideoThumbnailsKey) ?? false;
      _showTotalDuration = prefs.getBool(_showTotalDurationKey) ?? false;
      _blurUnfocusedLyrics = prefs.getBool(_blurUnfocusedLyricsKey) ?? false;
      _noRepeatInSession = prefs.getBool(_noRepeatInSessionKey) ?? false;
      _hideSongStatus = prefs.getBool(_hideSongStatusKey) ?? false;
      _showStatsForNerds = prefs.getBool(_showStatsForNerdsKey) ?? false;

      _loudnessNormalization =
          prefs.getBool(_loudnessNormalizationKey) ?? false;
      _disableLoudnessOnSpeaker =
          prefs.getBool(_disableLoudnessOnSpeakerKey) ?? true;
      _spatialAudio = prefs.getBool(_spatialAudioKey) ?? false;
      _eqEnabled = prefs.getBool(_eqEnabledKey) ?? false;
      final rawBands = prefs.getStringList(_eqBandLevelsMbKey);
      _eqBandLevelsMb = rawBands == null
          ? const []
          : List<int>.unmodifiable(
              rawBands.map(int.tryParse).whereType<int>(),
            );
      _playNextOnSwipe = prefs.getBool(_playNextOnSwipeKey) ?? false;
      _stopOnTaskRemoved = prefs.getBool(_stopOnTaskRemovedKey) ?? false;
      _showQueueHistory = prefs.getBool(_showQueueHistoryKey) ?? false;
      _fullScreenCoverArt = prefs.getBool(_fullScreenCoverArtKey) ?? false;
      _reduceDynamicBlur = prefs.getBool(_reduceDynamicBlurKey) ?? false;
      _disableBlendEffects = prefs.getBool(_disableBlendEffectsKey) ?? false;
      _playerTheme = _normalizePlayerTheme(prefs.getString(_playerThemeKey));
      _lowResourceMode = prefs.getBool(_lowResourceModeKey) ?? false;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _persistBool(String key, bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (_) {}
  }

  Future<void> _persistString(String key, String value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, value);
    } catch (_) {}
  }

  Future<void> _persistIntList(String key, List<int> values) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        key,
        values.map((v) => v.toString()).toList(growable: false),
      );
    } catch (_) {}
  }

  Future<void> setHideStatusBarInPlayer(bool value) async {
    if (_hideStatusBarInPlayer == value) return;
    _hideStatusBarInPlayer = value;
    notifyListeners();
    await _persistBool(_hideStatusBarKey, value);
  }

  Future<void> setHideRecents(bool value) async {
    if (_hideRecents == value) return;
    _hideRecents = value;
    notifyListeners();
    await _persistBool(_hideRecentsKey, value);
  }

  Future<void> setHideVideosFromHome(bool value) async {
    if (_hideVideosFromHome == value) return;
    _hideVideosFromHome = value;
    notifyListeners();
    await _persistBool(_hideVideosFromHomeKey, value);
  }

  Future<void> setHideTopPicks(bool value) async {
    if (_hideTopPicks == value) return;
    _hideTopPicks = value;
    notifyListeners();
    await _persistBool(_hideTopPicksKey, value);
  }

  Future<void> setHideFindYourMood(bool value) async {
    if (_hideFindYourMood == value) return;
    _hideFindYourMood = value;
    notifyListeners();
    await _persistBool(_hideFindYourMoodKey, value);
  }

  Future<void> setSquareVideoThumbnails(bool value) async {
    if (_squareVideoThumbnails == value) return;
    _squareVideoThumbnails = value;
    notifyListeners();
    await _persistBool(_squareVideoThumbnailsKey, value);
  }

  Future<void> setShowTotalDuration(bool value) async {
    if (_showTotalDuration == value) return;
    _showTotalDuration = value;
    notifyListeners();
    await _persistBool(_showTotalDurationKey, value);
  }

  Future<void> setBlurUnfocusedLyrics(bool value) async {
    if (_blurUnfocusedLyrics == value) return;
    _blurUnfocusedLyrics = value;
    notifyListeners();
    await _persistBool(_blurUnfocusedLyricsKey, value);
  }

  Future<void> setNoRepeatInSession(bool value) async {
    if (_noRepeatInSession == value) return;
    _noRepeatInSession = value;
    notifyListeners();
    await _persistBool(_noRepeatInSessionKey, value);
  }

  Future<void> setHideSongStatus(bool value) async {
    if (_hideSongStatus == value) return;
    _hideSongStatus = value;
    notifyListeners();
    await _persistBool(_hideSongStatusKey, value);
  }

  Future<void> setShowStatsForNerds(bool value) async {
    if (_showStatsForNerds == value) return;
    _showStatsForNerds = value;
    notifyListeners();
    await _persistBool(_showStatsForNerdsKey, value);
  }

  Future<void> setLoudnessNormalization(bool value) async {
    if (_loudnessNormalization == value) return;
    _loudnessNormalization = value;
    notifyListeners();
    await _persistBool(_loudnessNormalizationKey, value);
  }

  Future<void> setDisableLoudnessOnSpeaker(bool value) async {
    if (_disableLoudnessOnSpeaker == value) return;
    _disableLoudnessOnSpeaker = value;
    notifyListeners();
    await _persistBool(_disableLoudnessOnSpeakerKey, value);
  }

  Future<void> setSpatialAudio(bool value) async {
    if (_spatialAudio == value) return;
    _spatialAudio = value;
    notifyListeners();
    await _persistBool(_spatialAudioKey, value);
  }

  Future<void> setEqEnabled(bool value) async {
    if (_eqEnabled == value) return;
    _eqEnabled = value;
    notifyListeners();
    await _persistBool(_eqEnabledKey, value);
  }

  Future<void> setEqBandLevelsMb(List<int> value) async {
    final next = List<int>.unmodifiable(value);
    if (listEquals(_eqBandLevelsMb, next)) return;
    _eqBandLevelsMb = next;
    notifyListeners();
    await _persistIntList(_eqBandLevelsMbKey, next);
  }

  Future<void> setPlayNextOnSwipe(bool value) async {
    if (_playNextOnSwipe == value) return;
    _playNextOnSwipe = value;
    notifyListeners();
    await _persistBool(_playNextOnSwipeKey, value);
  }

  Future<void> setStopOnTaskRemoved(bool value) async {
    if (_stopOnTaskRemoved == value) return;
    _stopOnTaskRemoved = value;
    notifyListeners();
    await _persistBool(_stopOnTaskRemovedKey, value);
  }

  Future<void> setShowQueueHistory(bool value) async {
    if (_showQueueHistory == value) return;
    _showQueueHistory = value;
    notifyListeners();
    await _persistBool(_showQueueHistoryKey, value);
  }

  Future<void> setFullScreenCoverArt(bool value) async {
    if (_fullScreenCoverArt == value) return;
    _fullScreenCoverArt = value;
    notifyListeners();
    await _persistBool(_fullScreenCoverArtKey, value);
  }

  Future<void> setReduceDynamicBlur(bool value) async {
    if (_reduceDynamicBlur == value) return;
    _reduceDynamicBlur = value;
    notifyListeners();
    await _persistBool(_reduceDynamicBlurKey, value);
  }

  Future<void> setDisableBlendEffects(bool value) async {
    if (_disableBlendEffects == value) return;
    _disableBlendEffects = value;
    notifyListeners();
    await _persistBool(_disableBlendEffectsKey, value);
  }

  Future<void> setPlayerTheme(String value) async {
    final next = _normalizePlayerTheme(value);
    if (_playerTheme == next) return;
    _playerTheme = next;
    notifyListeners();
    await _persistString(_playerThemeKey, next);
  }

  Future<void> setLowResourceMode(bool value) async {
    if (_lowResourceMode == value) return;
    _lowResourceMode = value;
    notifyListeners();
    await _persistBool(_lowResourceModeKey, value);
  }

  Map<String, dynamic> exportBackup() {
    return <String, dynamic>{
      'schemaVersion': backupSchemaVersion,
      'preferences': <String, dynamic>{
        'hideStatusBarInPlayer': _hideStatusBarInPlayer,
        'hideRecents': _hideRecents,
        'hideVideosFromHome': _hideVideosFromHome,
        'hideTopPicks': _hideTopPicks,
        'hideFindYourMood': _hideFindYourMood,
        'squareVideoThumbnails': _squareVideoThumbnails,
        'showTotalDuration': _showTotalDuration,
        'blurUnfocusedLyrics': _blurUnfocusedLyrics,
        'noRepeatInSession': _noRepeatInSession,
        'hideSongStatus': _hideSongStatus,
        'showStatsForNerds': _showStatsForNerds,
        'loudnessNormalization': _loudnessNormalization,
        'disableLoudnessOnSpeaker': _disableLoudnessOnSpeaker,
        'spatialAudio': _spatialAudio,
        'eqEnabled': _eqEnabled,
        'eqBandLevelsMb': List<int>.from(_eqBandLevelsMb),
        'playNextOnSwipe': _playNextOnSwipe,
        'stopOnTaskRemoved': _stopOnTaskRemoved,
        'showQueueHistory': _showQueueHistory,
        'fullScreenCoverArt': _fullScreenCoverArt,
        'reduceDynamicBlur': _reduceDynamicBlur,
        'disableBlendEffects': _disableBlendEffects,
        'playerTheme': _playerTheme,
        'lowResourceMode': _lowResourceMode,
      },
    };
  }

  Future<int> importBackup(Map<String, dynamic> data) async {
    final version = data['schemaVersion'];
    if (version != null && version != backupSchemaVersion) {
      return 0;
    }

    final rawPrefs = data['preferences'];
    final Map<dynamic, dynamic> source =
        rawPrefs is Map ? rawPrefs : data;

    int importedCount = 0;

    Future<void> applyBool(
      String name,
      String storageKey,
      bool current,
      void Function(bool) assign,
    ) async {
      final value = source[name];
      if (value is bool) {
        importedCount++;
        if (current != value) {
          assign(value);
          await _persistBool(storageKey, value);
        }
      }
    }

    await applyBool(
      'hideStatusBarInPlayer',
      _hideStatusBarKey,
      _hideStatusBarInPlayer,
      (v) => _hideStatusBarInPlayer = v,
    );
    await applyBool(
      'hideRecents',
      _hideRecentsKey,
      _hideRecents,
      (v) => _hideRecents = v,
    );
    await applyBool(
      'hideVideosFromHome',
      _hideVideosFromHomeKey,
      _hideVideosFromHome,
      (v) => _hideVideosFromHome = v,
    );
    await applyBool(
      'hideTopPicks',
      _hideTopPicksKey,
      _hideTopPicks,
      (v) => _hideTopPicks = v,
    );
    await applyBool(
      'hideFindYourMood',
      _hideFindYourMoodKey,
      _hideFindYourMood,
      (v) => _hideFindYourMood = v,
    );
    await applyBool(
      'squareVideoThumbnails',
      _squareVideoThumbnailsKey,
      _squareVideoThumbnails,
      (v) => _squareVideoThumbnails = v,
    );
    await applyBool(
      'showTotalDuration',
      _showTotalDurationKey,
      _showTotalDuration,
      (v) => _showTotalDuration = v,
    );
    await applyBool(
      'blurUnfocusedLyrics',
      _blurUnfocusedLyricsKey,
      _blurUnfocusedLyrics,
      (v) => _blurUnfocusedLyrics = v,
    );
    await applyBool(
      'noRepeatInSession',
      _noRepeatInSessionKey,
      _noRepeatInSession,
      (v) => _noRepeatInSession = v,
    );
    await applyBool(
      'hideSongStatus',
      _hideSongStatusKey,
      _hideSongStatus,
      (v) => _hideSongStatus = v,
    );
    await applyBool(
      'showStatsForNerds',
      _showStatsForNerdsKey,
      _showStatsForNerds,
      (v) => _showStatsForNerds = v,
    );

    await applyBool(
      'loudnessNormalization',
      _loudnessNormalizationKey,
      _loudnessNormalization,
      (v) => _loudnessNormalization = v,
    );
    await applyBool(
      'disableLoudnessOnSpeaker',
      _disableLoudnessOnSpeakerKey,
      _disableLoudnessOnSpeaker,
      (v) => _disableLoudnessOnSpeaker = v,
    );
    await applyBool(
      'spatialAudio',
      _spatialAudioKey,
      _spatialAudio,
      (v) => _spatialAudio = v,
    );
    await applyBool(
      'eqEnabled',
      _eqEnabledKey,
      _eqEnabled,
      (v) => _eqEnabled = v,
    );

    final rawBands = source['eqBandLevelsMb'];
    if (rawBands is List) {
      final parsed = <int>[];
      var valid = true;
      for (final item in rawBands) {
        if (item is int) {
          parsed.add(item);
        } else if (item is num) {
          parsed.add(item.toInt());
        } else {
          final parsedInt = int.tryParse(item.toString());
          if (parsedInt == null) {
            valid = false;
            break;
          }
          parsed.add(parsedInt);
        }
      }
      if (valid) {
        importedCount++;
        final next = List<int>.unmodifiable(parsed);
        if (!listEquals(_eqBandLevelsMb, next)) {
          _eqBandLevelsMb = next;
          await _persistIntList(_eqBandLevelsMbKey, next);
        }
      }
    }

    await applyBool(
      'playNextOnSwipe',
      _playNextOnSwipeKey,
      _playNextOnSwipe,
      (v) => _playNextOnSwipe = v,
    );
    await applyBool(
      'stopOnTaskRemoved',
      _stopOnTaskRemovedKey,
      _stopOnTaskRemoved,
      (v) => _stopOnTaskRemoved = v,
    );
    await applyBool(
      'showQueueHistory',
      _showQueueHistoryKey,
      _showQueueHistory,
      (v) => _showQueueHistory = v,
    );
    await applyBool(
      'fullScreenCoverArt',
      _fullScreenCoverArtKey,
      _fullScreenCoverArt,
      (v) => _fullScreenCoverArt = v,
    );
    await applyBool(
      'reduceDynamicBlur',
      _reduceDynamicBlurKey,
      _reduceDynamicBlur,
      (v) => _reduceDynamicBlur = v,
    );
    await applyBool(
      'disableBlendEffects',
      _disableBlendEffectsKey,
      _disableBlendEffects,
      (v) => _disableBlendEffects = v,
    );

    final rawTheme = source['playerTheme'];
    if (rawTheme is String && validPlayerThemes.contains(rawTheme)) {
      importedCount++;
      if (_playerTheme != rawTheme) {
        _playerTheme = rawTheme;
        await _persistString(_playerThemeKey, rawTheme);
      }
    }

    await applyBool(
      'lowResourceMode',
      _lowResourceModeKey,
      _lowResourceMode,
      (v) => _lowResourceMode = v,
    );

    if (importedCount > 0) {
      notifyListeners();
    }

    return importedCount;
  }
}
