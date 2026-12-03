import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

class SpotifyAccountTile extends StatelessWidget {
  const SpotifyAccountTile({super.key});

  @override
  Widget build(BuildContext context) => ListTile(
        leading: const Icon(Icons.graphic_eq_rounded, color: Color(0xff1ed760)),
        title: const Text('Connect Spotify'),
        subtitle: const Text('View your Spotify profile and top artists.'),
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => const _SpotifyAccountScreen()),
        ),
      );
}

typedef _SpotifyProfile = ({String name, List<String> artists});

class _SpotifyAccountScreen extends StatefulWidget {
  const _SpotifyAccountScreen();

  @override
  State<_SpotifyAccountScreen> createState() => _SpotifyAccountState();
}

class _SpotifyAccountState extends State<_SpotifyAccountScreen> {
  static const _clientKey = 'spotify_client_id';
  static const _callbackPath = '/spotify/callback';
  static const _configuredClient =
      String.fromEnvironment('SOULSTREAM_SPOTIFY_CLIENT_ID');
  static _SpotifyProfile? _profile;

  final _clientId = TextEditingController(text: _configuredClient);
  HttpServer? _callback;
  Completer<String>? _authorization;
  bool _connecting = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    if (_configuredClient.isEmpty) unawaited(_loadClient());
  }

  Future<void> _loadClient() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted && _clientId.text.isEmpty) {
      _clientId.text = prefs.getString(_clientKey) ?? '';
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

  static String _randomSecret() {
    final random = Random.secure();
    return base64Url
        .encode(List<int>.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }

  Future<void> _connect() async {
    if (_connecting) return;
    final clientId = _clientId.text.trim();
    if (!RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(clientId)) {
      setState(() => _notice = 'Enter the Client ID from your Spotify app.');
      return;
    }
    setState(() {
      _connecting = true;
      _notice = null;
    });
    final verifier = _randomSecret();
    final state = _randomSecret();
    final challenge = base64Url
        .encode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');
    final client = http.Client();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_clientKey, clientId);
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
        Uri.https('accounts.spotify.com', '/authorize', {
          'client_id': clientId,
          'response_type': 'code',
          'redirect_uri': redirect,
          'scope': 'user-top-read',
          'code_challenge_method': 'S256',
          'code_challenge': challenge,
          'state': state,
        }),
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
      final tokenReply = await client.post(
        Uri.https('accounts.spotify.com', '/api/token'),
        body: {
          'grant_type': 'authorization_code',
          'client_id': clientId,
          'redirect_uri': redirect,
          'code_verifier': verifier,
          'code': code,
        },
      ).timeout(const Duration(seconds: 12));
      final token = tokenReply.statusCode == 200
          ? (jsonDecode(tokenReply.body) as Map)['access_token']
          : null;
      if (token is! String || token.isEmpty) {
        throw const FormatException(
            'Spotify could not finish signing in. Check the callback registered for this app.');
      }
      final replies = await Future.wait([
        for (final target in [
          Uri.https('api.spotify.com', '/v1/me'),
          Uri.https('api.spotify.com', '/v1/me/top/artists', {'limit': '8'}),
        ])
          client.get(target, headers: {
            'Authorization': 'Bearer $token'
          }).timeout(const Duration(seconds: 12)),
      ]);
      if (replies.any((reply) => reply.statusCode == 403)) {
        throw const FormatException(
            'Spotify denied access. Check the app’s allowed users.');
      }
      if (replies.any((reply) => reply.statusCode != 200)) {
        throw const FormatException(
            'Spotify could not load your profile. Try connecting again.');
      }
      final profile = jsonDecode(utf8.decode(replies.first.bodyBytes)) as Map;
      final top = jsonDecode(utf8.decode(replies.last.bodyBytes)) as Map;
      if (mounted) {
        setState(() => _profile = (
              name: profile['display_name'] as String? ?? 'Spotify account',
              artists: [
                for (final item in (top['items'] as List? ?? const []))
                  if (item case {'name': final String name}) name,
              ],
            ));
      }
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
      client.close();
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
            if (_configuredClient.isEmpty) ...[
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
                  _connecting ? 'Waiting for Spotify…' : 'Connect Spotify'),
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
