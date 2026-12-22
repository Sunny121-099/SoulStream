import 'dart:async';

import 'package:flutter/material.dart';
import 'glass_overlays.dart';
import 'package:flutter/services.dart';

import '../services/listening_context.dart';
import '../services/player_manager.dart';

class SongRecognitionDialog extends StatefulWidget {
  const SongRecognitionDialog({super.key, required this.player});

  final PlayerManager player;

  @override
  State<SongRecognitionDialog> createState() => _SongRecognitionDialogState();
}

class _SongRecognitionDialogState extends State<SongRecognitionDialog> {
  static const _channel = MethodChannel('com.soulstream.app/local_audio');
  final _listening = ListeningContext.instance;
  late Future<bool> _available = _listening.songRecognitionAvailable();
  List<({String title, String artist})>? _matches;
  Timer? _recordingTimer;
  var _hasClip = false;
  var _clipReady = false;
  var _busy = false;
  String? _error;

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.player.isPlaying) {
        setState(() => _error = 'Pause SoulStream before listening to another song.');
        return;
      }
      final ok = await _channel.invokeMethod<bool>('startHumming') == true;
      if (!mounted) return;
      setState(() {
        _hasClip = ok;
        _clipReady = false;
        if (!ok) _error = 'Allow microphone access to identify a playing song.';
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
        setState(() => _error = 'Record a few seconds of the playing song first.');
        return;
      }
      final matches = await _listening.matchPlayingSong(recording);
      if (mounted) setState(() => _matches = matches);
    } on StateError catch (error) {
      if (mounted) setState(() => _error = error.message.toString());
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Couldn’t identify the recording. Try again.');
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
          return SoulGlassAlertDialog(
            title: const Text('Identify playing song'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (available && _matches == null)
                    Text(switch ((_hasClip, _clipReady)) {
                      (true, true) => 'Clip ready. Tap Match song to send it for identification.',
                      (true, false) =>
                        'Listening to the playing song for up to 12 seconds…',
                      _ =>
                        'Play the song nearby. Humming or singing is not supported. Start recording only when ready. Match song sends the short clip to SoulStream, which sends a derived audio fingerprint to the unofficial Shazam service via ShazamIO. SoulStream does not save the clip.',
                    }),
                  if (!available &&
                      snapshot.connectionState == ConnectionState.done)
                    const Text(
                        'Song recognition is currently unavailable. Try again when the service is online.'),
                  if (_error case final error?) Text(error),
                  if (_matches?.isEmpty == true)
                    const Text('No match. Move closer to the playing music and record again.'),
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
              if (!available && snapshot.connectionState == ConnectionState.done)
                TextButton(
                  onPressed: () => setState(() {
                    _error = null;
                    _available = _listening.songRecognitionAvailable();
                  }),
                  child: const Text('Retry'),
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
