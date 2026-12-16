import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/song.dart';
import 'audio_sources.dart';

typedef UpgradeCommand = Future<Map> Function(String method, Map<String, Object> args);

/// One ticket per loaded media item. The Android renderer owns the sample
/// clock and never asks the transport to play, pause or replace the queue.
class LosslessUpgrade extends ChangeNotifier {
  LosslessUpgrade({UpgradeCommand? send}) : _send = send ?? _android;
  final UpgradeCommand _send;
  static const _channel = MethodChannel('com.soulstream.app/local_audio');
  static Future<Map> _android(String method, Map<String, Object> args) async =>
      await _channel.invokeMapMethod<Object?, Object?>(method, args) ?? const {};

  int _generation = 0;
  Map<String, Object>? _ticket;
  Timer? _timer;
  bool _reading = false;
  String? reason;
  String? codec;
  int? rate;
  bool get active => codec != null;
  bool get preparing => _ticket != null && !active;

  Future<void> start({
    required Song song,
    required int session,
    required Duration duration,
    required bool allowed,
    required Stream<ProviderAudio> Function() candidates,
  }) async {
    if (_ticket != null) return;
    if (!allowed || session <= 0 || duration <= Duration.zero) {
      reason = 'Seamless lossless is unavailable for this stream';
      notifyListeners();
      return;
    }
    final ticket = <String, Object>{
      'token': '${++_generation}:${song.id}',
      'session': session,
    };
    _ticket = ticket;
    reason = null;
    notifyListeners();
    try {
      final matches = await candidates().where((a) =>
          a.uri.scheme == 'https' && a.uri.userInfo.isEmpty &&
          (a.codec == 'FLAC' || a.codec == 'WAV') &&
          (a.bitDepth == null || a.bitDepth == 16))
          .take(1).toList().timeout(const Duration(seconds: 15));
      if (ticket != _ticket) return;
      final match = matches.firstOrNull;
      if (match == null) {
        _fail('No matching lossless recording from your configured sources');
        return;
      }
      final result = await _send('prepareUpgrade', {
        ...ticket, 'url': match.uri.toString(),
      }).timeout(const Duration(seconds: 4));
      if (ticket != _ticket) return;
      if (result['reason'] is String) {
        _fail(result['reason'] as String);
        return;
      }
      _timer = Timer.periodic(const Duration(milliseconds: 240), (_) => _poll(ticket));
      await _poll(ticket);
    } catch (_) {
      if (ticket == _ticket) _fail('Couldn’t prepare lossless. Original stream kept.');
    }
  }

  Future<void> _poll(Map<String, Object> ticket) async {
    if (_reading || ticket != _ticket) return;
    _reading = true;
    try {
      final status = await _send('upgradeStatus', ticket).timeout(const Duration(seconds: 4));
      if (ticket != _ticket) return;
      if (status['reason'] is String) {
        _fail(status['reason'] as String);
        return;
      }
      final verified = status['active'] == true &&
          const {'FLAC', 'WAV'}.contains(status['codec']) && status['rate'] is int;
      if (verified) {
        _timer?.cancel();
        _timer = null;
      }
      if (verified == active) return;
      codec = verified ? status['codec'] as String : null;
      rate = verified ? status['rate'] as int : null;
      notifyListeners();
    } catch (_) {
      if (ticket == _ticket) _fail('Couldn’t verify the output. Original stream kept.');
    } finally {
      if (ticket == _ticket) _reading = false;
    }
  }

  void _fail(String message) {
    cancel();
    reason = message;
    notifyListeners();
  }

  void cancel() {
    final ticket = _ticket;
    _timer?.cancel();
    _timer = null;
    _ticket = null;
    _reading = false;
    codec = null;
    rate = null;
    reason = null;
    if (ticket != null) {
      unawaited(_send('cancelUpgrade', ticket).then<void>((_) {}, onError: (Object _) {}));
    }
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}
