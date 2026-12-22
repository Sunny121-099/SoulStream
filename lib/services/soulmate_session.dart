// Transport-agnostic Soulmate prototype. No Firebase SDK or network access.
import 'dart:math';

const soulmateLifetimeMs = 2 * 60 * 60 * 1000;
const soulmateMaxPositionMs = 24 * 60 * 60 * 1000;
final _tokenPattern = RegExp(r'^[0-9a-f]{32}$');
final _trackPattern = RegExp(r'^[A-Za-z0-9_.:-]{1,128}$');

String createSoulmateInvite() {
  final random = Random.secure();
  return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

bool validSoulmateInvite(String token) => token.length == 32 && _tokenPattern.hasMatch(token);

/// Numeric code is a human-friendly locator, not an authentication secret.
bool validSoulmateCode(String code) =>
    code.length == 6 && RegExp(r'^[0-9]{6}$').hasMatch(code);
String createSoulmateCode() =>
    Random.secure().nextInt(1000000).toString().padLeft(6, '0');

class SoulmatePlayback {
  final String provider;
  final String trackId;
  final int positionMs;
  final bool playing;
  final int revision;
  final int serverAtMs;
  final String? actorUid;
  final String? command;

  SoulmatePlayback({
    required this.provider,
    required this.trackId,
    required this.positionMs,
    required this.playing,
    required this.revision,
    required this.serverAtMs,
    this.actorUid, this.command,
  }) {
    if (!(provider == 'idle' ? trackId.isEmpty && positionMs == 0 && !playing :
        {'youtubeMusic', 'catalog'}.contains(provider) && _trackPattern.hasMatch(trackId)) ||
        (actorUid == null) != (command == null) ||
        (command != null && !{'track','seek','play','pause'}.contains(command)) ||
        positionMs < 0 || positionMs > soulmateMaxPositionMs ||
        revision < 1 || revision > 1000000 || serverAtMs < 0) {
      throw ArgumentError('Invalid Soulmate playback');
    }
  }

  factory SoulmatePlayback.idle({required int serverAtMs, int revision = 1}) =>
      SoulmatePlayback(provider: 'idle', trackId: '', positionMs: 0,
          playing: false, revision: revision, serverAtMs: serverAtMs);
  bool get isIdle => provider == 'idle';

  bool isSameTrack(SoulmatePlayback other) =>
      provider == other.provider && trackId == other.trackId;

  int positionAt(int serverNowMs, {int? durationMs}) {
    final elapsed = playing ? max(0, serverNowMs - serverAtMs) : 0;
    final cap = durationMs == null || durationMs <= 0
        ? soulmateMaxPositionMs : min(durationMs, soulmateMaxPositionMs);
    return min(cap, positionMs + elapsed);
  }

  Map<String, Object> toMap() => {
    'provider': provider, 'trackId': trackId, 'positionMs': positionMs,
    'playing': playing, 'revision': revision, 'serverAtMs': serverAtMs,
    if (actorUid != null) 'actorUid': actorUid!,
    if (command != null) 'command': command!,
  };

  factory SoulmatePlayback.fromMap(Map<Object?, Object?> map) {
    int readInt(String key) {
      final v = map[key];
      if (v is! num || !v.isFinite || v % 1 != 0) {
        throw FormatException('Invalid numeric field: $key');
      }
      return v.toInt();
    }
    return SoulmatePlayback(provider: map['provider'] as String,
        trackId: map['trackId'] as String, positionMs: readInt('positionMs'),
        playing: map['playing'] as bool, revision: readInt('revision'),
        serverAtMs: readInt('serverAtMs'), actorUid: map['actorUid'] as String?,
        command: map['command'] as String?);
  }
}

/// A chosen display label, never an account ID. Trim only; reject control,
/// bidi override, markup and empty/overlong input rather than silently replacing it.
bool validSoulmateDisplayName(String value) {
  if (value.isEmpty || value.length > 40 || value != value.trim()) return false;
  // Match the server's printable character ranges exactly (including scripts
  // such as Bengali and Devanagari). Reject control/markup and bidi overrides.
  return value.codeUnits.every((c) => c == 0x20 ||
      (c >= 0x21 && c <= 0x25) ||
      (c >= 0x27 && c <= 0x3b) || c == 0x3d ||
      (c >= 0x3f && c <= 0x7e) ||
      (c >= 0xa1 && c <= 0x167f) ||
      (c >= 0x1681 && c <= 0x1fff) ||
      (c >= 0x200b && c <= 0x2027) ||
      (c >= 0x2030 && c <= 0x205e) ||
      (c >= 0x2060 && c <= 0x2065) ||
      (c >= 0x206a && c <= 0xd7ff) ||
      (c >= 0xe000 && c <= 0xfffd));
}

class SoulmateRoom {
  final String hostUid;
  final String? pendingUid;
  final String? guestUid;
  final int capacity;
  final bool sharedControls;
  final String hostDisplayName;
  final Map<String, String> participants;
  final Map<String, String> pendingParticipants;
  final int expiresAtMs;
  final SoulmatePlayback playback;
  const SoulmateRoom({required this.hostUid, this.pendingUid, this.guestUid,
      required this.expiresAtMs, required this.playback,
      this.capacity = 2, this.sharedControls = false, this.hostDisplayName = 'Host',
      this.participants = const {}, this.pendingParticipants = const {}});

  bool isMember(String uid, int nowMs) =>
      nowMs < expiresAtMs && (uid == hostUid || uid == guestUid || participants.containsKey(uid));
}

/// Backend adapter must authenticate, use authoritative server timestamps,
/// validate membership and enforce sequential revisions in a transaction.
/// It must never expose a room list, pending information to other callers,
/// audio bytes, provider URLs, cookies, or device identifiers.
abstract interface class SoulmateTransport {
  String get uid;
  int get serverNowMs;
  Future<void> create(String token, SoulmatePlayback initial);
  Future<void> requestJoin(String token);
  Future<void> approveGuest(String token, String pendingUid);
  Stream<SoulmateRoom?> watchApprovedRoom(String token);
  Future<void> publish(String token, SoulmatePlayback playback);
  Future<void> leave(String token);
}

class SoulmateLocalPlayback {
  final String provider;
  final String trackId;
  final int positionMs;
  final bool playing;
  final int durationMs;
  const SoulmateLocalPlayback({required this.provider, required this.trackId,
    required this.positionMs, required this.playing, required this.durationMs});
}

/// Plan only meaningful host updates plus a bounded heartbeat. A buffering
/// host freezes the last projected position instead of sending advancing time.
SoulmatePlayback? planSoulmateHostSnapshot(
    SoulmatePlayback previous, SoulmateLocalPlayback local, int serverNowMs,
    {required int lastPublishedAtMs, bool buffering = false}) {
  if (buffering) {
    if (!previous.playing) return null;
    return SoulmatePlayback(provider: previous.provider,
        trackId: previous.trackId, positionMs: previous.positionAt(serverNowMs),
        playing: false, revision: previous.revision + 1,
        serverAtMs: serverNowMs);
  }
  final position = local.positionMs.clamp(0, soulmateMaxPositionMs).toInt();
  final changed = previous.provider != local.provider ||
      previous.trackId != local.trackId || previous.playing != local.playing ||
      (previous.positionAt(serverNowMs) - position).abs() > 700;
  if (!changed && serverNowMs - lastPublishedAtMs < 10000) return null;
  return SoulmatePlayback(provider: local.provider, trackId: local.trackId,
      positionMs: position, playing: local.playing,
      revision: previous.revision + 1, serverAtMs: serverNowMs);
}

class SoulmateCorrection {
  final bool loadTrack;
  final int? seekToMs;
  final bool shouldPlay;
  const SoulmateCorrection({required this.loadTrack, required this.seekToMs,
    required this.shouldPlay});
}

/// Guest-side correction is deliberately infrequent. Reconciliation does not
/// alter playback speed, manual queue, or media output outside a joined room.
SoulmateCorrection planSoulmateCorrection(SoulmatePlayback remote,
    SoulmateLocalPlayback local, int serverNowMs, {int driftToleranceMs = 750}) {
  final different = local.provider != remote.provider || local.trackId != remote.trackId;
  final target = remote.positionAt(serverNowMs,
      durationMs: different ? null : local.durationMs);
  final drift = (target - local.positionMs).abs();
  final threshold = remote.playing ? driftToleranceMs : 100;
  return SoulmateCorrection(loadTrack: different,
    seekToMs: different || drift > threshold ? target : null,
    shouldPlay: remote.playing);
}

/// Accept only new server-approved guest room revisions. Clear state when
/// access is revoked, room expires, or connection is intentionally closed.
class SoulmateGuestState {
  SoulmateGuestState(this.uid);
  final String uid;
  int _revision = 0;
  String? _roomToken;

  void start(String token) {
    if (!validSoulmateInvite(token)) throw ArgumentError('Invalid invite');
    _roomToken = token;
    _revision = 0;
  }
  void clear() {
    _roomToken = null;
    _revision = 0;
  }
  SoulmatePlayback? accept(String token, SoulmateRoom? room, int nowMs) {
    if (token != _roomToken) return null;
    if (room == null || room.hostUid == uid || !room.isMember(uid, nowMs)) {
      clear();
      return null;
    }
    if (room.playback.revision <= _revision) return null;
    _revision = room.playback.revision;
    return room.playback;
  }
}
