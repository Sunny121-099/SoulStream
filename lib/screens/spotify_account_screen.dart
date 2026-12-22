import 'package:flutter/material.dart';

import '../services/spotify_cookie_service.dart';
import '../services/spotify_oauth.dart' show updateSpotifyListenerName;
import 'spotify_webview_signin_screen.dart';

class SpotifyAccountTile extends StatefulWidget {
  const SpotifyAccountTile({super.key});

  @override
  State<SpotifyAccountTile> createState() => _SpotifyAccountTileState();
}

class _SpotifyAccountTileState extends State<SpotifyAccountTile> {
  bool _connected = false;

  @override
  void initState() {
    super.initState();
    _checkStatus();
  }

  Future<void> _checkStatus() async {
    final spDc = await SpotifyCookieService.getSavedSpDc();
    if (!mounted) {
      return;
    }
    setState(() => _connected = spDc != null);
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.graphic_eq_rounded, color: Color(0xff1ed760)),
      title: Text(_connected ? 'Spotify connected' : 'Sign in with Spotify'),
      subtitle: Text(
        _connected
            ? 'Manage your Spotify account and playlists.'
            : 'View your Spotify profile and playlists.',
      ),
      onTap: () async {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => const _SpotifyAccountScreen()),
        );
        await _checkStatus();
      },
    );
  }
}

class _SpotifyAccountScreen extends StatefulWidget {
  const _SpotifyAccountScreen();

  @override
  State<_SpotifyAccountScreen> createState() => _SpotifyAccountState();
}

class _SpotifyAccountState extends State<_SpotifyAccountScreen> {
  bool _loading = true;
  bool _connected = false;
  String? _profileName;
  List<Map<String, dynamic>> _playlists = const [];
  String? _notice;

  @override
  void initState() {
    super.initState();
    _loadAccount();
  }

  Future<void> _loadAccount() async {
    setState(() {
      _loading = true;
      _notice = null;
    });

    final spDc = await SpotifyCookieService.getSavedSpDc();
    if (spDc == null) {
      updateSpotifyListenerName(null);
      if (!mounted) {
        return;
      }
      setState(() {
        _connected = false;
        _profileName = null;
        _playlists = const [];
        _loading = false;
      });
      return;
    }

    final profileName = await SpotifyCookieService.fetchUserProfileName();
    final playlists = await SpotifyCookieService.fetchUserPlaylists();
    updateSpotifyListenerName(profileName == null ? null : (name: profileName, artists: <String>[]));

    if (!mounted) {
      return;
    }
    setState(() {
      _connected = true;
      _profileName = profileName;
      _playlists = playlists;
      _loading = false;
      _notice = profileName == null
          ? (SpotifyCookieService.lastError ??
              'Could not verify your Spotify session. Try refreshing or signing in again.')
          : null;
    });
  }

  Future<void> _refreshAccount() async {
    final spDc = await SpotifyCookieService.getSavedSpDc();
    if (spDc != null) {
      final token = await SpotifyCookieService.getValidAccessToken();
      if (token == null) {
        if (!mounted) {
          return;
        }
        await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => const SpotifyWebViewSignInScreen(
              initialUrl: 'https://open.spotify.com/',
            ),
          ),
        );
        if (!mounted) {
          return;
        }
      }
    }
    await _loadAccount();
  }

  Future<void> _signIn() async {
    final signedIn = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => const SpotifyWebViewSignInScreen(),
      ),
    );
    if (!mounted) {
      return;
    }
    if (signedIn == true) {
      await _loadAccount();
    }
  }

  Future<void> _disconnect() async {
    await SpotifyCookieService.disconnect();
    updateSpotifyListenerName(null);
    if (!mounted) {
      return;
    }
    setState(() {
      _connected = false;
      _profileName = null;
      _playlists = const [];
      _notice = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Spotify'),
        actions: [
          if (_connected)
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loading ? null : _refreshAccount,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (!_connected) ...[
                  FilledButton(
                    onPressed: _signIn,
                    child: const Text('Sign in with Spotify'),
                  ),
                ] else ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.graphic_eq_rounded,
                      color: Color(0xff1ed760),
                    ),
                    title: Text(_profileName ?? 'Spotify account'),
                    subtitle: Text(
                      _profileName != null
                          ? 'Connected to Spotify'
                          : 'Session saved — token verification failed',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _refreshAccount,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Refresh'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _disconnect,
                          child: const Text('Disconnect'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (_playlists.isNotEmpty) ...[
                    Text(
                      'Playlists',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    for (final playlist in _playlists)
                      Builder(
                        builder: (context) {
                          final name =
                              (playlist['name'] as String?)?.trim() ??
                                  'Untitled playlist';
                          final tracks = playlist['tracks'];
                          final trackCount =
                              tracks is Map ? tracks['total'] : null;
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.queue_music_rounded),
                            title: Text(name),
                            subtitle: trackCount is int
                                ? Text(
                                    '$trackCount ${trackCount == 1 ? 'track' : 'tracks'}',
                                  )
                                : null,
                          );
                        },
                      ),
                  ] else if (_profileName != null) ...[
                    const Text('No playlists found.'),
                  ],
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
