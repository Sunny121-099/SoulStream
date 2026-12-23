import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppPreferences extends ChangeNotifier {
  AppPreferences._();
  static final AppPreferences instance = AppPreferences._();

  static const _hideStatusBarKey = 'hide_status_bar_in_player_v1';
  static const _liquidGlassKey = 'appearance_liquid_glass_v1';
  static const _glassPerformanceKey = 'appearance_glass_performance_v1';
  static const _glassProgressiveBlurKey = 'appearance_glass_progressive_blur_v1';
  static const _seasonalExperienceKey = 'appearance_seasonal_experience_v1';

  static const _hinglishLyricsKey = 'lyrics_hinglish_v1';
  static const _fullScreenCoverArtKey = 'appearance_full_screen_cover_v1';
  static const _fullScreenPageArtworkKey = 'appearance_full_screen_page_artwork_v1';

  // Playback preferences (1-13)
  static const _outputPrecisionKey = 'playback_output_precision_v1';
  static const _preferUsbDacKey = 'playback_prefer_usb_dac_v1';
  static const _bitPerfectOutputKey = 'playback_bit_perfect_v1';
  static const _loudnessNormalizationKey = 'playback_loudness_norm_v1';
  static const _disableLoudnessOnSpeakerKey =
      'playback_loudness_disable_speaker_v1';
  static const _automixEnabledKey = 'playback_automix_enabled_v1';
  static const _automixPerformanceKey = 'playback_automix_perf_v1';
  static const _spatialAudioKey = 'playback_spatial_audio_v1';
  static const _dolbyAtmosKey = 'playback_dolby_atmos_v1';
  static const _eqEnabledKey = 'playback_eq_enabled_v1';
  static const _eqBandsDbKey = 'playback_eq_7bands_db_v1';
  static const _eqBassDbKey = 'playback_eq_bass_db_v1';
  static const _eqTrebleDbKey = 'playback_eq_treble_db_v1';
  static const _eqBalanceKey = 'playback_eq_balance_v1';
  static const _eqPresetKey = 'playback_eq_preset_v1';

  // Content preferences (14-19)
  static const _preferMusicOnlyVersionKey = 'content_prefer_music_only_v1';
  static const _preferOriginalRecordingsKey = 'content_prefer_original_recordings_v1';
  static const _hideRecentsKey = 'content_hide_recents_v1';
  static const _hideVideosFromHomeKey = 'content_hide_videos_home_v1';
  static const _hideTopPicksKey = 'content_hide_top_picks_v1';
  static const _hideFindYourMoodKey = 'content_hide_find_mood_v1';
  static const _squareVideoThumbnailsKey = 'content_square_video_thumbs_v1';

  static const List<double> _defaultEqBandsDb = <double>[
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ];

  bool _hideStatusBarInPlayer = false;
  bool get hideStatusBarInPlayer => _hideStatusBarInPlayer;

  bool _liquidGlass = false;
  bool get liquidGlass => _liquidGlass;
  bool _glassPerformance = false;
  bool get glassPerformance => _glassPerformance;
  bool _adaptiveGlassPerformance = false;
  bool get effectiveGlassPerformance =>
      _glassPerformance || _adaptiveGlassPerformance;

  void useLighterGlassForSession() {
    if (_adaptiveGlassPerformance) return;
    _adaptiveGlassPerformance = true;
    if (!_glassPerformance) notifyListeners();
  }
  bool _glassProgressiveBlur = true;
  bool get glassProgressiveBlur => _glassProgressiveBlur;

  bool _seasonalExperience = true;
  bool get seasonalExperience => _seasonalExperience;

  bool _hinglishLyrics = true;
  bool get hinglishLyrics => _hinglishLyrics;

  bool _fullScreenCoverArt = true;
  bool get fullScreenCoverArt => _fullScreenCoverArt;

  bool _fullScreenPageArtwork = false;
  bool get fullScreenPageArtwork => _fullScreenPageArtwork;

  String _outputPrecision = 'pcm16';
  String get outputPrecision => _outputPrecision;

  bool _preferUsbDac = false;
  bool get preferUsbDac => _preferUsbDac;

  bool _bitPerfectOutput = false;
  bool get bitPerfectOutput => _bitPerfectOutput;

  bool _loudnessNormalization = false;
  bool get loudnessNormalization => _loudnessNormalization;

  bool _disableLoudnessOnSpeaker = true;
  bool get disableLoudnessOnSpeaker => _disableLoudnessOnSpeaker;

  bool _automixEnabled = false;
  bool get automixEnabled => _automixEnabled;

  String _automixPerformance = 'balanced';
  String get automixPerformance => _automixPerformance;

  bool _spatialAudio = false;
  bool get spatialAudio => _spatialAudio;

  bool _dolbyAtmos = false;
  bool get dolbyAtmos => _dolbyAtmos;

  bool _eqEnabled = false;
  bool get eqEnabled => _eqEnabled;

  List<double> _eqBandsDb = List<double>.from(_defaultEqBandsDb);
  List<double> get eqBandsDb => List<double>.unmodifiable(_eqBandsDb);

  double _eqBassDb = 0.0;
  double get eqBassDb => _eqBassDb;

  double _eqTrebleDb = 0.0;
  double get eqTrebleDb => _eqTrebleDb;

  double _eqBalance = 0.0;
  double get eqBalance => _eqBalance;

  String _eqPreset = 'Flat';
  String get eqPreset => _eqPreset;

  bool _preferMusicOnlyVersion = true;
  bool get preferMusicOnlyVersion => _preferMusicOnlyVersion;

  bool _preferOriginalRecordings = false;
  bool get preferOriginalRecordings => _preferOriginalRecordings;

  bool _hideRecents = false;
  bool get hideRecents => _hideRecents;

  bool _hideVideosFromHome = true;
  bool get hideVideosFromHome => _hideVideosFromHome;

  bool _hideTopPicks = false;
  bool get hideTopPicks => _hideTopPicks;

  bool _hideFindYourMood = true;
  bool get hideFindYourMood => _hideFindYourMood;

  bool _squareVideoThumbnails = false;
  bool get squareVideoThumbnails => _squareVideoThumbnails;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _hideStatusBarInPlayer = prefs.getBool(_hideStatusBarKey) ?? false;
      _liquidGlass = prefs.getBool(_liquidGlassKey) ?? false;
      _glassPerformance = prefs.getBool(_glassPerformanceKey) ?? false;
      _glassProgressiveBlur = prefs.getBool(_glassProgressiveBlurKey) ?? true;
      _seasonalExperience = prefs.getBool(_seasonalExperienceKey) ?? true;
      _hinglishLyrics = prefs.getBool(_hinglishLyricsKey) ?? true;
      _fullScreenCoverArt = prefs.getBool(_fullScreenCoverArtKey) ?? true;
      _fullScreenPageArtwork = prefs.getBool(_fullScreenPageArtworkKey) ?? false;

      _outputPrecision = prefs.getString(_outputPrecisionKey) ?? 'pcm16';
      _preferUsbDac = prefs.getBool(_preferUsbDacKey) ?? false;
      _bitPerfectOutput = prefs.getBool(_bitPerfectOutputKey) ?? false;
      _loudnessNormalization =
          prefs.getBool(_loudnessNormalizationKey) ?? false;
      _disableLoudnessOnSpeaker =
          prefs.getBool(_disableLoudnessOnSpeakerKey) ?? true;
      _automixEnabled = prefs.getBool(_automixEnabledKey) ?? false;
      _automixPerformance =
          prefs.getString(_automixPerformanceKey) ?? 'balanced';
      _spatialAudio = prefs.getBool(_spatialAudioKey) ?? false;
      _dolbyAtmos = prefs.getBool(_dolbyAtmosKey) ?? false;
      _eqEnabled = prefs.getBool(_eqEnabledKey) ?? false;

      final storedBands = prefs.getStringList(_eqBandsDbKey);
      if (storedBands != null && storedBands.length == 7) {
        _eqBandsDb = storedBands
            .map((v) => double.tryParse(v) ?? 0.0)
            .toList(growable: false);
      } else {
        _eqBandsDb = List<double>.from(_defaultEqBandsDb);
      }

      _eqBassDb = prefs.getDouble(_eqBassDbKey) ?? 0.0;
      _eqTrebleDb = prefs.getDouble(_eqTrebleDbKey) ?? 0.0;
      _eqBalance = prefs.getDouble(_eqBalanceKey) ?? 0.0;
      _eqPreset = prefs.getString(_eqPresetKey) ?? 'Flat';

      _preferMusicOnlyVersion =
          prefs.getBool(_preferMusicOnlyVersionKey) ?? true;
      _preferOriginalRecordings =
          prefs.getBool(_preferOriginalRecordingsKey) ?? false;
      _hideRecents = prefs.getBool(_hideRecentsKey) ?? false;
      _hideVideosFromHome = prefs.getBool(_hideVideosFromHomeKey) ?? true;
      _hideTopPicks = prefs.getBool(_hideTopPicksKey) ?? false;
      _hideFindYourMood = prefs.getBool(_hideFindYourMoodKey) ?? true;
      _squareVideoThumbnails =
          prefs.getBool(_squareVideoThumbnailsKey) ?? false;

      notifyListeners();
    } catch (_) {}
  }

  Future<void> setHideStatusBarInPlayer(bool value) async {
    if (_hideStatusBarInPlayer == value) return;
    _hideStatusBarInPlayer = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_hideStatusBarKey, value);
    } catch (_) {}
  }

  String? saveError;
  final _writes = <String, int>{};

  Future<void> _setAudio<T>(String key, T old, T next, void Function(T) apply,
      Future<bool> Function(SharedPreferences, T) persist) async {
    if (old == next) return;
    final version = (_writes[key] ?? 0) + 1;
    _writes[key] = version;
    saveError = null;
    apply(next);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_writes[key] != version) return;
      if (await persist(prefs, next)) return;
      await prefs.reload();
    } catch (_) {
      // Keep the displayed preference consistent with the last good write.
    }
    if (_writes[key] == version) {
      apply(old);
      saveError = 'Could not save that playback setting. The previous value was restored.';
      notifyListeners();
    }
  }

  Future<void> setLiquidGlass(bool value) =>
      _setAudio(_liquidGlassKey, _liquidGlass, value,
          (v) => _liquidGlass = v, (prefs, v) => prefs.setBool(_liquidGlassKey, v));

  Future<void> setSeasonalExperience(bool value) => _setAudio(
        _seasonalExperienceKey, _seasonalExperience, value,
        (v) => _seasonalExperience = v,
        (prefs, v) => prefs.setBool(_seasonalExperienceKey, v),
      );

  Future<void> setHinglishLyrics(bool value) => _setAudio(
        _hinglishLyricsKey, _hinglishLyrics, value,
        (v) => _hinglishLyrics = v,
        (prefs, v) => prefs.setBool(_hinglishLyricsKey, v),
      );

  Future<void> setGlassPerformance(bool value) => _setAudio(
        _glassPerformanceKey, _glassPerformance, value,
        (v) => _glassPerformance = v,
        (prefs, v) => prefs.setBool(_glassPerformanceKey, v),
      );

  Future<void> setGlassProgressiveBlur(bool value) => _setAudio(
        _glassProgressiveBlurKey, _glassProgressiveBlur, value,
        (v) => _glassProgressiveBlur = v,
        (prefs, v) => prefs.setBool(_glassProgressiveBlurKey, v),
      );

  Future<void> setFullScreenCoverArt(bool value) => _setAudio(
        _fullScreenCoverArtKey, _fullScreenCoverArt, value,
        (v) => _fullScreenCoverArt = v,
        (prefs, v) => prefs.setBool(_fullScreenCoverArtKey, v),
      );

  Future<void> setFullScreenPageArtwork(bool value) => _setAudio(
        _fullScreenPageArtworkKey, _fullScreenPageArtwork, value,
        (v) => _fullScreenPageArtwork = v,
        (prefs, v) => prefs.setBool(_fullScreenPageArtworkKey, v),
      );

  Future<void> setOutputPrecision(String value) async {
    await _setAudio(_outputPrecisionKey, _outputPrecision, value,
        (v) => _outputPrecision = v, (prefs, v) => prefs.setString(_outputPrecisionKey, v));
  }

  Future<void> setPreferUsbDac(bool value) async {
    await _setAudio(_preferUsbDacKey, _preferUsbDac, value,
        (v) => _preferUsbDac = v, (prefs, v) => prefs.setBool(_preferUsbDacKey, v));
  }

  Future<void> setBitPerfectOutput(bool value) async {
    await _setAudio(_bitPerfectOutputKey, _bitPerfectOutput, value,
        (v) => _bitPerfectOutput = v, (prefs, v) => prefs.setBool(_bitPerfectOutputKey, v));
  }

  Future<void> setLoudnessNormalization(bool value) async {
    await _setAudio(_loudnessNormalizationKey, _loudnessNormalization, value,
        (v) => _loudnessNormalization = v, (prefs, v) => prefs.setBool(_loudnessNormalizationKey, v));
  }

  Future<void> setDisableLoudnessOnSpeaker(bool value) async {
    await _setAudio(_disableLoudnessOnSpeakerKey, _disableLoudnessOnSpeaker, value,
        (v) => _disableLoudnessOnSpeaker = v, (prefs, v) => prefs.setBool(_disableLoudnessOnSpeakerKey, v));
  }

  Future<void> setAutomixEnabled(bool value) async {
    await _setAudio(_automixEnabledKey, _automixEnabled, value,
        (v) => _automixEnabled = v, (prefs, v) => prefs.setBool(_automixEnabledKey, v));
  }

  Future<void> setAutomixPerformance(String value) async {
    await _setAudio(_automixPerformanceKey, _automixPerformance, value,
        (v) => _automixPerformance = v, (prefs, v) => prefs.setString(_automixPerformanceKey, v));
  }

  Future<void> setSpatialAudio(bool value) async {
    await _setAudio(_spatialAudioKey, _spatialAudio, value,
        (v) => _spatialAudio = v, (prefs, v) => prefs.setBool(_spatialAudioKey, v));
  }

  Future<void> setDolbyAtmos(bool value) async {
    await _setAudio(_dolbyAtmosKey, _dolbyAtmos, value,
        (v) => _dolbyAtmos = v, (prefs, v) => prefs.setBool(_dolbyAtmosKey, v));
  }

  Future<void> setEqEnabled(bool value) async {
    await _setAudio(_eqEnabledKey, _eqEnabled, value,
        (v) => _eqEnabled = v, (prefs, v) => prefs.setBool(_eqEnabledKey, v));
  }

  Future<void> setEqBandsDb(List<double> value) async {
    if (value.length != 7) return;
    await _setAudio(_eqBandsDbKey, _eqBandsDb, List<double>.of(value),
        (v) => _eqBandsDb = v, (prefs, v) => prefs.setStringList(_eqBandsDbKey, v.map((db) => db.toString()).toList()));
  }

  Future<void> setEqBassDb(double value) async {
    await _setAudio(_eqBassDbKey, _eqBassDb, value,
        (v) => _eqBassDb = v, (prefs, v) => prefs.setDouble(_eqBassDbKey, v));
  }

  Future<void> setEqTrebleDb(double value) async {
    await _setAudio(_eqTrebleDbKey, _eqTrebleDb, value,
        (v) => _eqTrebleDb = v, (prefs, v) => prefs.setDouble(_eqTrebleDbKey, v));
  }

  Future<void> setEqBalance(double value) async {
    await _setAudio(_eqBalanceKey, _eqBalance, value,
        (v) => _eqBalance = v, (prefs, v) => prefs.setDouble(_eqBalanceKey, v));
  }

  Future<void> setEqPreset(String value) async {
    await _setAudio(_eqPresetKey, _eqPreset, value,
        (v) => _eqPreset = v, (prefs, v) => prefs.setString(_eqPresetKey, v));
  }

  Future<void> setPreferMusicOnlyVersion(bool value) async {
    if (_preferMusicOnlyVersion == value) return;
    _preferMusicOnlyVersion = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_preferMusicOnlyVersionKey, value);
    } catch (_) {}
  }

  Future<void> setPreferOriginalRecordings(bool value) => _setAudio(
        _preferOriginalRecordingsKey, _preferOriginalRecordings, value,
        (v) => _preferOriginalRecordings = v,
        (prefs, v) => prefs.setBool(_preferOriginalRecordingsKey, v),
      );

  Future<void> setHideRecents(bool value) async {
    if (_hideRecents == value) return;
    _hideRecents = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_hideRecentsKey, value);
    } catch (_) {}
  }

  Future<void> setHideVideosFromHome(bool value) async {
    if (_hideVideosFromHome == value) return;
    _hideVideosFromHome = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_hideVideosFromHomeKey, value);
    } catch (_) {}
  }

  Future<void> setHideTopPicks(bool value) async {
    if (_hideTopPicks == value) return;
    _hideTopPicks = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_hideTopPicksKey, value);
    } catch (_) {}
  }

  Future<void> setHideFindYourMood(bool value) async {
    if (_hideFindYourMood == value) return;
    _hideFindYourMood = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_hideFindYourMoodKey, value);
    } catch (_) {}
  }

  Future<void> setSquareVideoThumbnails(bool value) async {
    if (_squareVideoThumbnails == value) return;
    _squareVideoThumbnails = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_squareVideoThumbnailsKey, value);
    } catch (_) {}
  }
}
