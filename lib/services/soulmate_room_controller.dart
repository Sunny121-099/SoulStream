// App-scoped session owner; navigation never implicitly ends an active room.
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'player_manager.dart';
import 'soulmate_firebase_transport.dart';
import 'soulmate_player_bridge.dart';
import 'soulmate_session.dart';

class SoulmateRoomController extends ChangeNotifier {
  SoulmateRoomController(this.config);
  final SoulmateFirebaseConfig config;
  final player = PlayerManager();
  FirebaseSoulmateTransport? transport;
  SoulmatePlayerBridge? bridge;
  StreamSubscription<bool>? approval;
  StreamSubscription<SoulmateRoom?>? roomWatch;
  StreamSubscription<String>? errors;
  StreamSubscription<bool>? connectionWatch;
  Timer? commandExpiry;
  String? commandSignal;
  String? token;
  DateTime? lastJoinAttempt;
  SoulmateRoom? room;
  bool host = false;
  bool busy = false;
  String status = '';
  Timer? waitingExpiry;
  int generation = 0;
  bool disposing = false;
  Future<void>? _leaveFuture;

  void setStatus(String text) {
    if (!disposing) update(() => status = text);
  }

  Future<void> start({required bool hosting, String code = '', String name = '', int capacity = 2, Future<String?> Function()? chooseJoinName}) async {
    if (busy || !soulmateReleaseGate || transport != null) return;
    if (!hosting && !validSoulmateCode(code)) { setStatus('Enter six digits.'); return; }
    if (!hosting && lastJoinAttempt != null) {
      final remaining = soulmateCooldownSeconds(DateTime.now().millisecondsSinceEpoch, lastJoinAttempt!.millisecondsSinceEpoch);
      if (remaining > 0) {
        setStatus('Try again in $remaining ${remaining == 1 ? "second" : "seconds"}.');
        return;
      }
    }
    final value = createSoulmateInvite();
    final request = ++generation;
    if (!hosting) lastJoinAttempt = DateTime.now();
    update(() { busy=true; host=hosting; status=hosting?'Generating code…':'Connecting…'; });
    var phase = 'connect';
    try {
      final created = await FirebaseSoulmateTransport.open(config);
      if (disposing || request != generation) { await created.close(); return; }
      transport = created;
      connectionWatch = created.connectivity.listen((connected) {
        if (!connected && request == generation) unawaited(leave(message:'Disconnected. Rejoin to sync again.'));
      });
      if (hosting) {
        token = value;
        final song = player.currentSong;
        final initial=supportedSoulmateSong(song) && !player.isLoadingTrack
            ? SoulmatePlayback(provider:'youtubeMusic', trackId:song!.youtubeVideoId,
                positionMs:player.positionListenable.value.inMilliseconds
                    .clamp(0,soulmateMaxPositionMs).toInt(),
                playing:player.isPlaying, revision:1, serverAtMs:created.serverNowMs)
            : SoulmatePlayback.idle(serverAtMs:created.serverNowMs);
        phase = 'host-create';
        await created.createNamed(value, initial, displayName:name, capacity:capacity);
        phase = 'room-attach';
        await _attachRoom(created, value, request);
      } else {
        phase = 'join-lookup';
        final resolved = await created.verifyJoinCode(code);
        if (disposing || request != generation) return;
        phase = 'join-name';
        final chosen = await chooseJoinName?.call();
        if (disposing || request != generation) return;
        if (chosen == null) { await leave(message: 'Join cancelled'); return; }
        phase = 'join-admission';
        await created.requestNamedJoin(resolved, chosen);
        if (disposing || request != generation) return;
        token = resolved;
        setStatus('Waiting for host approval…');
        waitingExpiry = Timer(const Duration(minutes: 2), () {
          unawaited(leave(message:'Approval timed out. Ask for a new invitation.'));
        });
        approval = created.approval(resolved).listen((approved) {
          if (!approved || disposing || request != generation || bridge != null) return;
          waitingExpiry?.cancel();
          unawaited(_attachRoom(created,resolved,request).catchError((_) async {
            await leave(message:'Could not join the room.');
          }));
        }, onError:(Object _) {
          unawaited(leave(message:'Invitation declined or expired.'));
        });
      }
    } catch (error) {
      debugPrint('Soulmate ${hosting ? "host" : "join"} failed at $phase (${error is TimeoutException ? "timeout" : error is StateError ? "state" : "request"})');
      if (request == generation) {
        if (error is SoulmateCooldownException) {
          // Use the server-confirmed recent attempt; never bypass the rules.
          if (!hosting) lastJoinAttempt = null;
          await leave(message: 'Try again in ${error.seconds} ${error.seconds == 1 ? "second" : "seconds"}.');
        } else {
          await leave(message: hosting
              ? 'Could not generate a code. Check your connection and retry in 10 seconds.'
              : 'Could not join. Check the code and retry in 10 seconds.');
        }
      }
    } finally {
      if (!disposing && request == generation) update(() => busy=false);
    }
  }

  Future<void> _attachRoom(FirebaseSoulmateTransport active, String key, int request) async {
    if (disposing || request != generation) return;
    final fresh = SoulmatePlayerBridge(player,active,key,host:host);
    bridge = fresh;
    errors = fresh.failures.listen((message) { unawaited(leave(message:message)); });
    await fresh.start();
    if (disposing || request != generation) { await fresh.close(); return; }
    roomWatch = active.watchApprovedRoom(key).listen((state) {
      if (disposing || request != generation) return;
      if (state == null) { unawaited(leave(message:'Room ended')); return; }
      final previous=room;
      update(() { room=state; status=host
          ? (state.participants.length <= 1 ? 'Waiting for friends' : 'Room active')
          : 'Connected to room'; });
      _showCommand(previous,state);
    }, onError:(Object _) { unawaited(leave(message:'Room ended')); });
  }

  Future<void> approve(String pendingUid, bool accept) async {
    if (busy || !host || token == null || !(room?.pendingParticipants.containsKey(pendingUid) ?? false)) return;
    update(() => busy=true);
    try {
      if (accept) {
        await transport!.approveGuest(token!,pendingUid);
      } else {
        await transport!.declineGuest(token!,pendingUid);
      }
    } catch (_) {
      setStatus('Approval no longer valid');
    } finally { if (!disposing) update(() => busy=false); }
  }

  Future<void> leave({String message='Session closed'}) {
    final ongoing = _leaveFuture;
    if (ongoing != null) return ongoing;
    final next = _leaveOnce(message).whenComplete(() => _leaveFuture=null);
    _leaveFuture = next;
    return next;
  }

  Future<void> _leaveOnce(String message) async {
    generation++;
    waitingExpiry?.cancel();
    commandExpiry?.cancel();
    commandSignal=null;
    final oldBridge = bridge;
    final oldTransport = transport;
    bridge = null;
    transport = null;
    token = null;
    room = null;
    if (!disposing) update(() { status=message; busy=true; });
    await approval?.cancel(); approval=null;
    await roomWatch?.cancel(); roomWatch=null;
    await errors?.cancel(); errors=null;
    await connectionWatch?.cancel(); connectionWatch=null;
    try {
      if (oldBridge != null) {
        await oldBridge.close();
      } else {
        await oldTransport?.close();
      }
    } finally { if (!disposing) update(() => busy=false); }
  }

  void _showCommand(SoulmateRoom? previous, SoulmateRoom state) {
    final signal = soulmateActionLabel(previous, state);
    if (signal == null) return;
    commandExpiry?.cancel();
    update(() => commandSignal = signal);
    commandExpiry = Timer(const Duration(seconds:3), () => update(() => commandSignal = null));
  }

  void update(VoidCallback change) {
    if (disposing) return;
    change();
    notifyListeners();
  }

  bool get connected => transport?.connected == true && room != null;

  @override void dispose() {
    disposing = true;
    waitingExpiry?.cancel();
    unawaited(leave());
    super.dispose();
  }

}


String? soulmateActionLabel(SoulmateRoom? previous, SoulmateRoom state) {
  final old = previous?.playback;
  final next = state.playback;
  if (old == null || next.revision <= old.revision || next.isIdle) return null;
  final actorUid = next.actorUid;
  if (actorUid != null) {
    final actor = state.participants[actorUid];
    if (actor == null || actor.trim().isEmpty || actorUid == state.hostUid) return null;
    final same = old.isSameTrack(next);
    final action = switch (next.command) {
      'track' when !same => 'Track changed',
      'seek' when same => 'Seek',
      'play' when same && !old.playing && next.playing => 'Play',
      'pause' when same && old.playing && !next.playing => 'Pause',
      _ => null,
    };
    return action == null ? null : '$actor · $action';
  }
  // The existing database rules allow only the authenticated host to write
  // an unattributed playback snapshot. These are real host state changes,
  // not proof of a human button press: buffering, automatic transitions and
  // correction can also change state. Do not invent a host command/actorUid.
  final host = state.participants[state.hostUid] ?? state.hostDisplayName;
  if (host.trim().isEmpty || next.serverAtMs < old.serverAtMs) return null;
  if (!old.isSameTrack(next)) return '$host · Track changed';

  // A host reconciliation/heartbeat immediately following a verified guest
  // command must not replace the guest's action badge with an inferred one.
  if (old.actorUid != null && next.serverAtMs - old.serverAtMs <= 3000) {
    return null;
  }
  if (old.playing != next.playing) {
    return '$host · ${next.playing ? "Playing" : "Paused"}';
  }
  // Use the server-projected position, not raw progress. While playing,
  // tolerate ordinary timing jitter and network acknowledgement latency.
  // This indicates a real reported position change, not an attributed Seek.
  final drift = (next.positionMs - old.positionAt(next.serverAtMs)).abs();
  if (drift > (next.playing ? 2000 : 100)) return '$host · Position changed';
  return null;
}
