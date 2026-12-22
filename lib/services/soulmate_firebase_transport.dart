// PRIVATE REVIEW DRAFT. Never initialize from app startup or analytics.
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';

import 'soulmate_session.dart';
import 'soulmate_test_config.dart';

/// Production/default build stays false. Dedicated test additionally checks
/// exact native package and injected Android registration before any Firebase call.
const soulmateReleaseGate = SoulmateTestConfig.requested;

class SoulmateRevisionChanged implements Exception { const SoulmateRevisionChanged(); }

/// Mirrors the server's ten-second per-identity throttle.
int soulmateCooldownSeconds(int serverNowMs, Object? lastAt) {
  if (lastAt is! num || !lastAt.isFinite) return 0;
  final remaining = 10000 - (serverNowMs - lastAt.round());
  return remaining <= 0 ? 0 : (remaining + 999) ~/ 1000;
}
class SoulmateCooldownException implements Exception {
  const SoulmateCooldownException(this.seconds);
  final int seconds;
}

class SoulmateFirebaseConfig {
  const SoulmateFirebaseConfig({required this.options, required this.databaseUrl});
  final FirebaseOptions options;
  final String databaseUrl;
}

/// Named, separately owned Firebase instance; never use FirebaseAnalytics in
/// this adapter. Do not initialize until the user explicitly chooses Host/Join.
class FirebaseSoulmateTransport implements SoulmateTransport {
  FirebaseSoulmateTransport._(this._database, this.uid);
  final FirebaseDatabase _database;
  @override final String uid;
  int _offsetMs = 0;
  bool _connected = false;
  bool _closed = false;
  bool _closing = false;
  Future<void>? _membershipWrite;
  Future<void>? _closeFuture;
  String? _token;
  String? _roomCode;
  String? _verifiedToken;
  int? _approvedSlot;
  String? get roomCode => _roomCode;
  bool _hosting = false;
  bool _guestApproved = false;
  StreamSubscription<DatabaseEvent>? _connectSub;
  StreamSubscription<DatabaseEvent>? _offsetSub;
  final _connectivity = StreamController<bool>.broadcast();
  Stream<bool> get connectivity => _connectivity.stream;
  bool get connected => !_closed && _connected;
  @override int get serverNowMs => DateTime.now().millisecondsSinceEpoch + _offsetMs;

  static Future<FirebaseSoulmateTransport> open(SoulmateFirebaseConfig config) async {
    if (!soulmateReleaseGate || !await SoulmateTestConfig.exactPackage()) {
      throw StateError('Soulmate is not enabled in this build');
    }
    if (!SoulmateTestConfig.validDatabaseUrl(config.databaseUrl)) {
      throw ArgumentError('Invalid configured database endpoint');
    }
    const name = 'soulmate-room';
    final found = Firebase.apps.where((app) => app.name == name);
    final app = found.isEmpty
        ? await Firebase.initializeApp(name: name, options: config.options)
        : found.single;
    if (app.options.projectId != config.options.projectId ||
        app.options.appId != config.options.appId) {
      throw StateError('Soulmate configuration changed');
    }
    final auth = FirebaseAuth.instanceFor(app: app);
    final user = auth.currentUser ?? (await auth.signInAnonymously()).user;
    if (user == null || !user.isAnonymous) {
      throw StateError('Soulmate requires anonymous authentication');
    }
    final db = FirebaseDatabase.instanceFor(app: app, databaseURL: config.databaseUrl);
    // Do not turn on disk persistence, keepSynced or unrelated listeners.
    final adapter = FirebaseSoulmateTransport._(db, user.uid);
    try {
      await adapter._attach();
      return adapter;
    } catch (_) {
      await adapter.close();
      rethrow;
    }
  }

  Future<void> _attach() async {
    final firstConnect = Completer<void>();
    final firstOffset = Completer<void>();
    _offsetSub = _database.ref('.info/serverTimeOffset').onValue.listen((e) {
      final value = e.snapshot.value;
      if (value is num && value.isFinite) {
        _offsetMs = value.round();
        if (!firstOffset.isCompleted) firstOffset.complete();
      }
    }, onError: (Object error) {
      if (!firstOffset.isCompleted) firstOffset.completeError(error);
    });
    _connectSub = _database.ref('.info/connected').onValue.listen((event) {
      _connected = event.snapshot.value == true;
      if (_connected && !firstConnect.isCompleted) firstConnect.complete();
      if (!_connected) unawaited(_database.purgeOutstandingWrites().catchError((_) {}));
      if (!_closed) _connectivity.add(_connected);
    }, onError: (Object error) {
      _connected = false;
      if (!firstConnect.isCompleted) firstConnect.completeError(error);
      if (!_closed) _connectivity.add(false);
    });
    await _database.goOnline();
    await Future.wait([firstConnect.future, firstOffset.future])
        .timeout(const Duration(seconds: 12));
  }

  DatabaseReference _room(String token) {
    if (!validSoulmateInvite(token)) throw ArgumentError('Invalid invite');
    return _database.ref('soulmateV2/rooms').child(token);
  }
  DatabaseReference _active(String token) {
    if (_token != token || !connected) throw StateError('Session unavailable');
    return _room(token);
  }
  Map<String, Object> _wire(SoulmatePlayback value) =>
      {...value.toMap(), 'serverAtMs': ServerValue.timestamp};

  Future<void> _write(Future<void> Function() action) async {
    if (!connected) throw StateError('Disconnected');
    try {
      await action().timeout(const Duration(seconds: 8));
    } catch (_) {
      await _database.purgeOutstandingWrites();
      rethrow;
    }
  }

  DatabaseReference _admissions(String token) =>
      _database.ref('soulmateV2/admissions').child(token);

  DatabaseReference get _lease => _database.ref('soulmateV2/leases').child(uid);
  DatabaseReference get _joinAttempt =>
      _database.ref('soulmateV2/joinAttempts').child(uid);

  // The old session is this identity's own, not a room found by searching.
  // Only server-authorized cleanup can remove an abandoned host or guest.
  Future<void> _cleanupOwnLease() async {
    final snapshot = await _lease.get().timeout(const Duration(seconds: 6));
    final value = snapshot.value;
    if (value is Map) {
      final wait = soulmateCooldownSeconds(serverNowMs, value['at']);
      if (wait > 0) throw SoulmateCooldownException(wait);
    }
    if (value is! Map || value['token'] is! String ||
        !validSoulmateInvite(value['token'] as String)) return;
    final room = _room(value['token'] as String);
    if (value['role'] == 'host') {
      final code = value['code'];
      if (code is String && validSoulmateCode(code)) {
        try {
          await _write(() => _database.ref('soulmateV2/codes').child(code).remove());
        } catch (_) {}
      }
      try { await _write(() => _admissions(value['token'] as String).remove()); } catch (_) {}
      try { await _write(() => room.remove()); } catch (_) {}
    } else if (value['role'] == 'guest') {
      final admission = _admissions(value['token'] as String).child(uid);
      try {
        final own = (await admission.get().timeout(const Duration(seconds: 6))).value;
        final slot = own is Map ? own['slot'] : null;
        if (slot is num && slot >= 1 && slot <= 4) {
          await _write(() => room.child('slots').child('${slot.toInt()}').remove());
        }
        await _write(() => admission.remove());
      } catch (_) {}
    }
  }

  Future<void> _claim(String role, String token, String code, int expires) async {
    await _write(() => _lease.set({
      'role':role,'token':token,'code':code,'expiresAtMs':expires,
      'at':ServerValue.timestamp,
    }));
  }

  @override Future<void> create(String token, SoulmatePlayback initial) =>
      createNamed(token, initial, displayName: 'Host', capacity: 2);

  Future<void> createNamed(String token, SoulmatePlayback initial,
      {required String displayName, required int capacity}) {
    if (!validSoulmateDisplayName(displayName) || capacity < 2 || capacity > 5) {
      throw ArgumentError('Enter a participant name and capacity 2–5');
    }
    if (_closing || _token != null || initial.revision != 1) {
      throw StateError('Invalid session');
    }
    _token = token;
    _hosting = true;
    return _membershipWrite = _createWithCode(token, initial, displayName, capacity);
  }

  Future<void> _createWithCode(String token, SoulmatePlayback initial, String displayName, int capacity) async {
    try {
      await _cleanupOwnLease();
    } on SoulmateCooldownException {
      _token = null;
      _hosting = false;
      rethrow;
    }
    if (_closing) throw StateError('Session closed');
    final room = _room(token);
    final code = createSoulmateCode();
    final expires = serverNowMs + soulmateLifetimeMs - 10000;
    await _claim('host', token, code, expires);
    await _write(() => room.set({
      'hostUid':uid,'hostDisplayName':displayName,'capacity':capacity,'sharedControls':false,
      'code':code,'expiresAtMs':expires,'playback':_wire(initial),
    }));
    try {
      // Existing security rules require false on initial room creation. Set
      // shared controls through an authorized host write before publishing
      // the code, so every approved participant can control playback by default.
      await _write(() => room.child('sharedControls').set(true));
      await _write(() => _database.ref('soulmateV2/codes').child(code).set({
        'token':token,'hostUid':uid,'expiresAtMs':expires,
      }));
      _roomCode = code;
    } on FirebaseException {
      // Never clear a colliding mapping owned by another room. Rate-limited
      // identity cannot spin a collision loop; user retries after cooldown.
      await _write(() => room.remove());
      throw StateError('Could not allocate a room code. Try again in ten seconds.');
    }
  }

  /// A server-time attempt claim permits one exact six-digit code lookup.
  /// Rules deny public listing, repeated attempts, and any direct token join.
  Future<String> requestJoinByCode(String code) async {
    final token = await verifyJoinCode(code);
    await requestNamedJoin(token, 'Guest');
    return token;
  }

  Future<String> verifyJoinCode(String code) async {
    if (_closing || _token != null || !validSoulmateCode(code)) {
      throw StateError('Invitation unavailable');
    }
    final previousAttempt = (await _joinAttempt.get().timeout(const Duration(seconds: 6))).value;
    if (previousAttempt is Map) {
      final wait = soulmateCooldownSeconds(serverNowMs, previousAttempt['at']);
      if (wait > 0) throw SoulmateCooldownException(wait);
    }
    await _cleanupOwnLease();
    if (_closing) throw StateError('Session closed');
    await _write(() => _joinAttempt.set({'code':code,'at':ServerValue.timestamp}));
    final snapshot = await _database.ref('soulmateV2/codes').child(code).get()
        .timeout(const Duration(seconds: 6));
    final value = snapshot.value;
    if (value is! Map || value['token'] is! String ||
        !validSoulmateInvite(value['token'] as String) ||
        value['expiresAtMs'] is! num ||
        (value['expiresAtMs'] as num).toInt() <= serverNowMs) {
      throw StateError('Invitation unavailable');
    }
    final token = value['token'] as String;
    if (value['hostUid'] == uid) throw StateError('Cannot join own room');
    await _claim('guest', token, code, (value['expiresAtMs'] as num).toInt());
    if (_closing) throw StateError('Session closed');
    _verifiedToken = token;
    _roomCode = code;
    return token;
  }

  @override Future<void> requestJoin(String token) => requestNamedJoin(token, 'Guest');

  Future<void> requestNamedJoin(String token, String displayName) {
    if (_closing || _token != null || token != _verifiedToken ||
        !validSoulmateDisplayName(displayName)) {
      throw StateError('A verified code and valid name are required');
    }
    _token = token;
    return _membershipWrite = _write(() => _admissions(token).child(uid).set({
      'name': displayName, 'status': 'pending',
    }));
  }

  Stream<bool> approval(String token) {
    _active(token);
    return _admissions(token).child(uid).onValue.map((event) {
      final value = event.snapshot.value;
      if (value is! Map || value['status'] == 'declined') {
        throw StateError('Invitation declined or expired');
      }
      final slot = value['slot'];
      _guestApproved = value['status'] == 'approved' && slot is num && slot >= 1 && slot <= 4;
      _approvedSlot = _guestApproved ? (slot as num).toInt() : null;
      return _guestApproved;
    });
  }

  @override Future<void> approveGuest(String token, String pendingUid) async {
    if (!_hosting || pendingUid == uid || pendingUid.isEmpty) throw StateError('Approval denied');
    final room = _active(token);
    final raw = (await room.get().timeout(const Duration(seconds: 6))).value;
    final pending = (await _admissions(token).child(pendingUid).get()
        .timeout(const Duration(seconds: 6))).value;
    if (raw is! Map || pending is! Map || pending['status'] != 'pending' ||
        pending['name'] is! String || raw['capacity'] is! num) {
      throw StateError('Approval unavailable');
    }
    final capacity = (raw['capacity'] as num).toInt();
    final slots = raw['slots'];
    // Fixed server-validated slots; concurrent host approvals for the same
    // slot cannot overwrite it. Retry is deliberate, never over-admit.
    int? free;
    for (var i = 1; i < capacity; i++) {
      final occupied = slots is Map ? slots.containsKey('$i') || slots.containsKey(i) :
          slots is List && i < slots.length && slots[i] != null;
      if (!occupied) { free = i; break; }
    }
    if (free == null) throw StateError('Room is full');
    await _write(() => _database.ref('soulmateV2').update({
      'rooms/$token/slots/$free': {'uid':pendingUid,'name':pending['name']},
      'admissions/$token/$pendingUid/status': 'approved',
      'admissions/$token/$pendingUid/slot': free,
    }));
  }

  Future<void> declineGuest(String token, String pendingUid) async {
    if (!_hosting) throw StateError('Host only');
    _active(token);
    await _write(() => _admissions(token).child(pendingUid).child('status').set('declined'));
  }

  Future<void> decline(String token) async {
    final pending = (await _admissions(token).get()).value;
    if (pending is Map) {
      for (final e in pending.entries) {
        if (e.value is Map && e.value['status'] == 'pending') {
          await declineGuest(token, e.key as String); return;
        }
      }
    }
  }

  @override Stream<SoulmateRoom?> watchApprovedRoom(String token) {
    final roomRef = _active(token);
    late StreamController<SoulmateRoom?> controller;
    StreamSubscription<DatabaseEvent>? rooms, requests;
    Object? latestRoom;
    final pending = <String,String>{};
    void emit() {
      final value = latestRoom;
      if (value == null) { controller.add(null); return; }
      try {
        if (value is! Map || value['playback'] is! Map || value['capacity'] is! num ||
            value['hostDisplayName'] is! String) throw const FormatException('Malformed room');
        final members = <String,String>{value['hostUid'] as String: value['hostDisplayName'] as String};
        final slots = value['slots'];
        final records = slots is Map ? slots.values : slots is List ? slots : const [];
        for (final slot in records) {
          if (slot is Map && slot['uid'] is String && slot['name'] is String) {
            members[slot['uid'] as String] = slot['name'] as String;
          }
        }
        final guests = members.keys.where((key) => key != value['hostUid']);
        final room = SoulmateRoom(hostUid: value['hostUid'] as String,
          hostDisplayName: value['hostDisplayName'] as String,
          capacity: (value['capacity'] as num).toInt(), sharedControls: value['sharedControls'] == true, participants: Map.unmodifiable(members),
          pendingParticipants: Map.unmodifiable(pending), pendingUid: pending.keys.firstOrNull,
          guestUid: guests.firstOrNull, expiresAtMs: (value['expiresAtMs'] as num).toInt(),
          playback: SoulmatePlayback.fromMap(Map<Object?, Object?>.from(value['playback'] as Map)));
        controller.add(room.isMember(uid, serverNowMs) ? room : null);
      } catch (e, st) { controller.addError(e, st); }
    }
    controller = StreamController<SoulmateRoom?>(onListen: () {
      rooms = roomRef.onValue.listen((event) { latestRoom = event.snapshot.value; emit(); },
        onError: controller.addError);
      if (_hosting) {
        requests = _admissions(token).onValue.listen((event) {
          pending.clear();
          final value = event.snapshot.value;
          if (value is Map) {
            for (final e in value.entries) {
              if (e.key is String && e.value is Map && e.value['status'] == 'pending' && e.value['name'] is String) {
                pending[e.key as String] = e.value['name'] as String;
              }
            }
          }
          if (latestRoom != null) emit();
        }, onError: controller.addError);
      }
    }, onCancel: () async { await rooms?.cancel(); await requests?.cancel(); });
    return controller.stream;
  }

  Future<void> setSharedControls(String token, bool enabled) async {
    if (!_hosting) throw StateError('Host only');
    await _write(() => _active(token).child('sharedControls').set(enabled));
  }

  Future<void> command(String token, String action, {String? trackId, int? positionMs}) async {
    if (_hosting || !_guestApproved) throw StateError('Shared control unavailable');
    final ref = _active(token).child('playback');
    await _write(() async {
      final result = await ref.runTransaction((value) {
        if (value is! Map) return Transaction.abort();
        final old = SoulmatePlayback.fromMap(Map<Object?,Object?>.from(value));
        final now = serverNowMs;
        var track = old.trackId;
        var playing = old.playing;
        var position = old.positionAt(now);
        switch(action) {
          case 'track':
            if (trackId == null || trackId == track || !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(trackId)) return Transaction.abort();
            track = trackId; playing = true; position = 0;
          case 'seek':
            if (old.isIdle || positionMs == null) return Transaction.abort();
            position = positionMs.clamp(0, soulmateMaxPositionMs).toInt();
          case 'play':
            if (old.isIdle || playing) return Transaction.abort(); playing = true;
          case 'pause':
            if (old.isIdle || !playing) return Transaction.abort(); playing = false;
          default: return Transaction.abort();
        }
        return Transaction.success(_wire(SoulmatePlayback(provider:'youtubeMusic',
          trackId:track, playing:playing, positionMs:position, revision:old.revision+1,
          serverAtMs:now, actorUid:uid, command:action)));
      }, applyLocally: false);
      if (!result.committed) throw StateError('Command unavailable');
    });
  }

  @override Future<void> publish(String token, SoulmatePlayback playback) async {
    if (!_hosting) throw StateError('Host only');
    final ref = _active(token).child('playback');
    await _write(() async {
      final result = await ref.runTransaction((value) {
        if (value is! Map || value['revision'] is! num ||
            (value['revision'] as num).toInt() + 1 != playback.revision) {
          return Transaction.abort();
        }
        return Transaction.success(_wire(playback));
      }, applyLocally: false);
      if (!result.committed) throw const SoulmateRevisionChanged();
    });
  }

  @override Future<void> leave(String token) async {
    if (_token != token) return;
    try {
      final room = _active(token);
      if (_hosting) {
        final code = _roomCode;
        if (code != null) {
          // Server rules check the mapping owner; collision attempts never
          // assign _roomCode. Even failed cleanup cannot extend its expiry.
          try { await _write(() => _database.ref('soulmateV2/codes').child(code).remove()); }
          catch (_) {}
        }
        try { await _write(() => _admissions(token).remove()); } catch (_) {}
        await _write(() => room.remove());
      } else {
        var slot = _approvedSlot;
        if (slot == null) {
          final own = (await _admissions(token).child(uid).get().timeout(const Duration(seconds: 6))).value;
          if (own is Map && own['slot'] is num) slot = (own['slot'] as num).toInt();
        }
        if (slot != null && slot >= 1 && slot <= 4) await _write(() => room.child('slots').child('$slot').remove());
        await _write(() => _admissions(token).child(uid).remove());
      }
    } finally {
      _token = null;
      _verifiedToken = null;
      _approvedSlot = null;
      _roomCode = null;
      _hosting = false;
      _guestApproved = false;
    }
  }

  Future<void> close() => _closeFuture ??= _close();

  Future<void> _close() async {
    if (_closed) return;
    _closing = true;
    // Wait for create/join acknowledgement before attempting removal.
    try { await _membershipWrite; } catch (_) {}
    // Never queue a new leave while disconnected. Server-side expiry and an
    // eventual trusted cleanup must handle abandoned rooms.
    final token = _token;
    if (token != null && connected) {
      try { await leave(token); } catch (_) {}
    }
    _closed = true;
    await _connectSub?.cancel();
    await _offsetSub?.cancel();
    await _database.purgeOutstandingWrites();
    await _database.goOffline();
    await _connectivity.close();
  }
}
