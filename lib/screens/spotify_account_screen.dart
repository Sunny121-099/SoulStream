import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/spotify_android_callback.dart';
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
  static SpotifyProfile? _profile;

  HttpServer? _callback;
  Completer<Map<String, String>?>? _authorization;
  bool _connecting = false;
  String? _notice;

  @override
  void dispose() {
    final pending = _authorization;
    if (pending != null && !pending.isCompleted) pending.complete(null);
    unawaited(_callback?.close(force: true));
    super.dispose();
  }

  Future<void> _connect() async {
    if (_connecting) return;
    const clientId = SpotifyOAuth.configuredClient;
    if (!SpotifyOAuth.validClient(clientId)) return;
    setState(() {
      _connecting = true;
      _notice = null;
    });
    final verifier = SpotifyOAuth.nonce();
    final state = SpotifyOAuth.nonce();
    try {
      final callback = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      if (!mounted) {
        await callback.close(force: true);
        return;
      }
      _callback = callback;
      final address =
          Uri.parse(SpotifyOAuth.androidRedirect).replace(port: callback.port);
      final redirect = address.toString();
      final result = Completer<Map<String, String>?>();
      _authorization = result;
      var consumed = false;
      callback.listen((request) async {
        final parameters = request.uri.queryParameters;
        final valid = request.method == 'GET' &&
            !consumed &&
            !result.isCompleted &&
            SpotifyAndroidCallback.matches(request.uri, address.path, state);
        if (valid) consumed = true;
        request.response
          ..statusCode = valid ? HttpStatus.ok : HttpStatus.badRequest
          ..headers.contentType = valid ? ContentType.html : ContentType.text
          ..headers.set('Cache-Control', 'no-store')
          ..headers.set('Referrer-Policy', 'no-referrer')
          ..headers.set('Content-Security-Policy',
              "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'")
          ..write(valid
              ? SpotifyAndroidCallback.returnPage(
                  accepted: parameters.containsKey('code'),
                  android: Platform.isAndroid,
                )
              : 'Invalid Spotify callback.');
        try {
          await request.response.close();
        } catch (_) {
          // The selected browser can close before the response is delivered.
        }
        if (valid && !result.isCompleted) result.complete(parameters);
      });
      final url = SpotifyOAuth.authorizationUrl(
        clientId: clientId,
        redirect: redirect,
        verifier: verifier,
        state: state,
      );
      final customTab = await supportsLaunchMode(LaunchMode.inAppBrowserView);
      if (!mounted) return;
      final opened = (customTab &&
              await launchUrl(url, mode: LaunchMode.inAppBrowserView)) ||
          await launchUrl(url, mode: LaunchMode.externalApplication);
      if (!opened) {
        throw const FormatException('The Spotify sign-in page could not open.');
      }
      final parameters =
          await result.future.timeout(const Duration(minutes: 5));
      if (!mounted || parameters == null) return;
      final profile = await SpotifyOAuth.complete(
        clientId: clientId,
        redirect: redirect,
        verifier: verifier,
        code: SpotifyOAuth.authorizationCode(parameters, state),
      );
      if (mounted) setState(() => _profile = profile);
    } on FormatException catch (error) {
      if (mounted) {
        setState(() =>
            _notice = error.message as String? ?? 'Spotify could not connect.');
      }
    } on TimeoutException {
      if (mounted) {
        setState(() => _notice =
            'Spotify didn’t return to the app. Check the registered callback address.');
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
            const Text(
              'Sign in on Spotify’s website. SoulStream never sees your password.',
            ),
            const SizedBox(height: 18),
            if (!SpotifyOAuth.validClient(SpotifyOAuth.configuredClient))
              const Text('Spotify sign-in is not available in this build.')
            else
              FilledButton(
                onPressed: _connecting ? null : _connect,
                child: Text(_connecting
                    ? 'Waiting for Spotify…'
                    : 'Sign in with Spotify'),
              ),
            if (_connecting)
              TextButton(
                onPressed: () {
                  final pending = _authorization;
                  if (pending != null && !pending.isCompleted) {
                    pending.complete(null);
                  }
                },
                child: const Text('Cancel sign-in'),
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
