import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../services/spotify_login.dart';

class SpotifyAccountTile extends StatelessWidget {
  const SpotifyAccountTile({super.key});

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.graphic_eq_rounded, color: Color(0xff1ed760)),
    title: const Text('Connect Spotify'),
    subtitle: const Text('Sign in with Spotify to view your top artists.'),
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
  static const _configuredClient = String.fromEnvironment(
    'SOULSTREAM_SPOTIFY_CLIENT_ID',
  );
  static _SpotifyProfile? _profile;

  HttpServer? _callback;
  Completer<String>? _authorization;
  bool _connecting = false;
  String? _notice;

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  void _cancel() {
    final pending = _authorization;
    if (pending != null && !pending.isCompleted) pending.complete('');
    unawaited(_callback?.close(force: true));
  }

  Future<bool> _openSpotify(Uri uri) async {
    if (Platform.isAndroid) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) {
          return true;
        }
      } catch (_) {
        // A device without Custom Tabs can use the system browser instead.
      }
    }
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _connect() async {
    if (_connecting) return;
    const clientId = _configuredClient;
    if (clientId.isEmpty) return;
    setState(() {
      _connecting = true;
      _notice = null;
    });
    final login = SpotifyLogin();
    final client = http.Client();
    try {
      final callback = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _callback = callback;
      if (!mounted) return;
      final redirect = SpotifyLogin.callbackUri(callback.port);
      final result = Completer<String>();
      setState(() => _authorization = result);
      var consumed = false;
      callback.listen((request) async {
        final valid =
            request.method == 'GET' &&
            login.matchesCallback(request.uri) &&
            !consumed &&
            !result.isCompleted;
        if (!valid) {
          request.response
            ..statusCode = HttpStatus.badRequest
            ..headers.set('Cache-Control', 'no-store')
            ..write('Invalid Spotify callback.');
          await request.response.close();
          return;
        }

        consumed = true;
        final code = request.uri.queryParameters['code'];
        request.response
          ..headers.contentType = ContentType.html
          ..headers.set('Cache-Control', 'no-store')
          ..headers.set('Referrer-Policy', 'no-referrer')
          ..headers.set(
            'Content-Security-Policy',
            "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'",
          )
          ..write(
            SpotifyLogin.returnPage(
              accepted: code != null,
              android: Platform.isAndroid,
            ),
          );
        try {
          await request.response.close();
        } finally {
          if (!result.isCompleted) result.complete(code ?? '');
        }
      });
      final opened = await _openSpotify(login.authorizeUri(clientId, redirect));
      if (!opened) {
        throw const FormatException('The Spotify sign-in page could not open.');
      }
      final code = await result.future.timeout(const Duration(minutes: 2));
      if (!mounted) return;
      if (code.isEmpty) {
        throw const FormatException('Spotify authorization was canceled.');
      }
      final tokenReply = await client
          .post(
            Uri.https('accounts.spotify.com', '/api/token'),
            body: {
              'grant_type': 'authorization_code',
              'client_id': clientId,
              'redirect_uri': redirect.toString(),
              'code_verifier': login.verifier,
              'code': code,
            },
          )
          .timeout(const Duration(seconds: 12));
      final token = tokenReply.statusCode == 200
          ? (jsonDecode(tokenReply.body) as Map)['access_token']
          : null;
      if (token is! String || token.isEmpty) {
        throw const FormatException(
          'Spotify could not finish signing in. Check the callback registered for this app.',
        );
      }
      final replies = await Future.wait([
        for (final target in [
          Uri.https('api.spotify.com', '/v1/me'),
          Uri.https('api.spotify.com', '/v1/me/top/artists', {'limit': '8'}),
        ])
          client
              .get(target, headers: {'Authorization': 'Bearer $token'})
              .timeout(const Duration(seconds: 12)),
      ]);
      if (replies.any((reply) => reply.statusCode == 403)) {
        throw const FormatException(
          'Spotify denied access. Check the app’s allowed users.',
        );
      }
      if (replies.any((reply) => reply.statusCode != 200)) {
        throw const FormatException(
          'Spotify could not load your profile. Try connecting again.',
        );
      }
      final profile = jsonDecode(utf8.decode(replies.first.bodyBytes)) as Map;
      final top = jsonDecode(utf8.decode(replies.last.bodyBytes)) as Map;
      if (mounted) {
        setState(
          () => _profile = (
            name: profile['display_name'] as String? ?? 'Spotify account',
            artists: [
              for (final item in (top['items'] as List? ?? const []))
                if (item case {'name': final String name}) name,
            ],
          ),
        );
      }
    } on FormatException catch (error) {
      if (mounted) {
        setState(
          () => _notice =
              error.message as String? ?? 'Spotify could not connect.',
        );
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
            const Text(
              'Sign in on Spotify’s website. SoulStream never sees your password.',
            ),
            const SizedBox(height: 18),
            if (_configuredClient.isEmpty)
              const Text('Spotify sign-in is not available in this build.')
            else
              FilledButton(
                onPressed: _connecting ? null : _connect,
                child: Text(
                  _connecting ? 'Waiting for Spotify…' : 'Sign in with Spotify',
                ),
              ),
            if (_connecting)
              TextButton(
                onPressed: _authorization?.isCompleted == false
                    ? _cancel
                    : null,
                child: const Text('Cancel sign-in'),
              ),
          ] else ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.graphic_eq_rounded,
                color: Color(0xff1ed760),
              ),
              title: Text(profile.name),
              subtitle: const Text('Connected for this session'),
            ),
            if (profile.artists.isNotEmpty)
              Text(
                'Top artists',
                style: Theme.of(context).textTheme.titleLarge,
              ),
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
