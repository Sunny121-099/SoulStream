import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/spotify_oauth.dart';

class SpotifyAccountTile extends StatelessWidget {
  const SpotifyAccountTile({super.key});

  @override
  Widget build(BuildContext context) => ListTile(
        leading: const Icon(Icons.graphic_eq_rounded, color: Color(0xff1ed760)),
        title: const Text('Sign in with Spotify'),
        subtitle: const Text('View your Spotify profile and top artists.'),
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => const _SpotifyAccountScreen()),
        ),
      );
}

class _SpotifyAccountScreen extends StatefulWidget {
  const _SpotifyAccountScreen();

  @override
  State<_SpotifyAccountScreen> createState() => _SpotifyAccountState();
}

class _SpotifyAccountState extends State<_SpotifyAccountScreen> {
  static const _callbackPath = '/spotify/callback';
  static SpotifyProfile? _profile;

  final _clientId = TextEditingController(text: SpotifyOAuth.configuredClient);
  HttpServer? _callback;
  Completer<String>? _authorization;
  bool _connecting = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    if (SpotifyOAuth.configuredClient.isEmpty) unawaited(_loadClient());
  }

  Future<void> _loadClient() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted && _clientId.text.isEmpty) {
      _clientId.text = prefs.getString(SpotifyOAuth.clientKey) ?? '';
    }
  }

  @override
  void dispose() {
    _clientId.dispose();
    final pending = _authorization;
    if (pending != null && !pending.isCompleted) pending.complete('');
    unawaited(_callback?.close(force: true));
    super.dispose();
  }

  Future<void> _connect() async {
    if (_connecting) return;
    final clientId = _clientId.text.trim();
    if (!SpotifyOAuth.validClient(clientId)) {
      setState(() => _notice = 'Enter the Client ID from your Spotify app.');
      return;
    }
    setState(() {
      _connecting = true;
      _notice = null;
    });
    final verifier = SpotifyOAuth.nonce();
    final state = SpotifyOAuth.nonce();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(SpotifyOAuth.clientKey, clientId);
      if (!mounted) return;
      final callback = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _callback = callback;
      if (!mounted) return;
      final redirect = 'http://127.0.0.1:${callback.port}$_callbackPath';
      final result = Completer<String>();
      _authorization = result;
      callback.listen((request) async {
        final valid = request.method == 'GET' &&
            request.uri.path == _callbackPath &&
            request.uri.queryParameters['state'] == state &&
            !result.isCompleted;
        final code = valid ? request.uri.queryParameters['code'] : null;
        request.response
          ..statusCode = valid ? HttpStatus.ok : HttpStatus.badRequest
          ..headers.contentType = ContentType.text
          ..headers.set('Cache-Control', 'no-store')
          ..headers.set('Referrer-Policy', 'no-referrer')
          ..write(code != null
              ? 'Return to SoulStream to finish connecting.'
              : 'No Spotify authorization received.');
        if (valid) result.complete(code ?? '');
        await request.response.close();
      });
      final opened = await launchUrl(
        SpotifyOAuth.authorizationUrl(
          clientId: clientId, redirect: redirect, verifier: verifier, state: state,
        ),
        mode: LaunchMode.externalApplication,
      );
      if (!opened) {
        throw const FormatException('The Spotify sign-in page could not open.');
      }
      final code = await result.future.timeout(const Duration(minutes: 2));
      if (!mounted) return;
      if (code.isEmpty) {
        throw const FormatException('Spotify authorization was canceled.');
      }
      final profile = await SpotifyOAuth.complete(
        clientId: clientId, redirect: redirect, verifier: verifier, code: code,
      );
      if (mounted) setState(() => _profile = profile);
    } on FormatException catch (error) {
      if (mounted) {
        setState(() =>
            _notice = error.message as String? ?? 'Spotify could not connect.');
      }
    } on TimeoutException {
      if (mounted) {
        setState(() => _notice = 'Spotify sign-in timed out. Try again.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _notice = 'Spotify could not connect. Try again.');
      }
    } finally {
      await _callback?.close(force: true);
      _callback = null;
      _authorization = null;
      if (mounted) setState(() => _connecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    return Scaffold(
      appBar: AppBar(title: const Text('Spotify')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (profile == null) ...[
            if (SpotifyOAuth.configuredClient.isEmpty) ...[
              TextField(
                controller: _clientId,
                autocorrect: false,
                decoration:
                    const InputDecoration(labelText: 'Spotify Client ID'),
              ),
              const SizedBox(height: 8),
              const SelectableText(
                  'Register this redirect URI in your Spotify app\nhttp://127.0.0.1/spotify/callback'),
              const SizedBox(height: 18),
            ],
            FilledButton(
              onPressed: _connecting ? null : _connect,
              child: Text(
                  _connecting ? 'Waiting for Spotify…' : 'Sign in with Spotify'),
            ),
          ] else ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.graphic_eq_rounded,
                  color: Color(0xff1ed760)),
              title: Text(profile.name),
              subtitle: const Text('Connected for this session'),
            ),
            if (profile.artists.isNotEmpty)
              Text('Top artists',
                  style: Theme.of(context).textTheme.titleLarge),
            for (final artist in profile.artists) ListTile(title: Text(artist)),
            OutlinedButton(
              onPressed: () => setState(() => _profile = null),
              child: const Text('Disconnect'),
            ),
          ],
          if (_notice case final message?) ...[
            const SizedBox(height: 12),
            Text(message),
          ],
        ],
      ),
    );
  }
}
