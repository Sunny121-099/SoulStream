// Private integration draft; requires patches/player_manager_guest_mode.patch.
import 'dart:async';

import '../models/song.dart';
import 'ai_catalog_policy.dart';
import 'player_manager.dart';
import 'soulmate_firebase_transport.dart';
import 'soulmate_session.dart';
import 'youtube_api_service.dart';

final _video = RegExp(r'^[A-Za-z0-9_-]{11}$');

/// MVP is limited to existing, locally supported exact YouTube Music IDs.
/// Do not turn an arbitrary room-supplied URL into an audio source.
bool supportedSoulmateSong(Song? song) => song != null && song.isYouTubeMusic &&
    _video.hasMatch(song.youtubeVideoId) && AiCatalogPolicy.allowsSong(song);

class SoulmatePlayerBridge {
  SoulmatePlayerBridge(this.player, this.transport, this.token, {required this.host});
  final PlayerManager player;
  final FirebaseSoulmateTransport transport;
  final String token;
  final bool host;
  final _failures = StreamController<String>.broadcast();
  Stream<String> get failures => _failures.stream;

  StreamSubscription<SoulmateRoom?>? _roomSub;
  StreamSubscription<bool>? _connectSub;
  Timer? _tick;
  SoulmateRoom? _room;
  SoulmateGuestState? _guest;
  SoulmatePlayback? _lastAccepted;
  SoulmatePlayback? _lastPublished;
  SoulmatePlayback? _pendingHostCommand;
  Future<void> _inFlight = Future.value();
  bool _busy = false;
  bool _reconcileAgain = false;
  bool _hostObserversAttached = false;
  bool _closing = false;
  bool _guestPrepared = false;
  Future<void>? _startFuture;
  Future<void>? _closeFuture;
  int _lastHostPublish = 0;

  Future<void> start() => _startFuture ??= _start();

  Future<void> _start() async {
    if (_closing || !transport.connected) throw StateError('Room unavailable');
    if (!host) {
      if (player.isSoulmateGuest) throw StateError('Already in Soulmate');
      try {
        await player.beginSoulmateGuest();
      } finally {
        _guestPrepared = player.isSoulmateGuest;
      }
      if (_closing) return;
      _guest = SoulmateGuestState(transport.uid)..start(token);
      player.soulmateGuestCommand = _sendGuestCommand;
    }
    _roomSub = transport.watchApprovedRoom(token).listen((room) {
      if (_closing) return;
      if (room == null) {
        _failure('Room closed or no longer accessible');
        return;
      }
      // A superseded snapshot must not replace the accepted room state or
      // interrupt an in-flight newer instruction. Equal revisions still
      // carry current membership and the authoritative Firebase timestamp.
      final acceptedRevision = host
          ? (_lastPublished?.revision ?? 0)
          : (_lastAccepted?.revision ?? 0);
      if (room.playback.revision < acceptedRevision) return;
      _room = room;
      if (host) {
        final remote = room.playback;
        _lastPublished = remote;
        if (acceptedRevision < remote.revision) {
          _pendingHostCommand = remote.actorUid != null &&
              remote.actorUid != transport.uid &&
              room.participants.containsKey(remote.actorUid) ? remote : null;
        }
      } else {
        final next = _guest!.accept(token, room, transport.serverNowMs);
        if (next != null) _lastAccepted = next;
      }
      _schedule(queueIfBusy: true);
    }, onError: (Object _) => _failure('Room access ended'));
    _connectSub = transport.connectivity.listen((connected) {
      // Reconnect requires an explicit new join to avoid stale delayed writes.
      if (!connected) _failure('Disconnected. Rejoin to sync again.');
    });
    if (host) {
      player.blockSoulmateLossless(this, true);
      // Local state/seek events can publish immediately instead of sitting
      // idle until the next 750ms tick. The planner still suppresses normal
      // progress, and the original tick remains a heartbeat/drift fallback.
      player.addListener(_onHostPlayerChanged);
      player.positionListenable.addListener(_onHostPlayerChanged);
      _hostObserversAttached = true;
    }
    _tick = Timer.periodic(const Duration(milliseconds: 750), (_) => _schedule());
  }

  void _failure(String message) {
    if (_closing) return;
    _failures.add(message);
    unawaited(close());
  }

  void _schedule({bool queueIfBusy = false}) {
    if (_closing) return;
    if (_busy) {
      if (queueIfBusy) _reconcileAgain = true;
      return;
    }
    final room = _room;
    if (room == null) return;
    if (!transport.connected || !room.isMember(transport.uid, transport.serverNowMs)) {
      _failure('Soulmate session ended');
      return;
    }
    _busy = true;
    _inFlight = (host ? _reconcileHost() : _applyGuest()).catchError((Object _) {
      _failure('Unable to synchronize this session');
    }).whenComplete(() {
      _busy = false;
      if (_reconcileAgain) {
        _reconcileAgain = false;
        // One coalesced wake-up, never overlapping transactions. New remote
        // revisions received during loading need not wait for the next tick.
        scheduleMicrotask(() => _schedule());
      }
    });
  }

  Future<void> _sendGuestCommand(String action, {Song? song, Duration? position}) async {
    if (_closing || host || _room?.sharedControls != true) return;
    if (action == 'track' && !supportedSoulmateSong(song)) return;
    try { await transport.command(token, action, trackId: song?.youtubeVideoId,
      positionMs: position?.inMilliseconds); }
    catch (_) { /* A revoked toggle or concurrent command is not local playback. */ }
  }

  Future<void> _reconcileHost() async {
    final remote = _pendingHostCommand;
    if (remote == null) { await _publishHost(); return; }
    bool current() => !_closing && transport.connected &&
        (_room?.isMember(transport.uid, transport.serverNowMs) ?? false) &&
        _lastPublished?.revision == remote.revision &&
        _pendingHostCommand?.revision == remote.revision;
    if (!current()) return;
    if (remote.isIdle) { _pendingHostCommand = null; return; }
    if (player.currentSong?.youtubeVideoId != remote.trackId) {
      final metadata = await YouTubeApiService().fetchOEmbedMetadata(remote.trackId);
      if (!current()) return;
      if (metadata.videoId != remote.trackId || metadata.channelTitle == 'Official YouTube Player' ||
          metadata.isBlockedByCatalogPolicy || !supportedSoulmateSong(metadata.toSong())) {
        _failure('Selected room recording could not be verified'); return;
      }
      final track = metadata.toSong();
      await player.playSong(track, queue: [track], queueTitle: 'Soulmate');
    }
    if (!current() || player.isLoadingTrack) return;
    final target = remote.positionAt(transport.serverNowMs, durationMs: player.duration.inMilliseconds);
    if ((player.positionListenable.value.inMilliseconds-target).abs() > 100) {
      await player.seek(Duration(milliseconds:target));
    }
    if (!current() || player.isLoadingTrack) return;
    if (!remote.playing) {
      // Clear the deferred play intent too, even if the engine reports
      // paused already (for example during recovery from a buffering load).
      await player.pausePlayback();
    } else if (!player.audioPlayer.playing) {
      // JustAudio.play() completes on pause/end, not at dispatch. Awaiting
      // resumePlayback() here previously held _busy for the entire song,
      // preventing any later guest commands from being reconciled.
      await player.resumeSoulmateHost(stillCurrent: current);
    }
    if (!current()) return;
    _pendingHostCommand = null;
  }

  SoulmatePlayback? _hostSnapshot(SoulmatePlayback old, int now) {
    final song = player.currentSong;
    if (!supportedSoulmateSong(song)) return null;
    return planSoulmateHostSnapshot(old, SoulmateLocalPlayback(
      provider: 'youtubeMusic', trackId: song!.youtubeVideoId,
      positionMs: player.positionListenable.value.inMilliseconds,
      // The engine's playing flag is synchronous with dispatch. The UI
      // notifier can lag by a stream event and otherwise echo a stale pause.
      playing: player.audioPlayer.playing, durationMs: player.duration.inMilliseconds),
      now, lastPublishedAtMs: _lastHostPublish,
      buffering: player.isLoadingTrack || player.isBuffering);
  }

  void _onHostPlayerChanged() {
    if (_closing || !transport.connected) return;
    if (_pendingHostCommand != null) {
      // A command deferred because a source was loading is retried as soon
      // as the player is ready. Existing scheduling coalesces in-flight wakes.
      if (!player.isLoadingTrack) _schedule(queueIfBusy: true);
      return;
    }
    final old = _lastPublished;
    if (old == null || _hostSnapshot(old, transport.serverNowMs) == null) return;
    _schedule(queueIfBusy: true);
  }

  Future<void> _publishHost() async {
    final old = _lastPublished;
    if (old == null) return;
    final now = transport.serverNowMs;
    if (!supportedSoulmateSong(player.currentSong)) {
      if (old.isIdle) return;
      _failure('Current track cannot be shared in Soulmate');
      return;
    }
    final snapshot = _hostSnapshot(old, now);
    if (snapshot == null) return;
    try { await transport.publish(token, snapshot); }
    on SoulmateRevisionChanged { return; }
    if ((_lastPublished?.revision ?? 0) < snapshot.revision) _lastPublished = snapshot;
    _lastHostPublish = now;
  }

  bool _stillCurrent(SoulmatePlayback remote) =>
      !_closing && transport.connected &&
      (_room?.isMember(transport.uid, transport.serverNowMs) ?? false) &&
      _lastAccepted?.revision == remote.revision;

  Future<void> _applyGuest() async {
    final remote = _lastAccepted;
    if (remote == null || !_stillCurrent(remote)) return;
    if (remote.isIdle) return;
    if (remote.provider != 'youtubeMusic' || !_video.hasMatch(remote.trackId)) {
      _failure('Unsupported room track'); return;
    }
    if (player.isLoadingTrack) return;
    final song = player.currentSong;
    final local = SoulmateLocalPlayback(provider:'youtubeMusic',
      trackId:supportedSoulmateSong(song) ? song!.youtubeVideoId : '',
      positionMs:player.positionListenable.value.inMilliseconds,
      playing:player.audioPlayer.playing, durationMs:player.duration.inMilliseconds);
    final plan = planSoulmateCorrection(remote, local, transport.serverNowMs);
    if (plan.loadTrack) {
      // Resolve metadata via existing public metadata API, not supplied URL.
      // Reject fallback metadata, mismatched ID, and catalog policy blocks.
      final metadata = await YouTubeApiService().fetchOEmbedMetadata(remote.trackId);
      if (!_stillCurrent(remote)) return;
      if (metadata.videoId != remote.trackId ||
          metadata.channelTitle == 'Official YouTube Player' ||
          metadata.isBlockedByCatalogPolicy) {
        _failure('This recording could not be verified'); return;
      }
      final track = metadata.toSong();
      if (!supportedSoulmateSong(track)) {
        _failure('Recording unsupported on this device'); return;
      }
      await player.loadSoulmateGuestTrack(track,
        Duration(milliseconds:remote.positionAt(transport.serverNowMs)));
      if (!_stillCurrent(remote)) return;
      if (player.currentSong?.youtubeVideoId != remote.trackId ||
          player.isLoadingTrack || player.isWaitingToRetry) {
        _failure('Recording is not ready on this device'); return;
      }
    }
    if (!_stillCurrent(remote)) return;
    final target = remote.positionAt(transport.serverNowMs,
      durationMs:player.duration.inMilliseconds);
    final drift = (target-player.positionListenable.value.inMilliseconds).abs();
    if (drift > (remote.playing ? 750 : 100)) {
      await player.seekSoulmateGuest(Duration(milliseconds:target));
    }
    if (!_stillCurrent(remote)) return;
    if (remote.playing && !player.audioPlayer.playing) {
      await player.resumeSoulmateGuest();
    } else if (!remote.playing && player.audioPlayer.playing) {
      await player.pausePlayback();
    }
  }

  Future<void> close() => _closeFuture ??= _close();

  Future<void> _close() async {
    _closing = true;
    if (!host) player.soulmateGuestCommand = null;
    // Closing while the guest's prior queue is being captured must wait for
    // that preparation before restoring it. No room listener may attach late.
    try { await _startFuture; } catch (_) {}
    _tick?.cancel();
    if (_hostObserversAttached) {
      player.removeListener(_onHostPlayerChanged);
      player.positionListenable.removeListener(_onHostPlayerChanged);
      _hostObserversAttached = false;
      player.blockSoulmateLossless(this, false);
    }
    await _roomSub?.cancel();
    await _connectSub?.cancel();
    _guest?.clear();
    // _failure can be called from the current in-flight job; it starts close
    // asynchronously, so the job completes before restoration.
    await _inFlight;
    try {
      if (_guestPrepared) await player.leaveSoulmateGuest();
    } finally {
      await transport.close();
      await _failures.close();
    }
  }
}
