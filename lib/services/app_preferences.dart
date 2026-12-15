import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppPreferences extends ChangeNotifier {
  AppPreferences._();
  static final AppPreferences instance = AppPreferences._();

  static const int backupSchemaVersion = 1;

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
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _persistBool(String key, bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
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

  Map<String, dynamic> exportBackup() {
    return <String, dynamic>{
      'schemaVersion': backupSchemaVersion,
      'preferences': <String, bool>{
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

    Future<void> apply(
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

    await apply(
      'hideStatusBarInPlayer',
      _hideStatusBarKey,
      _hideStatusBarInPlayer,
      (v) => _hideStatusBarInPlayer = v,
    );
    await apply(
      'hideRecents',
      _hideRecentsKey,
      _hideRecents,
      (v) => _hideRecents = v,
    );
    await apply(
      'hideVideosFromHome',
      _hideVideosFromHomeKey,
      _hideVideosFromHome,
      (v) => _hideVideosFromHome = v,
    );
    await apply(
      'hideTopPicks',
      _hideTopPicksKey,
      _hideTopPicks,
      (v) => _hideTopPicks = v,
    );
    await apply(
      'hideFindYourMood',
      _hideFindYourMoodKey,
      _hideFindYourMood,
      (v) => _hideFindYourMood = v,
    );
    await apply(
      'squareVideoThumbnails',
      _squareVideoThumbnailsKey,
      _squareVideoThumbnails,
      (v) => _squareVideoThumbnails = v,
    );
    await apply(
      'showTotalDuration',
      _showTotalDurationKey,
      _showTotalDuration,
      (v) => _showTotalDuration = v,
    );
    await apply(
      'blurUnfocusedLyrics',
      _blurUnfocusedLyricsKey,
      _blurUnfocusedLyrics,
      (v) => _blurUnfocusedLyrics = v,
    );
    await apply(
      'noRepeatInSession',
      _noRepeatInSessionKey,
      _noRepeatInSession,
      (v) => _noRepeatInSession = v,
    );
    await apply(
      'hideSongStatus',
      _hideSongStatusKey,
      _hideSongStatus,
      (v) => _hideSongStatus = v,
    );
    await apply(
      'showStatsForNerds',
      _showStatsForNerdsKey,
      _showStatsForNerds,
      (v) => _showStatsForNerds = v,
    );

    if (importedCount > 0) {
      notifyListeners();
    }

    return importedCount;
  }
}
