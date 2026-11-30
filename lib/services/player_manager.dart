import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/song.dart';
import 'usage_tracker.dart';

class PlayerManager extends ChangeNotifier {
  static final PlayerManager _instance = PlayerManager._internal();
  factory PlayerManager() => _instance;

  final AudioPlayer _audioPlayer = AudioPlayer();
  AudioPlayer get audioPlayer => _audioPlayer;

  Song? _currentSong;
  Song? get currentSong => _currentSong;

  List<Song> _queue = [];
  List<Song> get queue => List.unmodifiable(_queue);
  int _currentIndex = -1;

  bool _isPlaying = false;
  bool get isPlaying => _isPlaying;

  bool _isLooping = false;
  bool get isLooping => _isLooping;

  Duration _position = Duration.zero;
  Duration get position => _position;

  Duration _duration = Duration.zero;
  Duration get duration => _duration;

  String? _playbackError;
  String? get playbackError => _playbackError;

  List<Song> _favorites = [];
  List<Song> get favorites => List.unmodifiable(_favorites);

  static const String _favKey = 'favorite_songs';

  PlayerManager._internal() {
    _initAudioPlayer();
    _loadFavorites();
  }

  void _initAudioPlayer() {
    _audioPlayer.playerStateStream.listen((state) {
      _isPlaying = state.playing;
      UsageTracker().setPlaying(state.playing);
      if (state.processingState == ProcessingState.completed) {
        _handleTrackCompleted();
      }
      notifyListeners();
    });

    _audioPlayer.positionStream.listen((pos) {
      _position = pos;
      notifyListeners();
    });

    _audioPlayer.durationStream.listen((dur) {
      _duration = dur ?? Duration.zero;
      notifyListeners();
    });
  }

  Future<void> _handleTrackCompleted() async {
    if (_isLooping) {
      await _audioPlayer.seek(Duration.zero);
      await _audioPlayer.play();
      return;
    }
    if (_queue.isNotEmpty && _currentIndex + 1 < _queue.length) {
      await playNext();
    } else {
      await _audioPlayer.pause();
      await _audioPlayer.seek(Duration.zero);
    }
  }

  Future<void> _loadFavorites() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? jsonStr = prefs.getString(_favKey);
      if (jsonStr != null) {
        final List list = jsonDecode(jsonStr);
        _favorites = list
            .map((item) => Song.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _saveFavorites() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _favorites.map((song) => song.toJson()).toList();
      await prefs.setString(_favKey, jsonEncode(list));
    } catch (_) {}
  }

  bool _matchesSong(Song a, Song b) {
    if (a.id.isNotEmpty && b.id.isNotEmpty) {
      return a.id == b.id;
    }
    return a.title == b.title && a.artist == b.artist;
  }

  bool isCurrentSong(Song song) {
    final current = _currentSong;
    return current != null && _matchesSong(current, song);
  }

  bool isFavorite(Song song) {
    return _favorites.any((item) => _matchesSong(item, song));
  }

  void toggleFavorite(Song song) {
    if (isFavorite(song)) {
      _favorites.removeWhere((item) => _matchesSong(item, song));
    } else {
      _favorites.add(song);
    }
    _saveFavorites();
    notifyListeners();
  }

  void toggleLooping() {
    _isLooping = !_isLooping;
    notifyListeners();
  }

  void clearError() {
    if (_playbackError != null) {
      _playbackError = null;
      notifyListeners();
    }
  }

  Future<void> playSong(Song song, {List<Song>? queue}) async {
    if (queue != null && queue.isNotEmpty) {
      _queue = List<Song>.from(queue);
      _currentIndex = _queue.indexWhere((s) => _matchesSong(s, song));
      if (_currentIndex == -1) {
        _queue.add(song);
        _currentIndex = _queue.length - 1;
      }
    } else {
      _queue = [song];
      _currentIndex = 0;
    }

    _currentSong = song;
    _playbackError = null;
    notifyListeners();

    try {
      if (song.isAsset) {
        await _audioPlayer.setAsset(song.audioUrl);
      } else {
        await _audioPlayer.setUrl(song.audioUrl);
      }
      await _audioPlayer.play();
    } catch (e) {
      _playbackError = 'Unable to play "${song.title}".';
      debugPrint('Error playing song: $e');
      notifyListeners();
    }
  }

  Future<void> togglePlayPause() async {
    if (_audioPlayer.playing) {
      await _audioPlayer.pause();
    } else {
      await _audioPlayer.play();
    }
  }

  Future<void> seek(Duration position) async {
    await _audioPlayer.seek(position);
  }

  Future<void> playNext() async {
    if (_queue.isNotEmpty && _currentIndex + 1 < _queue.length) {
      _currentIndex++;
      await playSong(_queue[_currentIndex], queue: _queue);
    }
  }

  Future<void> playPrevious() async {
    if (_queue.isNotEmpty && _currentIndex - 1 >= 0) {
      _currentIndex--;
      await playSong(_queue[_currentIndex], queue: _queue);
    }
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    super.dispose();
  }
}
