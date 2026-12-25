import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import 'player_manager.dart';

class SoulStreamMediaHandler extends BaseAudioHandler with SeekHandler {
  SoulStreamMediaHandler(this.player) {
    player.addListener(_publish);
    _watchOutput();
  }

  final PlayerManager player;
  AudioPlayer? _watched;
  StreamSubscription<PlaybackEvent>? _events;
  void _watchOutput() {
    if (identical(_watched, player.audioPlayer)) return;
    unawaited(_events?.cancel());
    _watched = player.audioPlayer;
    _events = _watched!.playbackEventStream.listen((_) => _publish(), onError: (Object _) {});
  }
  int? _publishedState;
  (Object?, Duration)? _publishedMedia;

  void _publish() {
    _watchOutput();
    final audio = player.audioPlayer;
    final song = player.currentSong;
    if (song == null) {
      if (_publishedMedia != null) {
        _publishedMedia = null;
        _publishedState = null;
        mediaItem.add(null);
        playbackState.add(PlaybackState());
      }
      return;
    }
    final key = (song, player.duration);
    if (_publishedMedia != key) {
      _publishedMedia = key;
      mediaItem.add(MediaItem(
        id: song.id,
        title: song.title,
        artist: song.artist,
        album: song.album,
        duration: player.duration > Duration.zero ? player.duration : null,
        artUri: song.imageUrl.startsWith('https://')
            ? Uri.tryParse(song.imageUrl)
            : null,
      ));
    }

    final playing = player.mediaPlaybackRequested;
    final processing = player.mediaPlaybackOpening
        ? AudioProcessingState.buffering
        : player.isLoadingTrack
        ? AudioProcessingState.loading
        : switch (audio.processingState) {
            ProcessingState.idle => AudioProcessingState.idle,
            ProcessingState.loading => AudioProcessingState.loading,
            ProcessingState.buffering => AudioProcessingState.buffering,
            ProcessingState.ready => AudioProcessingState.ready,
            ProcessingState.completed => AudioProcessingState.completed,
          };
    final next = player.currentIndex + 1 < player.queue.length;
    // Never advertise position/buffer data belonging to the outgoing track.
    final position = player.mediaPlaybackOpening
        ? player.positionListenable.value : audio.position;
    final buffered = player.mediaPlaybackOpening
        ? player.bufferedListenable.value : audio.bufferedPosition;
    final state = Object.hash(
        key,
        playing,
        processing,
        audio.speed,
        next,
        position.inSeconds,
        buffered.inSeconds);
    if (_publishedState == state) return;
    _publishedState = state;
    final controls = [
      MediaControl.skipToPrevious,
      playing ? MediaControl.pause : MediaControl.play,
      if (next) MediaControl.skipToNext,
    ];
    playbackState.add(PlaybackState(
      controls: controls,
      androidCompactActionIndices:
          List.generate(controls.length, (index) => index),
      systemActions: const {MediaAction.seek},
      processingState: processing,
      playing: playing,
      updatePosition: position,
      bufferedPosition: buffered,
      speed: audio.speed,
    ));
  }

  @override
  Future<void> play() async {
    if (player.mediaPlaybackRequested) return;
    if (player.isSoulmateGuest) {
      await player.togglePlayPause();
    } else {
      await player.resumePlayback();
    }
  }

  @override
  Future<void> pause() => player.pausePlayback();

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> skipToNext() => player.playNext();

  @override
  Future<void> skipToPrevious() => player.playPrevious();

  @override
  Future<void> stop() => _stop(keepSelection: false);

  Future<void> _stop({required bool keepSelection}) async {
    await player.stopPlayback(keepSelection: keepSelection);
    mediaItem.add(null);
    _publishedMedia = null;
    _publishedState = null;
    await super.stop();
  }

  /// Detach this observer when the isolated test handler is torn down.
  Future<void> detachPlayer() async {
    player.removeListener(_publish);
    await _events?.cancel();
  }

  @override
  Future<void> onTaskRemoved() => _stop(keepSelection: true);
}
