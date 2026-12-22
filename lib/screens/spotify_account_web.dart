import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../services/spotify_oauth.dart';

const _pendingKey = 'soulstream_spotify_web_pending';
SpotifyProfile? _profile;

String get _redirect {
  final uri = Uri.base;
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: uri.path.isEmpty ? '/' : uri.path,
  ).toString();
}

Future<void> resumeSpotifyBrowserSignIn(BuildContext context) async {
  final callback = Uri.base.queryParameters;
  if (!callback.containsKey('code') && !callback.containsKey('error')) return;
  String? pending;
  try {
    final storage = web.window.sessionStorage;
    pending = storage.getItem(_pendingKey);
    if (pending != null) {
      storage.removeItem(_pendingKey);
      web.window.history.replaceState(null, '', _redirect);
    }
  } catch (_) {
    return;
  }
  if (pending == null) return;
  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => _SpotifyWebScreen(
        complete: () => _finishLogin(pending!, callback),
      ),
    ),
  );
}

Future<SpotifyProfile> _finishLogin(
    String pending, Map<String, String> callback) async {
  final stored = jsonDecode(pending) as Map;
  final elapsed =
      DateTime.now().millisecondsSinceEpoch - (stored['time'] as int);
  if (elapsed < 0 ||
      elapsed > const Duration(minutes: 10).inMilliseconds ||
      stored['redirect'] != _redirect ||
      !SpotifyOAuth.isConfigured ||
      stored['client'] != SpotifyOAuth.configuredClient.trim()) {
    throw const FormatException('This Spotify sign-in expired. Start again.');
  }
  return SpotifyOAuth.complete(
    clientId: SpotifyOAuth.configuredClient.trim(),
    redirect: _redirect,
    verifier: stored['verifier'] as String,
    code: SpotifyOAuth.authorizationCode(callback, stored['state'] as String),
  );
}

class SpotifyAccountTile extends StatelessWidget {
  const SpotifyAccountTile({super.key});

  @override
  Widget build(BuildContext context) => ListTile(
        leading: const Icon(Icons.graphic_eq_rounded, color: Color(0xff1ed760)),
        title: const Text('Sign in with Spotify'),
        subtitle: const Text('Open your Spotify profile and top artists.'),
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => const _SpotifyWebScreen()),
        ),
      );
}

class _SpotifyWebScreen extends StatefulWidget {
  const _SpotifyWebScreen({this.complete});
  final Future<SpotifyProfile> Function()? complete;

  @override
  State<_SpotifyWebScreen> createState() => _SpotifyWebScreenState();
}

class _SpotifyWebScreenState extends State<_SpotifyWebScreen> {
  String? _message;
  bool _connecting = false;

  @override
  void initState() {
    super.initState();
    if (widget.complete != null) {
      unawaited(_restore());
    } else if (_profile == null && SpotifyOAuth.isConfigured) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_connect());
      });
    }
  }

  Future<void> _restore() async {
    try {
      if (widget.complete case final complete?) {
        _connecting = true;
        final profile = await complete();
        if (mounted) { setState(() => _profile = profile); updateSpotifyListenerName(profile); }
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Spotify sign-in couldn’t finish.');
      }
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _connect() async {
    final client = SpotifyOAuth.configuredClient.trim();
    if (_connecting || !SpotifyOAuth.isConfigured) return;
    final uri = Uri.parse(_redirect);
    if (uri.scheme != 'https' &&
        !(uri.scheme == 'http' && {'127.0.0.1', '::1'}.contains(uri.host))) {
      setState(() =>
          _message = 'Spotify requires HTTPS or an IP loopback preview URL.');
      return;
    }
    setState(() {
      _connecting = true;
      _message = null;
    });
    try {
      final state = SpotifyOAuth.nonce();
      final verifier = SpotifyOAuth.nonce();
      web.window.sessionStorage.setItem(
          _pendingKey,
          jsonEncode({
            'state': state,
            'verifier': verifier,
            'client': client,
            'redirect': _redirect,
            'time': DateTime.now().millisecondsSinceEpoch,
          }));
      web.window.location.assign(SpotifyOAuth.authorizationUrl(
        clientId: client,
        redirect: _redirect,
        verifier: verifier,
        state: state,
      ).toString());
    } catch (_) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _message = 'Couldn’t open Spotify sign-in in this browser.';
        });
      }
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
            if (!SpotifyOAuth.isConfigured)
              const Text(SpotifyOAuth.unavailableMessage)
            else
              FilledButton(
                onPressed: _connecting ? null : _connect,
                child: Text(_connecting ? 'Connecting…' : 'Sign in with Spotify'),
              ),
          ] else ...[
            ListTile(
                title: Text(profile.name),
                subtitle: const Text('Connected for this session')),
            if (profile.artists.isNotEmpty)
              Text('Top artists',
                  style: Theme.of(context).textTheme.titleLarge),
            for (final artist in profile.artists) ListTile(title: Text(artist)),
            OutlinedButton(
                onPressed: () { setState(() => _profile = null); updateSpotifyListenerName(null); },
                child: const Text('Disconnect')),
          ],
          if (_message case final message?) Text(message),
        ],
      ),
    );
  }
}
