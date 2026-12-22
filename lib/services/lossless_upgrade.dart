import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/song.dart';
import 'audio_sources.dart';
import 'lossless_offer_probe.dart';

typedef UpgradeCommand = Future<Map> Function(String method, Map<String, Object> args);
typedef UpgradeProbe = Future<LosslessGeometry?> Function(Uri uri);

/// One ticket per loaded media item. Native rendering owns the sample clock:
/// a bounded offer never changes it; only an explicit tap starts preparation.
class LosslessUpgrade extends ChangeNotifier {
  LosslessUpgrade({UpgradeCommand? send, UpgradeProbe? probe})
      : _send = send ?? _android, _probe = probe ?? probeLosslessHeader;
  final UpgradeCommand _send;
  final UpgradeProbe _probe;
  static const _channel = MethodChannel('com.soulstream.app/local_audio');
  static Future<Map> _android(String method, Map<String, Object> args) async =>
      await _channel.invokeMapMethod<Object?, Object?>(method, args) ?? const {};

  int _generation = 0;
  Map<String, Object>? _ticket;
  ProviderAudio? _offer;
  Timer? _timer;
  Timer? _feedbackTimer;
  bool _reading = false;
  bool _probing = false;
  bool manualAttempt = false;
  String? reason;
  String? codec;
  int? rate;
  int? bitDepth;
  String? source;
  /// A personal-library fallback is not an in-place native upgrade source.
  static const noDirectSourceReason = 'No direct lossless source configured';
  bool get active => codec != null;
  bool get probing => _probing;
  bool get available => _offer != null && !_probing && !active;
  bool get preparing => _ticket != null && !_probing && !available && !active;
  int? get offeredBitDepth => _offer?.bitDepth;
  int? get session => _ticket?['session'] as int?;

  bool _allowedAudio(ProviderAudio audio, int maxDepth) =>
      audio.uri.scheme == 'https' && audio.uri.host.isNotEmpty &&
      audio.uri.userInfo.isEmpty && !audio.uri.hasFragment &&
      (audio.codec == 'FLAC' || audio.codec == 'WAV') &&
      (audio.bitDepth == null || audio.bitDepth == 16 ||
          (maxDepth >= 24 && audio.bitDepth == 24));

  Future<Map> _capability(Map<String, Object> ticket, {required bool background}) =>
      _send('upgradeCapability', {...ticket, 'background': background})
          .timeout(const Duration(seconds: 4));

  /// Light background metadata and header validation only. No full track
  /// download, native decoding, output reconfiguration, or automatic switch.
  Future<void> offer({
    required Song song,
    required int session,
    required Duration duration,
    required bool allowed,
    required Stream<ProviderAudio> Function() candidates,
  }) async {
    if (_ticket != null || !allowed || session <= 0 || duration <= Duration.zero) return;
    final ticket = <String, Object>{'token': '${++_generation}:${song.id}', 'session': session};
    _ticket = ticket;
    _probing = true;
    _feedbackTimer?.cancel();
    _feedbackTimer = null;
    manualAttempt = false;
    reason = null;
    try {
      final cap = await _capability(ticket, background: true);
      if (ticket != _ticket) return;
      final maxDepth = cap['maxDepth'];
      if (maxDepth is! int || maxDepth < 16 || cap['rate'] is! int || cap['channels'] is! int) return;
      final watch = Stopwatch()..start();
      // Bounded to the first two compatible candidates, including the range
      // checks. The caller applies strict recording metadata matching.
      await for (final match in candidates()
          .where((a) => _allowedAudio(a, maxDepth)).take(2)
          .timeout(const Duration(seconds: 6))) {
        if (ticket != _ticket || watch.elapsed > const Duration(seconds: 8)) return;
        final geometry = await _probe(match.uri).timeout(const Duration(seconds: 4));
        if (ticket != _ticket || watch.elapsed > const Duration(seconds: 12)) return;
        if (geometry == null || geometry.codec != match.codec ||
            geometry.rate != cap['rate'] || geometry.channels != cap['channels'] ||
            !const {16, 24}.contains(geometry.bitDepth) || geometry.bitDepth > maxDepth ||
            (match.bitDepth != null && match.bitDepth != geometry.bitDepth) ||
            (match.sampleRate != null && match.sampleRate != geometry.rate)) continue;
        _offer = (uri: match.uri, source: match.source, codec: geometry.codec,
            bitrate: match.bitrate, bitDepth: geometry.bitDepth, sampleRate: geometry.rate);
        return;
      }
    } catch (_) {
      // Speculative work must never surface a playback error.
    } finally {
      if (ticket == _ticket) {
        _probing = false;
        if (_offer == null) {
          _ticket = null;
        } else {
          _timer = Timer(const Duration(seconds: 45), () {
            if (ticket == _ticket && available) {
              cancel();
              notifyListeners();
            }
          });
        }
        notifyListeners();
      }
    }
  }

  /// Explicit tap. The native renderer verifies the same live waveform,
  /// source header, duration, decoder output and current route again.
  Future<void> acceptOffer({bool automatic = false}) async {
    final ticket = _ticket;
    final match = _offer;
    if (ticket == null || match == null || !available) return;
    _feedbackTimer?.cancel();
    _feedbackTimer = null;
    manualAttempt = !automatic;
    _offer = null;
    _timer?.cancel();
    _timer = null;
    notifyListeners();
    try {
      final cap = await _capability(ticket, background: true);
      if (ticket != _ticket) return;
      final depth = cap['maxDepth'];
      if (depth is! int || depth < (match.bitDepth ?? 16) || cap['rate'] != match.sampleRate) {
        _fail('Output or network changed. Original stream kept.');
        return;
      }
      await _prepare(ticket, match);
    } catch (_) {
      if (ticket == _ticket) _fail('Couldn’t prepare lossless. Original stream kept.');
    }
  }

  /// Existing explicit one-song command, including when Data Saver is on.
  Future<void> start({
    required Song song,
    required int session,
    required Duration duration,
    required bool allowed,
    required Stream<ProviderAudio> Function() candidates,
    FutureOr<bool> Function()? hasDirectSource,
  }) async {
    if (_probing || available) cancel();
    if (_ticket != null) return;
    _feedbackTimer?.cancel();
    _feedbackTimer = null;
    manualAttempt = true;
    if (!allowed || session <= 0 || duration <= Duration.zero) {
      _setReason('Seamless lossless is unavailable for this stream');
      return;
    }
    final ticket = <String, Object>{'token': '${++_generation}:${song.id}', 'session': session};
    _ticket = ticket;
    reason = null;
    notifyListeners();
    try {
      if (hasDirectSource != null) {
        final configured = await hasDirectSource();
        if (ticket != _ticket) return;
        if (!configured) {
          _fail(noDirectSourceReason);
          return;
        }
      }
      final cap = await _capability(ticket, background: false);
      if (ticket != _ticket) return;
      final depth = cap['maxDepth'];
      if (depth is! int || depth < 16) {
        _fail('Seamless switching is unavailable on this output');
        return;
      }
      final matches = await candidates().where((a) => _allowedAudio(a, depth))
          .take(1).toList().timeout(const Duration(seconds: 15));
      if (ticket != _ticket) return;
      final match = matches.firstOrNull;
      if (match == null) {
        _fail('No matching lossless recording from your configured sources');
        return;
      }
      await _prepare(ticket, match);
    } catch (_) {
      if (ticket == _ticket) _fail('Couldn’t prepare lossless. Original stream kept.');
    }
  }

  Future<void> _prepare(Map<String, Object> ticket, ProviderAudio match) async {
    source = match.source;
    final result = await _send('prepareUpgrade', {
      ...ticket, 'url': match.uri.toString(), 'bitDepth': match.bitDepth ?? 0,
    }).timeout(const Duration(seconds: 4));
    if (ticket != _ticket) return;
    if (result['reason'] is String) {
      _fail(result['reason'] as String);
      return;
    }
    _timer = Timer.periodic(const Duration(milliseconds: 400), (_) => _poll(ticket));
    await _poll(ticket);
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
          const {'FLAC', 'WAV'}.contains(status['codec']) &&
          const {16, 24}.contains(status['bitDepth']) &&
          status['rate'] is int && (status['rate'] as int) > 0;
      if (verified == active) return;
      codec = verified ? status['codec'] as String : null;
      rate = verified ? status['rate'] as int : null;
      bitDepth = verified ? status['bitDepth'] as int : null;
      // Keep checking after activation. A seek or route failure can return
      // to the original stream and must promptly remove a stale badge.
      notifyListeners();
    } catch (_) {
      if (ticket == _ticket) _fail('Couldn’t verify the output. Original stream kept.');
    } finally {
      if (ticket == _ticket) _reading = false;
    }
  }

  void _fail(String message) {
    final wasManual = manualAttempt;
    cancel();
    manualAttempt = wasManual;
    _setReason(message);
  }

  void _setReason(String message) {
    _feedbackTimer?.cancel();
    reason = message;
    if (manualAttempt) {
      // Feedback is ephemeral even if playback is paused or the playhead
      // never changes. Retry/cancel/dispose invalidate the old timer.
      _feedbackTimer = Timer(const Duration(seconds: 3), () {
        _feedbackTimer = null;
        reason = null;
        manualAttempt = false;
        notifyListeners();
      });
    }
    notifyListeners();
  }

  void cancel() {
    final ticket = _ticket;
    _timer?.cancel();
    _timer = null;
    _feedbackTimer?.cancel();
    _feedbackTimer = null;
    _ticket = null;
    _offer = null;
    _probing = false;
    manualAttempt = false;
    _reading = false;
    codec = null;
    rate = null;
    bitDepth = null;
    source = null;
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
