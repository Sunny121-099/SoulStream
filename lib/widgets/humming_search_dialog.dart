import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/listening_context.dart';
import '../services/player_manager.dart';

class HummingSearchDialog extends StatefulWidget {
  const HummingSearchDialog({super.key, required this.player});

  final PlayerManager player;

  @override
  State<HummingSearchDialog> createState() => _HummingSearchDialogState();
}

class _HummingSearchDialogState extends State<HummingSearchDialog> {
  static const _channel = MethodChannel('com.soulstream.app/local_audio');
  final _listening = ListeningContext.instance;
  late final Future<bool> _available = _listening.hummingAvailable();
  List<({String title, String artist})>? _matches;
  Timer? _recordingTimer;
  var _hasClip = false;
  var _clipReady = false;
  var _busy = false;
  String? _error;

  Future<void> _openGoogleSongSearch() async {
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      if (widget.player.isPlaying) await widget.player.pausePlayback();
      if (!mounted) return;
      final opened = await _channel.invokeMethod<bool>('openGoogleSongSearch');
      if (!mounted) return;
      if (opened == true) {
        Navigator.pop(context);
      } else {
        setState(() => _error =
            'Open the Google app and tap the mic, then Search a song.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Open the Google app and tap the mic, then Search a song.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.player.isPlaying) await widget.player.pausePlayback();
      if (!mounted) return;
      final ok = await _channel.invokeMethod<bool>('startHumming') == true;
      if (!mounted) return;
      setState(() {
        _hasClip = ok;
        _clipReady = false;
        if (!ok) _error = 'Allow microphone access to record a tune.';
      });
      if (ok) {
        _recordingTimer = Timer(const Duration(seconds: 12), () {
          if (mounted) setState(() => _clipReady = true);
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Couldn’t start the microphone.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _match() async {
    _recordingTimer?.cancel();
    setState(() {
      _hasClip = false;
      _busy = true;
    });
    try {
      final recording = await _channel.invokeMethod<Uint8List>('finishHumming');
      if (!mounted) return;
      if (recording == null || recording.isEmpty) {
        setState(() => _error = 'Record a few seconds of the melody first.');
        return;
      }
      final matches = await _listening.matchHumming(recording);
      if (mounted) setState(() => _matches = matches);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Couldn’t match the recording. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _recordingTimer?.cancel();
    unawaited(
        _channel.invokeMethod<void>('cancelHumming').catchError((Object _) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
        future: _available,
        builder: (context, snapshot) {
          final available = snapshot.data == true;
          return AlertDialog(
            title: const Text('Hum or sing a song'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (available && _matches == null)
                    Text(switch ((_hasClip, _clipReady)) {
                      (true, true) => 'Clip ready. Tap Match song to send it.',
                      (true, false) =>
                        'Recording… Hum or sing for up to 12 seconds.',
                      _ =>
                        'Record the melody, then send the clip to the song matcher.',
                    }),
                  if (!available &&
                      snapshot.connectionState == ConnectionState.done)
                    const Text(
                        'Identify the tune with Google Song Search, then search SoulStream for the title it finds.'),
                  if (_error case final error?) Text(error),
                  if (_matches?.isEmpty == true)
                    const Text('No match. Try a different part of the melody.'),
                  for (final match in _matches ?? const [])
                    ListTile(
                      title: Text(match.title),
                      subtitle:
                          match.artist.isEmpty ? null : Text(match.artist),
                      onTap: () => Navigator.pop(
                          context, '${match.title} ${match.artist}'.trim()),
                    ),
                  if (_busy ||
                      snapshot.connectionState == ConnectionState.waiting)
                    const Padding(
                      padding: EdgeInsets.only(top: 14),
                      child: LinearProgressIndicator(),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close')),
              if (!_hasClip && _matches?.isNotEmpty != true)
                TextButton(
                  onPressed: _busy ? null : _openGoogleSongSearch,
                  child: const Text('Open Google Song Search'),
                ),
              if (available && _matches?.isNotEmpty != true)
                FilledButton(
                  onPressed: _busy
                      ? null
                      : _hasClip
                          ? _match
                          : () {
                              setState(() => _matches = null);
                              unawaited(_start());
                            },
                  child: Text(_hasClip ? 'Match song' : 'Start recording'),
                ),
            ],
          );
        },
      );
}
