import '../models/song.dart';
import '../models/playback_origin.dart';

enum ListAutoPlayMode { continueList, similarSongs }

/// The queue remembers which items belonged to the initial list. Manual
/// additions are never parked by a mode change. Parked tracks are left intact
/// until the user returns to the list, or a radio lookup genuinely runs dry.
class ListAutoPlaySession {
  bool active = false;
  ListAutoPlayMode mode = ListAutoPlayMode.continueList;
  final _owned = Set<Song>.identity();
  final _parked = <Song>[];

  bool get hasParked => _parked.isNotEmpty;
  bool owns(Song song) => _owned.contains(song);

  static bool isListOrigin(List<Song>? queue, String? title, PlaybackOrigin? origin) {
    if (queue == null || queue.isEmpty || title == 'Soulmate' || title == 'Shared song') {
      return false;
    }
    if (queue.length > 1) return true;
    return const {'Liked Songs', 'Downloads', 'Downloaded & Local Songs', 'Local Music'}
            .contains(title) ||
        origin?.type == OriginType.playlist ||
        origin?.type == OriginType.catalogPlaylist ||
        origin?.type == OriginType.album;
  }

  void start(List<Song> queue, {required bool listOrigin}) {
    clear();
    active = listOrigin;
    if (active) _owned.addAll(queue);
  }

  void clear() {
    active = false;
    mode = ListAutoPlayMode.continueList;
    _owned.clear();
    _parked.clear();
  }

  void forget(Song song) {
    _owned.remove(song);
    _parked.removeWhere((item) => identical(item, song));
  }

  bool forgetWhere(bool Function(Song) matches) {
    final count = _parked.length;
    _owned.removeWhere(matches);
    _parked.removeWhere(matches);
    return count != _parked.length;
  }

  void replace(Song old, Song next) {
    if (_owned.remove(old)) _owned.add(next);
  }

  /// Only original, unplayed list members are removed. All manual additions,
  /// current audio and played history retain their object identities.
  int park(List<Song> queue, int currentIndex, {
    required bool shuffling,
    required Set<Song> visited,
    required List<Song> played,
  }) {
    if (!active || currentIndex < 0 || currentIndex >= queue.length) return currentIndex;
    final current = queue[currentIndex];
    final history = Set<Song>.identity()..addAll(played)..addAll(visited);
    final parked = <Song>[];
    for (var i = queue.length - 1; i >= 0; --i) {
      final item = queue[i];
      if (identical(item, current) || !_owned.contains(item) ||
          history.contains(item) || (!shuffling && i < currentIndex)) continue;
      parked.add(queue.removeAt(i));
    }
    _parked.addAll(parked.reversed);
    mode = ListAutoPlayMode.similarSongs;
    return queue.indexOf(current);
  }

  /// Restore the exact remaining original list order after manual additions.
  /// Previously played radio history is kept for the Previous control.
  int resume(List<Song> queue, int currentIndex, {
    required Set<Song> automatic,
    required List<Song> played,
    required bool shuffling,
    required Set<Song> visited,
    required bool Function(Song) allowed,
  }) {
    if (!active || currentIndex < 0 || currentIndex >= queue.length) return currentIndex;
    final current = queue[currentIndex];
    final history = Set<Song>.identity()..addAll(played)..addAll(visited);
    for (var i = queue.length - 1; i >= 0; --i) {
      final item = queue[i];
      if (i == currentIndex || (!shuffling && i < currentIndex)) continue;
      if (automatic.contains(item) && !history.contains(item)) {
        automatic.remove(item);
        queue.removeAt(i);
      }
    }
    for (final item in _parked) {
      if (allowed(item)) queue.add(item);
    }
    _parked.clear();
    mode = ListAutoPlayMode.continueList;
    return queue.indexOf(current);
  }

  Map<String, dynamic>? snapshot(List<Song> queue) {
    if (!active) return null;
    return {
      'mode': mode.name,
      'activeList': [for (var i = 0; i < queue.length; ++i) if (_owned.contains(queue[i])) i],
      'parked': _parked.map((song) => song.toJson()).toList(),
    };
  }

  /// Restore checkpointed original entries by their object identity. Existing
  /// checkpoint filters may remove invalid tracks; the caller supplies an
  /// index-to-instance mapping from the original checkpoint.
  void restore(Object? raw, Map<int, Song> restored, bool Function(Song) allowed) {
    clear();
    if (raw is! Map || raw['activeList'] is! List || raw['parked'] is! List) return;
    active = true;
    mode = raw['mode'] == ListAutoPlayMode.similarSongs.name
        ? ListAutoPlayMode.similarSongs : ListAutoPlayMode.continueList;
    for (final index in (raw['activeList'] as List).whereType<int>()) {
      final item = restored[index];
      if (item != null) _owned.add(item);
    }
    for (final data in raw['parked'] as List) {
      try {
        final item = Song.fromJson(Map<String, dynamic>.from(data as Map));
        if (allowed(item)) {
          _owned.add(item);
          _parked.add(item);
        }
      } catch (_) {}
    }
  }
}

/// A playback request / mode generation gets at most two catalog lookups.
/// A deliberate new retry can start another generation; automatic retries
/// cannot restart the budget on polling or playback-completed callbacks.
class AutoPlayAttemptBudget {
  int? _request;
  int? _generation;
  int _attempts = 0;
  bool exhausted(int request, int generation) =>
      _request == request && _generation == generation && _attempts >= 2;
  bool reserve(int request, int generation) {
    if (_request != request || _generation != generation) {
      _request = request;
      _generation = generation;
      _attempts = 0;
    }
    if (exhausted(request, generation)) return false;
    _attempts++;
    return true;
  }
}
