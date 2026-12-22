import 'package:flutter_test/flutter_test.dart';
import '../lib/services/soulmate_session.dart';
import '../lib/services/soulmate_room_controller.dart' show soulmateActionLabel;

SoulmatePlayback playback({String track = 'trackA', bool playing = true,
    int revision = 1, int at = 1000, int position = 3000}) =>
    SoulmatePlayback(provider: 'youtubeMusic', trackId: track,
        positionMs: position, playing: playing, revision: revision, serverAtMs: at);

class FakeRoomBackend {
  SoulmateRoom? room;
}

class FakeRoom implements SoulmateTransport {
  FakeRoom(this.uid, this.backend);
  @override final String uid;
  final FakeRoomBackend backend;
  @override int serverNowMs = 1000;

  SoulmateRoom get _active {
    final state = backend.room;
    if (state == null || state.expiresAtMs <= serverNowMs) {
      throw StateError('Room inactive');
    }
    return state;
  }
  @override Future<void> create(String token, SoulmatePlayback initial) async {
    if (!validSoulmateInvite(token) || backend.room != null) {
      throw StateError('Invalid room');
    }
    backend.room = SoulmateRoom(hostUid: uid,
      expiresAtMs: serverNowMs + soulmateLifetimeMs, playback: initial);
  }
  @override Future<void> requestJoin(String token) async {
    final old = _active;
    if (uid == old.hostUid || old.pendingUid != null || old.guestUid != null) {
      throw StateError('No seat');
    }
    backend.room = SoulmateRoom(hostUid: old.hostUid, pendingUid: uid,
      expiresAtMs: old.expiresAtMs, playback: old.playback);
  }
  @override Future<void> approveGuest(String token, String pendingUid) async {
    final old = _active;
    if (uid != old.hostUid || old.pendingUid != pendingUid || old.guestUid != null) {
      throw StateError('Approval denied');
    }
    backend.room = SoulmateRoom(hostUid: old.hostUid, guestUid: pendingUid,
      expiresAtMs: old.expiresAtMs, playback: old.playback);
  }
  @override Stream<SoulmateRoom?> watchApprovedRoom(String token) async* {
    final state = backend.room;
    if (state == null) { yield null; return; }
    if (!state.isMember(uid, serverNowMs)) throw StateError('Read denied');
    yield state;
  }
  @override Future<void> publish(String token, SoulmatePlayback value) async {
    final old = _active;
    if (uid != old.hostUid || value.revision != old.playback.revision + 1) {
      throw StateError('Invalid revision or role');
    }
    backend.room = SoulmateRoom(hostUid: old.hostUid, expiresAtMs: old.expiresAtMs,
      pendingUid: old.pendingUid, guestUid: old.guestUid, playback: value);
  }
  @override Future<void> leave(String token) async {
    final old = _active;
    if (uid == old.hostUid) { backend.room = null; return; }
    if (uid == old.guestUid || uid == old.pendingUid) {
      backend.room = SoulmateRoom(hostUid: old.hostUid,
        expiresAtMs: old.expiresAtMs, playback: old.playback,
        guestUid: old.guestUid == uid ? null : old.guestUid,
        pendingUid: old.pendingUid == uid ? null : old.pendingUid);
      return;
    }
    throw StateError('Not member');
  }
}

void main() {
  test('Soulmate action labels use approved actor and real track transitions', () {
    SoulmateRoom room(SoulmatePlayback value) => SoulmateRoom(
      hostUid:'host', hostDisplayName:'Sunny', expiresAtMs:999999,
      participants:const {'host':'Sunny','guest':'A32'}, playback:value, sharedControls:true);
    final old=room(playback());
    expect(soulmateActionLabel(null,old),isNull);
    expect(soulmateActionLabel(old,old),isNull);
    expect(soulmateActionLabel(old,room(playback(revision:2))),isNull);
    final paused=room(SoulmatePlayback(provider:'youtubeMusic',trackId:'trackA',
      positionMs:3000,playing:false,revision:2,serverAtMs:1000,actorUid:'guest',command:'pause'));
    expect(soulmateActionLabel(old,paused),'A32 · Pause');
    final guestTrack=room(SoulmatePlayback(provider:'youtubeMusic',trackId:'trackB',
      positionMs:0,playing:true,revision:2,serverAtMs:1000,actorUid:'guest',command:'track'));
    expect(soulmateActionLabel(old,guestTrack),'A32 · Track changed');
    expect(soulmateActionLabel(old,room(playback(track:'trackB',revision:2))),'Sunny · Track changed');
  });

  test('Host-authenticated snapshots show state rather than inventing button presses', () {
    SoulmateRoom room(SoulmatePlayback value) => SoulmateRoom(
      hostUid:'host', hostDisplayName:'SS', expiresAtMs:999999,
      participants:const {'host':'SS','guest':'DD'}, playback:value,
      sharedControls:true);
    final old = room(playback());
    final advancing = room(playback(revision:2, at:1500, position:3500));
    final pause = room(playback(playing:false, revision:2, at:1500, position:3500));
    final play = room(playback(revision:3, at:2000, position:3500));
    final seek = room(playback(revision:3, at:2000, position:18000));
    final pausedSeek = room(playback(playing:false, revision:3, at:2000, position:6000));
    expect(soulmateActionLabel(old, advancing), isNull);
    expect(soulmateActionLabel(old, pause), 'SS · Paused');
    expect(soulmateActionLabel(pause, play), 'SS · Playing');
    expect(soulmateActionLabel(advancing, seek), 'SS · Position changed');
    expect(soulmateActionLabel(pause, pausedSeek), 'SS · Position changed');
    expect(soulmateActionLabel(old, room(playback(revision:2, at:1500,
      position:4300))), isNull); // Small timing correction is not a seek.
    expect(soulmateActionLabel(old, room(playback(revision:2, at:900,
      position:20000))), isNull); // Ignore stale server time.
    final guestPause = room(SoulmatePlayback(provider:'youtubeMusic',
      trackId:'trackA', positionMs:3500, playing:false, revision:2,
      serverAtMs:1500, actorUid:'guest', command:'pause'));
    expect(soulmateActionLabel(old, guestPause), 'DD · Pause');
    expect(soulmateActionLabel(guestPause, play), isNull); // Reconciliation echo.
    final later = room(playback(revision:3, at:5000, position:3500));
    expect(soulmateActionLabel(guestPause, later), 'SS · Playing');
    final forgedHost = room(SoulmatePlayback(provider:'youtubeMusic',
      trackId:'trackA', positionMs:3000, playing:false, revision:2,
      serverAtMs:1500, actorUid:'host', command:'pause'));
    expect(soulmateActionLabel(old, forgedHost), isNull); // Forbidden by existing rules.
    final stranger = room(SoulmatePlayback(provider:'youtubeMusic',
      trackId:'trackA', positionMs:3000, playing:false, revision:2,
      serverAtMs:1500, actorUid:'notMember', command:'pause'));
    expect(soulmateActionLabel(old, stranger), isNull);
  });

  test('Display names match server restrictions and permit regional scripts', () {
    for (final name in ['Sunny Das', 'সানি', 'दीप', 'Élodie']) {
      expect(validSoulmateDisplayName(name), isTrue, reason: name);
    }
    for (final name in ['', ' leading', 'trailing ', '<script>', 'a\nB',
      'a\u202eB', 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx', 'a\u00a0b', '🎵']) {
      expect(validSoulmateDisplayName(name), isFalse, reason: name);
    }
  });

  final token = '0123456789abcdef0123456789abcdef';
  test('random invite is 128-bit format, not a short enumerable code', () {
    final batch = List.generate(100, (_) => createSoulmateInvite());
    expect(batch.every(validSoulmateInvite), true);
    expect(batch.toSet().length, 100);
    expect(validSoulmateInvite('123456'), false);
  });
  test('position uses server time while playing, clamps and never advances pause', () {
    expect(playback().positionAt(1500), 3500);
    expect(playback().positionAt(500), 3000);
    expect(playback().positionAt(9000, durationMs: 4500), 4500);
    expect(playback(playing: false).positionAt(9000), 3000);
  });
  test('drift small is ignored; seeks large or loads different track', () {
    const local = SoulmateLocalPlayback(provider: 'youtubeMusic', trackId: 'trackA',
        positionMs: 3100, playing: true, durationMs: 120000);
    expect(planSoulmateCorrection(playback(), local, 1100).seekToMs, isNull);
    expect(planSoulmateCorrection(playback(), local, 3000).seekToMs, 5000);
    expect(planSoulmateCorrection(playback(track: 'trackB'), local, 1000).loadTrack, true);
    expect(planSoulmateCorrection(playback(playing: false), local, 1000).shouldPlay, false);
  });
  test('guest ignores duplicate/out-of-order and clears after revoked membership', () {
    final guest = SoulmateGuestState('guest')..start(token);
    SoulmateRoom room(int rev, {String? member = 'guest'}) => SoulmateRoom(
      hostUid: 'host', guestUid: member, expiresAtMs: 8000, playback: playback(revision: rev));
    expect(guest.accept(token, room(2), 3000)?.revision, 2);
    expect(guest.accept(token, room(1), 3000), isNull);
    expect(guest.accept(token, room(2), 3000), isNull);
    expect(guest.accept(token, room(3, member: null), 3000), isNull);
    expect(guest.accept(token, room(4), 3000), isNull);
    guest.start(token);
    expect(guest.accept(token, room(1), 9000), isNull);
  });
  test('host coalesces normal progress but immediately publishes control changes', () {
    final initial = playback();
    SoulmateLocalPlayback local(int position, {bool playing=true, String track='trackA'}) =>
        SoulmateLocalPlayback(provider:'youtubeMusic', trackId:track,
          positionMs:position, playing:playing, durationMs:120000);
    final quiet = planSoulmateHostSnapshot(initial, local(3500), 1500,
        lastPublishedAtMs:1000);
    expect(quiet, isNull);
    final paused = planSoulmateHostSnapshot(initial, local(3500, playing:false), 1500,
        lastPublishedAtMs:1000)!;
    expect(paused.playing, false);
    expect(paused.positionAt(5000), 3500);
    expect(paused.revision, 2);
    // Keep the deployed host snapshot wire shape; rules only authorize
    // actorUid/command on the guest-command branch.
    expect(paused.toMap().containsKey('actorUid'), isFalse);
    expect(paused.toMap().containsKey('command'), isFalse);
    final seek = planSoulmateHostSnapshot(paused, local(9000, playing:false), 1600,
        lastPublishedAtMs:1500)!;
    expect(seek.positionMs, 9000);
    final next = planSoulmateHostSnapshot(seek, local(0, track:'trackB'), 1700,
        lastPublishedAtMs:1600)!;
    expect(next.trackId, 'trackB');
    expect(next.playing, true);
    final buffered = planSoulmateHostSnapshot(next, local(0, track:'trackB'), 2000,
        lastPublishedAtMs:1700, buffering:true)!;
    expect(buffered.playing, false);
    expect(buffered.positionMs, 300);
    expect(planSoulmateHostSnapshot(buffered, local(300, playing:false, track:'trackB'),
        2500, lastPublishedAtMs:2000, buffering:true), isNull);
    final heartbeat = planSoulmateHostSnapshot(buffered,
        local(300, playing:false, track:'trackB'), 12000,
        lastPublishedAtMs:2000)!;
    expect(heartbeat.revision, buffered.revision + 1);
  });
  test('guest cannot resume after expiry or clear, even with newer host state', () {
    final state = SoulmateGuestState('guest')..start(token);
    SoulmateRoom room(int revision) => SoulmateRoom(hostUid:'host',
      guestUid:'guest', expiresAtMs:2000, playback:playback(revision:revision));
    expect(state.accept(token, room(1), 1999), isNotNull);
    expect(state.accept(token, room(2), 2000), isNull);
    expect(state.accept(token, room(3), 1000), isNull);
    state.start(token);
    state.clear();
    expect(state.accept(token, room(4), 1000), isNull);
  });
  test('snapshot schema rejects URLs and malformed values', () {
    expect(() => playback(track: 'https://invalid.test/audio'), throwsArgumentError);
    expect(() => SoulmatePlayback.fromMap({...playback().toMap(), 'revision':1.5}), throwsFormatException);
    expect(SoulmatePlayback.fromMap(playback().toMap()).trackId, 'trackA');
  });
  test('fake transport: host approves one guest, sync and closing preserve roles', () async {
    final backend = FakeRoomBackend();
    final host = FakeRoom('host', backend);
    final guest = FakeRoom('guest', backend);
    final stranger = FakeRoom('stranger', backend);
    await host.create(token, playback());
    await guest.requestJoin(token);
    await expectLater(guest.watchApprovedRoom(token).first, throwsStateError);
    await expectLater(guest.approveGuest(token, 'guest'), throwsStateError);
    await expectLater(stranger.requestJoin(token), throwsStateError);
    await host.approveGuest(token, 'guest');
    await host.publish(token, playback(revision: 2));
    expect((await guest.watchApprovedRoom(token).first)?.playback.revision, 2);
    await expectLater(guest.publish(token, playback(revision: 3)), throwsStateError);
    await expectLater(host.publish(token, playback()), throwsStateError);
    await expectLater(stranger.watchApprovedRoom(token).first, throwsStateError);
    await guest.leave(token);
    await expectLater(guest.watchApprovedRoom(token).first, throwsStateError);
    await host.leave(token);
    expect(await host.watchApprovedRoom(token).first, isNull);
  });
}
