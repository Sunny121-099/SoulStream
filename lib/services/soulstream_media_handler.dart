import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import 'player_manager.dart';

class SoulStreamMediaHandler extends BaseAudioHandler with SeekHandler {
  SoulStreamMediaHandler(this.player) {
    player.addListener(_publish);
    player.audioPlayer.playbackEventStream
        .listen((_) => _publish(), onError: (Object _) {});
  }

  final PlayerManager player;
  int? _publishedState;
  (Object?, Duration)? _publishedMedia;

  void _publish() {
    final audio = player.audioPlayer;
    final song = player.currentSong;
    if (song == null) return;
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

    final recovering = player.isLoadingTrack || player.isWaitingToRetry;
    final keepSession = player.playbackWanted &&
        (recovering || audio.processingState == ProcessingState.completed);
    final playing = audio.playing || keepSession;
    final processing = keepSession && !audio.playing
        ? AudioProcessingState.buffering
        : player.isLoadingTrack ? AudioProcessingState.loading
        : switch (audio.processingState) {
            ProcessingState.idle => AudioProcessingState.idle,
            ProcessingState.loading => AudioProcessingState.loading,
            ProcessingState.buffering => AudioProcessingState.buffering,
            ProcessingState.ready => AudioProcessingState.ready,
            ProcessingState.completed => AudioProcessingState.completed,
          };
    final previous = player.currentIndex > 0;
    final next = player.currentIndex + 1 < player.queue.length || player.canExtendCurrentQueue;
    final state = Object.hash(
        key,
        playing,
        processing,
        audio.speed,
        previous,
        next,
        audio.position.inSeconds,
        audio.bufferedPosition.inSeconds);
    if (_publishedState == state) return;
    _publishedState = state;
    final controls = [
      if (previous) MediaControl.skipToPrevious,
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
      updatePosition: recovering ? player.positionListenable.value : audio.position,
      bufferedPosition: audio.bufferedPosition,
      speed: audio.speed,
    ));
  }

  @override
  Future<void> play() async {
    if (!player.isPlaying && !player.playbackWanted) await player.togglePlayPause();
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

  @override
  Future<void> onTaskRemoved() => _stop(keepSelection: true);
}
