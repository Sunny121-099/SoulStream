import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';

class HiddenRecording {
  const HiddenRecording(this.key, this.title, this.artist);
  final String key;
  final String title;
  final String artist;

  Map<String, String> toJson() => {'key':key, 'title':title, 'artist':artist};
}

/// Device-local recommendation exclusion; never a playback access rule.
class DislikedTracks extends ChangeNotifier {
  DislikedTracks() { ready = _load(); }
  static final instance = DislikedTracks();
  static const storageKey = 'hidden_recommendation_recordings_v1';
  final _hidden = <String, HiddenRecording>{};
  late final Future<void> ready;
  bool _isReady = false;
  bool get isReady => _isReady;
  Future<void> _writes = Future.value();

  static final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
  static String? recordingKey(Song song) {
    final legacy = _legacyRecordingKey(song);
    if (legacy == null || legacy.startsWith('yt:')) return legacy;
    // Downloaded catalog tracks carry the exact source video identity even
    // when their local playback id is unrelated to the online entry.
    final downloaded = song.downloadVideoId.trim();
    return _videoId.hasMatch(downloaded) ? 'yt:$downloaded' : legacy;
  }

  static String? _legacyRecordingKey(Song song) {
    if (song.isLiveRadio) return null;
    final video = song.youtubeVideoId.trim();
    if (_videoId.hasMatch(video)) return 'yt:$video';
    final id = song.id.trim();
    if (id.startsWith('yt_') && _videoId.hasMatch(id.substring(3))) {
      return 'yt:${id.substring(3)}';
    }
    // Other sources use their existing stable catalog/local track ID, not
    // title/artist guesses, signed audio URLs or file contents.
    return id.isEmpty ? null : 'track:${sha256.convert(utf8.encode(id))}';
  }

  bool hides(Song song) => _hidden.containsKey(recordingKey(song)) ||
      _hidden.containsKey(_legacyRecordingKey(song));
  List<HiddenRecording> get entries => List.unmodifiable(_hidden.values);

  /// A display-only projection for recency lists. Keep the saved history
  /// intact for usage/counts and restore it immediately when a dislike is undone.
  List<Song> visibleRecents(Iterable<Song> tracks) =>
      tracks.where((song) => !hides(song)).toList(growable: false);

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw != null) {
        final data = jsonDecode(raw);
        if (data is List) {
          for (final row in data.whereType<Map>()) {
            final key = row['key'];
            final title = row['title'];
            final artist = row['artist'];
            if (key is String && title is String && artist is String) {
              _hidden[key] = HiddenRecording(key, title, artist);
            }
          }
        }
      }
    } catch (_) {
      // A malformed preference cannot block music playback.
    }
    _isReady = true;
    notifyListeners();
  }

  Future<bool?> toggle(Song song) async {
    final key = recordingKey(song);
    if (key == null) return null;
    final previous = _writes;
    final operation = previous.then((_) async {
      await ready;
      final hidden = !hides(song);
      final next = {..._hidden};
      if (hidden) {
        next[key] = HiddenRecording(key, song.title, song.artist);
      } else {
        next.remove(key);
        // Older versions could store a download under its local track id.
        // A visible undo must also clear that prior exact local alias.
        next.remove(_legacyRecordingKey(song));
      }
      return await _save(next) ? hidden : null;
    });
    _writes = operation.then<void>((_) {});
    return operation;
  }

  Future<bool> unhide(String key) async {
    final operation = _writes.then((_) async {
      await ready;
      if (!_hidden.containsKey(key)) return true;
      return _save({..._hidden}..remove(key));
    });
    _writes = operation.then<void>((_) {});
    return operation;
  }

  Future<bool> _save(Map<String, HiddenRecording> next) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(storageKey,
          jsonEncode(next.values.map((entry) => entry.toJson()).toList()))) {
        return false;
      }
      _hidden..clear()..addAll(next);
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// Removes only automatically added items. Identity-set membership protects
/// manually chosen duplicate recordings and the currently selected song.
int pruneHiddenAutomaticTracks({
  required List<Song> queue,
  required Set<Song> automatic,
  required int currentIndex,
  required bool Function(Song) hidden,
  required void Function(Song) removed,
}) {
  var index = currentIndex;
  for (var i = queue.length - 1; i >= 0; i--) {
    final candidate = queue[i];
    if (i == currentIndex || !automatic.contains(candidate) || !hidden(candidate)) continue;
    queue.removeAt(i);
    automatic.remove(candidate);
    removed(candidate);
    if (i < index) index--;
  }
  return index;
}
