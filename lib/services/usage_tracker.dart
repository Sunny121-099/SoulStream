import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/song.dart';
import 'listening_insights.dart';

/// Tracks daily in-app and active playback time, persisted per calendar day.
class UsageTracker extends ChangeNotifier {
  static final UsageTracker _instance = UsageTracker._internal();
  factory UsageTracker() => _instance;

  UsageTracker._internal();

  static const String _dateKey = 'usage_date';
  static const String _appSecondsKey = 'usage_app_seconds';
  static const String _listeningSecondsKey = 'usage_listening_seconds';
  static const String _totalListeningKey = 'usage_total_listening_seconds';
  static const String _totalPlaysKey = 'usage_total_plays';
  static const String _memberSinceKey = 'usage_member_since';
  static const String _insightsKey = 'usage_local_listening_details_v1';
  final ListeningLedger _ledger = ListeningLedger();
  Future<void> _insightsWrite = Future<void>.value();
  Song? _activeSong;
  bool _insightsDirty = false;
  bool _insightsReady = false;
  bool _detailsClearedBeforeLoad = false;
  List<ListeningEntry> get listeningDetails => _ledger.entries;

  void clearListeningDetails() {
    if (!_insightsReady) _detailsClearedBeforeLoad = true;
    _ledger.clear();
    _insightsDirty = true;
    _persistInsights();
    notifyListeners();
  }

  void _persistInsights() {
    if (!_insightsReady || !_insightsDirty) return;
    _insightsDirty = false;
    _insightsWrite = _insightsWrite.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.setString(_insightsKey, _ledger.encode())) {
          _insightsDirty = true;
        }
      } catch (_) {
        _insightsDirty = true;
      }
    });
  }

  Timer? _ticker;
  bool _initialized = false;
  bool _isPlaying = false;
  int _appSeconds = 0;
  int _listeningSeconds = 0;
  int _totalListeningSeconds = 0;
  int _totalPlays = 0;
  String _memberSince = '';
  String _currentDate = _todayKey();

  int get appSeconds => _appSeconds;
  int get listeningSeconds => _listeningSeconds;
  int get totalListeningSeconds => _totalListeningSeconds;
  int get totalListeningMinutes => _totalListeningSeconds ~/ 60;
  int get totalPlays => _totalPlays;
  String get memberSinceLabel {
    if (_memberSince.isNotEmpty) return _memberSince;
    final now = DateTime.now();
    return '${now.month.toString().padLeft(2, '0')}/${(now.year % 100).toString().padLeft(2, '0')}';
  }

  void recordPlay([Song? song]) {
    _totalPlays++;
    if (song != null) {
      _ledger.add(song, DateTime.now(), plays: 1);
      _insightsDirty = true;
      _persistInsights();
    }
    unawaited(_saveTotals());
    notifyListeners();
  }

  String get formattedAppTime => formatDurationSeconds(_appSeconds);
  String get formattedListeningTime => formatDurationSeconds(_listeningSeconds);

  /// Starts the 1-second usage ticker after loading persisted daily totals.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await _load();
    _insightsReady = true;
    _persistInsights();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void setPlaying(bool playing, {Song? song}) {
    _isPlaying = playing;
    _activeSong = playing ? song : null;
    if (!playing) _persistInsights();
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
      _totalListeningSeconds++;
      final song = _activeSong;
      if (song != null) {
        _ledger.add(song, DateTime.now(), seconds: 1);
        _insightsDirty = true;
      }
    }

    if (_appSeconds % 10 == 0) {
      _save();
      unawaited(_saveTotals());
      _persistInsights();
    }
    notifyListeners();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedDate = prefs.getString(_dateKey);
      final today = _todayKey();
      _totalListeningSeconds = prefs.getInt(_totalListeningKey) ?? 0;
      _totalPlays = prefs.getInt(_totalPlaysKey) ?? 0;
      if (!_detailsClearedBeforeLoad) _ledger.load(prefs.getString(_insightsKey));
      _memberSince = prefs.getString(_memberSinceKey) ?? '';
      if (_memberSince.isEmpty) {
        final now = DateTime.now();
        _memberSince =
            '${now.month.toString().padLeft(2, '0')}/${(now.year % 100).toString().padLeft(2, '0')}';
        await prefs.setString(_memberSinceKey, _memberSince);
      }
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

  Future<void> _saveTotals() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_totalListeningKey, _totalListeningSeconds);
      await prefs.setInt(_totalPlaysKey, _totalPlays);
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
