import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tracks daily in-app and active playback time, persisted per calendar day.
class UsageTracker extends ChangeNotifier {
  static final UsageTracker _instance = UsageTracker._internal();
  factory UsageTracker() => _instance;

  UsageTracker._internal();

  static const String _dateKey = 'usage_date';
  static const String _appSecondsKey = 'usage_app_seconds';
  static const String _listeningSecondsKey = 'usage_listening_seconds';

  Timer? _ticker;
  bool _initialized = false;
  bool _isPlaying = false;
  int _appSeconds = 0;
  int _listeningSeconds = 0;
  String _currentDate = _todayKey();

  int get appSeconds => _appSeconds;
  int get listeningSeconds => _listeningSeconds;

  String get formattedAppTime => formatDurationSeconds(_appSeconds);
  String get formattedListeningTime => formatDurationSeconds(_listeningSeconds);

  /// Starts the 1-second usage ticker after loading persisted daily totals.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await _load();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void setPlaying(bool playing) {
    _isPlaying = playing;
  }

  void _onTick() {
    final today = _todayKey();
    if (today != _currentDate) {
      _currentDate = today;
      _appSeconds = 0;
      _listeningSeconds = 0;
    }

    _appSeconds++;
    if (_isPlaying) {
      _listeningSeconds++;
    }

    if (_appSeconds % 10 == 0) {
      _save();
    }
    notifyListeners();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedDate = prefs.getString(_dateKey);
      final today = _todayKey();
      if (savedDate == today) {
        _currentDate = today;
        _appSeconds = prefs.getInt(_appSecondsKey) ?? 0;
        _listeningSeconds = prefs.getInt(_listeningSecondsKey) ?? 0;
      } else {
        _currentDate = today;
        _appSeconds = 0;
        _listeningSeconds = 0;
        await _save();
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_dateKey, _currentDate);
      await prefs.setInt(_appSecondsKey, _appSeconds);
      await prefs.setInt(_listeningSecondsKey, _listeningSeconds);
    } catch (_) {}
  }

  static String _todayKey([DateTime? now]) {
    final d = now ?? DateTime.now();
    final month = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$month-$day';
  }

  static String formatDurationSeconds(int totalSeconds) {
    if (totalSeconds < 60) {
      return '${totalSeconds}s';
    }
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    if (hours > 0) {
      return '${hours}h ${minutes}m';
    }
    return '${minutes}m';
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}
