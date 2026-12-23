import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'youtube_public_client.dart';

typedef HigherLossyCommand = Future<Map> Function(String method, Map<String, Object> args);

/// Separate from Lossless. A reachable candidate is not displayed as active;
/// only the native sink can confirm the actual substituted codec and bitrate.
class HigherLossyUpgrade extends ChangeNotifier {
  HigherLossyUpgrade({HigherLossyCommand? send,
      Future<ResolvedAudio> Function(String)? resolve})
      : _send = send ?? _android,
        _resolve = resolve ?? ((id) => resolveYouTubeFormat(id));
  final HigherLossyCommand _send;
  final Future<ResolvedAudio> Function(String) _resolve;
  static const _channel = MethodChannel('com.soulstream.app/local_audio');
  static Future<Map> _android(String method, Map<String, Object> args) async =>
      await _channel.invokeMapMethod<Object?, Object?>(method, args) ?? {};

  Map<String, Object>? _ticket;
  Timer? _timer;
  bool _reading = false;
  int _generation = 0;
  String? codec;
  int? bitrate;
  bool get busy => _ticket != null;
  bool get preparing => busy && codec == null;
  int? get session => _ticket?['session'] as int?;

  Future<void> start({required String videoId, required int session,
      required int originalBitrate, required bool Function() eligible,
      Future<ResolvedAudio> Function(String)? resolve,
      Duration resolveBudget = const Duration(seconds: 3)}) async {
    if (busy || !eligible() || session <= 0 || originalBitrate <= 0 ||
        !RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(videoId)) return;
    final ticket = <String,Object>{'token': 'higher:${++_generation}:$videoId',
      'session': session};
    _ticket = ticket;
    notifyListeners();
    final watch = Stopwatch()..start();
    bool current() => identical(_ticket, ticket) && eligible();
    try {
      final cap = await _send('higherLossyCapability', ticket)
          .timeout(const Duration(seconds: 2));
      if (!current() || cap['eligible'] != true) return;
      final candidate = await (resolve ?? _resolve)(videoId).timeout(resolveBudget);
      if (!current()) return;
      final rawCodec = candidate.codec?.toLowerCase() ?? '';
      final format = rawCodec == 'opus' ? 'Opus'
          : rawCodec.startsWith('mp4a') || rawCodec == 'aac' ? 'AAC' : null;
      if (format == null || (candidate.bitrate ?? 0) <= originalBitrate * 1.05 ||
          candidate.uri.scheme != 'https' || !candidate.uri.host.endsWith('.googlevideo.com') ||
          candidate.uri.userInfo.isNotEmpty || candidate.uri.hasFragment) return;
      final accepted = await _send('prepareHigherLossy', {...ticket,
        'url': candidate.uri.toString(), 'codec': format,
        'originalBitrate': originalBitrate}).timeout(const Duration(seconds: 3));
      if (!current() || accepted['reason'] != null) return;
      _timer = Timer.periodic(const Duration(milliseconds: 400), (_) async {
        if (!current() || (codec == null && watch.elapsed > const Duration(seconds: 38))) {
          if (identical(_ticket,ticket)) cancel();
          return;
        }
        if (_reading) return;
        _reading = true;
        try {
          final result = await _send('higherLossyStatus', ticket)
              .timeout(const Duration(seconds: 2));
          if (!current()) {
            if (identical(_ticket,ticket)) cancel();
            return;
          }
          if (result['reason'] != null) {
            cancel();
            return;
          }
          if (result['active'] == true) {
            final actual = result['codec'];
            final bytes = result['bitrate'];
            if (actual != format || bytes is! int || bytes <= originalBitrate * 1.05) {
              cancel();
              return;
            }
            if (codec != actual || bitrate != bytes) {
              codec = actual as String;
              bitrate = bytes;
              notifyListeners();
            }
          } else if (codec != null) {
            cancel();
          }
        } catch (_) {
          if (identical(_ticket,ticket)) cancel();
        } finally {
          if (identical(_ticket,ticket)) _reading = false;
        }
      });
    } catch (_) {
      // Optional work must never affect the primary player.
    } finally {
      if (identical(_ticket, ticket) && _timer == null) cancel();
    }
  }

  void cancel() {
    final ticket = _ticket;
    _ticket = null;
    _reading = false;
    _timer?.cancel();
    _timer = null;
    final displayed = codec != null;
    codec = null;
    bitrate = null;
    if (ticket != null) {
      unawaited(_send('cancelHigherLossy', ticket)
          .then<void>((_) {}, onError: (Object _) {}));
    }
    if (displayed || ticket != null) notifyListeners();
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}
