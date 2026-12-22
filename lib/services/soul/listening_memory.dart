import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

enum DayPart {
  morning,
  afternoon,
  evening,
  night;

  static DayPart at(DateTime time) => switch (time.hour) {
    >= 5 && < 12 => morning,
    >= 12 && < 17 => afternoon,
    >= 17 && < 22 => evening,
    _ => night,
  };
}

/// Only local counters for catalog recordings still in the user's history.
/// No coordinates, timestamps, audio, identifiers from analytics or account data.
class ListeningMemory {
  static const storageKey = 'soul_listens_v1';
  final _counts = <String, List<int>>{};
  SharedPreferences? _prefs;
  int _revision = 0;
  int get revision => _revision;

  int completed(String id, [DayPart? part]) {
    final row = _counts[id];
    if (row == null) return 0;
    if (part != null) return row[part.index];
    return row.take(4).fold(0, (n, value) => n + value);
  }

  int skipped(String id) => _counts[id]?.last ?? 0;

  Future<void> load(SharedPreferences prefs) async {
    _prefs = prefs;
    try {
      final data = jsonDecode(prefs.getString(storageKey) ?? '{}') as Map;
      for (final entry in data.entries.take(160)) {
        final row = entry.value;
        if (entry.key is String &&
            row is List &&
            row.length == 5 &&
            row.every((n) => n is int && n >= 0 && n <= 20)) {
          _counts[entry.key as String] = List<int>.from(row);
        }
      }
    } catch (_) {
      _counts.clear();
    }
  }

  Future<void> _write() async {
    try {
      if (_counts.isEmpty) {
        await _prefs?.remove(storageKey);
      } else {
        await _prefs?.setString(storageKey, jsonEncode(_counts));
      }
    } catch (_) {
      // Storage limits cannot interfere with listening.
    }
  }

  void clear() {
    _counts.clear();
    _revision++;
    unawaited(_write());
  }

  void retain(Set<String> history) {
    final length = _counts.length;
    _counts.removeWhere((id, _) => !history.contains(id));
    if (length != _counts.length) {
      _revision++;
      unawaited(_write());
    }
  }

  void record(String id, DayPart part, {required bool completed}) {
    if (id.isEmpty) return;
    final row = _counts.remove(id) ?? [0, 0, 0, 0, 0];
    if (completed) {
      row[part.index] = (row[part.index] + 1).clamp(0, 20);
      row[4] = 0;
    } else {
      row[4] = (row[4] + 1).clamp(0, 3);
    }
    _counts[id] = row;
    if (_counts.length > 160) _counts.remove(_counts.keys.first);
    _revision++;
    unawaited(_write());
  }
}

/// Passive samples only. Count media actually traversed, never a seek to the
/// end. An early switch from healthy playback is weak, reversible evidence.
class ListenObserver {
  ListenObserver(this.memory);
  final ListeningMemory memory;
  String? _id;
  int _duration = 0, _last = 0, _played = 0;
  bool _continuous = false, _healthy = false, _finished = false;
  DayPart _part = DayPart.night;

  void reset() {
    _id = null;
    _last = _played = _duration = 0;
    _continuous = _healthy = _finished = false;
  }

  void sample({
    required String id,
    required DateTime now,
    required Duration position,
    required Duration duration,
    required bool healthy,
    bool ended = false,
    bool interrupted = false,
  }) {
    final ms = position.inMilliseconds;
    if (_id != id || (_finished && ms < 1500 && healthy)) {
      if (_id != null &&
          id.isNotEmpty &&
          _healthy &&
          _continuous &&
          !_finished &&
          !interrupted &&
          _duration >= 60000 &&
          _played >= 4000 &&
          _last < 20000 &&
          _last * 4 < _duration) {
        memory.record(_id!, _part, completed: false);
      }
      reset();
      if (id.isEmpty) return;
      _id = id;
      _part = DayPart.at(now);
      _continuous = ms <= 1500;
      _last = ms;
    }
    final delta = ms - _last;
    if (interrupted || delta < -400 || delta > 3000) _continuous = false;
    if ((healthy || ended) && _healthy && delta > 0 && delta <= 3000) {
      _played += delta;
    }
    if (duration > Duration.zero) _duration = duration.inMilliseconds;
    _last = ms;
    _healthy = healthy;
    if (!_finished &&
        _duration >= 30000 &&
        _played >= _duration * .88 &&
        (ended || (healthy && ms >= _duration - 750)) &&
        ms >= _duration - 1500) {
      memory.record(id, _part, completed: true);
      _finished = true;
    }
  }
}
