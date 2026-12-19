import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/spotify_cookie_service.dart';

/// In-app WebView sign-in to Spotify that captures the `sp_dc` cookie,
/// Spotify's own live `accessToken`, and profile/playlist metadata directly
/// from `open.spotify.com`.
class SpotifyWebViewSignInScreen extends StatefulWidget {
  const SpotifyWebViewSignInScreen({super.key, this.initialUrl});

  /// Optional starting URL (e.g. `'https://open.spotify.com/'` to silently
  /// refresh an expired token using the existing WebView session cookie).
  final String? initialUrl;

  @override
  State<SpotifyWebViewSignInScreen> createState() =>
      _SpotifyWebViewSignInScreenState();
}

class _SpotifyWebViewSignInScreenState
    extends State<SpotifyWebViewSignInScreen> {
  static const String _defaultLoginUrl =
      'https://accounts.spotify.com/en/login?continue=https%3A%2F%2Fopen.spotify.com%2F';
  static const _mobileUa =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
  static const _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static const String _interceptorJs = r'''
(function() {
  function saveClientToken(raw) {
    if (typeof raw === 'string' && raw.trim().length > 0) {
      window.__soulstreamClientToken = raw.trim();
    }
  }

  function postMessagePayload(extra) {
    try {
      if (!window.SoulStreamSpotify) return;
      var payload = {};
      if (typeof window.__soulstreamToken === 'string' && window.__soulstreamToken.length > 20) {
        payload.token = window.__soulstreamToken;
      }
      if (typeof window.__soulstreamExpiry === 'number' && window.__soulstreamExpiry > 0) {
        payload.expiry = window.__soulstreamExpiry;
      }
      if (typeof window.__soulstreamClientToken === 'string' && window.__soulstreamClientToken.trim().length > 0) {
        payload.clientToken = window.__soulstreamClientToken.trim();
      }
      if (typeof window.__soulstreamProfileName === 'string' && window.__soulstreamProfileName.trim().length > 0) {
        payload.profileName = window.__soulstreamProfileName.trim();
      }
      if (Array.isArray(window.__soulstreamPlaylists) && window.__soulstreamPlaylists.length > 0) {
        payload.playlists = window.__soulstreamPlaylists;
      }
      if (extra && typeof extra === 'object') {
        var keys = Object.keys(extra);
        for (var i = 0; i < keys.length; i++) {
          payload[keys[i]] = extra[keys[i]];
        }
      }
      if (payload.token || payload.profileName || (payload.playlists && payload.playlists.length > 0)) {
        window.SoulStreamSpotify.postMessage(JSON.stringify(payload));
      }
    } catch (_) {}
  }

  function postToken(raw, expiry, clientToken) {
    try {
      if (clientToken) {
        saveClientToken(clientToken);
      }
      if (typeof raw !== 'string') return;
      var cleaned = raw.replace(/^Bearer\s+/i, '').trim();
      if (cleaned.length > 20) {
        window.__soulstreamToken = cleaned;
        if (typeof expiry === 'number' && expiry > 0) {
          window.__soulstreamExpiry = expiry;
        }
        postMessagePayload();
      }
    } catch (_) {}
  }

  function getPlaylistStore() {
    if (!Array.isArray(window.__soulstreamPlaylists)) {
      window.__soulstreamPlaylists = [];
    }
    return window.__soulstreamPlaylists;
  }

  function isGenericPlaylistLabel(name) {
    var lower = name.toLowerCase().trim();
    if (!lower) return true;
    return (
      lower === 'create playlist' ||
      lower === 'your library' ||
      lower === 'create' ||
      lower === 'collapse your library' ||
      lower === 'expand your library' ||
      lower === 'search in your library' ||
      lower === 'recents' ||
      lower === 'playlists'
    );
  }

  function addPlaylistCandidate(candidate) {
    if (!candidate || typeof candidate !== 'object') return false;
    var name = typeof candidate.name === 'string' ? candidate.name.trim() : '';
    if (!name || isGenericPlaylistLabel(name)) return false;

    var id = typeof candidate.id === 'string' ? candidate.id.trim() : '';
    var uri = typeof candidate.uri === 'string' ? candidate.uri.trim() : '';
    if (!id && uri.indexOf('spotify:playlist:') === 0) {
      id = uri.replace('spotify:playlist:', '').trim();
    }
    if (!uri && id) {
      uri = 'spotify:playlist:' + id;
    }

    var total = 0;
    if (candidate.tracks && typeof candidate.tracks === 'object' && typeof candidate.tracks.total === 'number') {
      total = candidate.tracks.total;
    } else if (typeof candidate.totalTracks === 'number') {
      total = candidate.totalTracks;
    }

    var found = getPlaylistStore();
    var lowerName = name.toLowerCase();
    for (var i = 0; i < found.length; i++) {
      var existing = found[i];
      if (!existing) continue;
      if (id && existing.id && existing.id === id) {
        if ((!existing.tracks || !existing.tracks.total) && total > 0) {
          existing.tracks = { total: total };
          return true;
        }
        return false;
      }
      if (uri && existing.uri && existing.uri === uri) {
        return false;
      }
      if (typeof existing.name === 'string' && existing.name.toLowerCase().trim() === lowerName) {
        if (!existing.id && id) {
          existing.id = id;
          existing.uri = uri;
          if (total > 0) {
            existing.tracks = { total: total };
          }
          return true;
        }
        return false;
      }
    }

    var entry = {
      id: id,
      name: name,
      uri: uri,
      tracks: { total: total }
    };
    if (Array.isArray(candidate.images) && candidate.images.length > 0) {
      entry.images = candidate.images;
    }
    found.push(entry);
    return true;
  }

  function extractTrackTotal(obj) {
    if (!obj || typeof obj !== 'object') return 0;
    if (obj.tracks && typeof obj.tracks === 'object' && typeof obj.tracks.total === 'number') {
      return obj.tracks.total;
    }
    if (obj.content && typeof obj.content === 'object' && typeof obj.content.totalCount === 'number') {
      return obj.content.totalCount;
    }
    if (typeof obj.totalCount === 'number') {
      return obj.totalCount;
    }
    return 0;
  }

  function extractImageList(obj) {
    try {
      if (obj.images && Array.isArray(obj.images.items) && obj.images.items[0] && Array.isArray(obj.images.items[0].sources) && obj.images.items[0].sources[0] && obj.images.items[0].sources[0].url) {
        return [{ url: obj.images.items[0].sources[0].url }];
      }
      if (Array.isArray(obj.images) && obj.images[0] && obj.images[0].url) {
        return [{ url: obj.images[0].url }];
      }
    } catch (_) {}
    return [];
  }

  function scanPlaylistsRecursive(node, visited, depth) {
    if (!node || typeof node !== 'object' || depth > 18) return false;
    if (visited.has(node)) return false;
    visited.add(node);

    var changed = false;
    if (Array.isArray(node)) {
      for (var i = 0; i < node.length; i++) {
        if (scanPlaylistsRecursive(node[i], visited, depth + 1)) {
          changed = true;
        }
      }
      return changed;
    }

    var uri = typeof node.uri === 'string' ? node.uri : '';
    var name = typeof node.name === 'string' ? node.name.trim() : '';
    if (uri.indexOf('spotify:playlist:') === 0 && name.length > 0) {
      var id = uri.replace('spotify:playlist:', '').trim();
      var total = extractTrackTotal(node);
      var images = extractImageList(node);
      if (addPlaylistCandidate({ id: id, name: name, uri: uri, tracks: { total: total }, images: images })) {
        changed = true;
      }
    }

    var keys = Object.keys(node);
    for (var k = 0; k < keys.length; k++) {
      var val = node[keys[k]];
      if (val && typeof val === 'object') {
        if (scanPlaylistsRecursive(val, visited, depth + 1)) {
          changed = true;
        }
      }
    }
    return changed;
  }

  function extractProfileAndPlaylists(data) {
    if (!data || typeof data !== 'object') return;
    var changed = false;

    try {
      var profileName =
        (data.data && data.data.me && data.data.me.profile && data.data.me.profile.name) ||
        (data.me && data.me.profile && data.me.profile.name) ||
        data.display_name ||
        data.username ||
        null;
      if (typeof profileName === 'string' && profileName.trim().length > 0) {
        var trimmed = profileName.trim();
        if (window.__soulstreamProfileName !== trimmed) {
          window.__soulstreamProfileName = trimmed;
          changed = true;
        }
      }
    } catch (_) {}

    try {
      var visited = new WeakSet();
      if (scanPlaylistsRecursive(data, visited, 0)) {
        changed = true;
      }
    } catch (_) {}

    if (changed) {
      postMessagePayload();
    }
  }

  function collectDomPlaylists(forcePost) {
    if (window.location.hostname !== 'open.spotify.com') return false;
    var changed = false;
    try {
      var nodes = document.querySelectorAll(
        '[aria-label*="Your Library"] [role="listitem"], [data-testid="rootlist-item"], a[href*="/playlist/"]'
      );
      for (var i = 0; i < nodes.length; i++) {
        var el = nodes[i];
        if (!el) continue;

        var href = '';
        if (el.tagName && el.tagName.toLowerCase() === 'a') {
          href = el.getAttribute('href') || '';
        } else {
          var anchor = el.querySelector ? el.querySelector('a[href*="/playlist/"]') : null;
          if (anchor) {
            href = anchor.getAttribute('href') || '';
          }
        }

        var id = '';
        if (href) {
          var match = href.match(/\/playlist\/([A-Za-z0-9]+)/);
          if (match && match[1]) {
            id = match[1];
          }
        }

        var rawText = '';
        var titleEl = el.querySelector
          ? el.querySelector('[data-testid="rootlist-item-name"], [dir="auto"], span')
          : null;
        if (titleEl && titleEl.textContent) {
          rawText = titleEl.textContent;
        } else if (el.getAttribute) {
          rawText = el.getAttribute('aria-label') || el.textContent || '';
        }

        var name = String(rawText).split('\n')[0].trim();
        if (!name || isGenericPlaylistLabel(name)) continue;

        var trackTotal = 0;
        var fullText = el.textContent ? String(el.textContent) : '';
        var songsMatch = fullText.match(/(\d[\d,]*)\s+(?:songs?|tracks?)/i);
        if (songsMatch && songsMatch[1]) {
          trackTotal = parseInt(songsMatch[1].replace(/,/g, ''), 10) || 0;
        }

        if (id || name.toLowerCase() === 'liked songs') {
          var uri = id ? 'spotify:playlist:' + id : '';
          if (addPlaylistCandidate({ id: id, name: name, uri: uri, tracks: { total: trackTotal } })) {
            changed = true;
          }
        }
      }
    } catch (_) {}

    if (changed || (forcePost && Array.isArray(window.__soulstreamPlaylists) && window.__soulstreamPlaylists.length > 0)) {
      postMessagePayload();
    }
    return changed;
  }

  window.__soulstreamCollectDomPlaylists = collectDomPlaylists;

  function checkAuthValue(val) {
    if (typeof val === 'string' && /^Bearer\s+/i.test(val)) {
      postToken(val, null, window.__soulstreamClientToken);
    }
  }

  function checkHeaders(h) {
    if (!h) return;
    try {
      var authVal = null;
      var ctVal = null;
      if (typeof Headers !== 'undefined' && h instanceof Headers) {
        authVal = h.get('authorization') || h.get('Authorization');
        ctVal = h.get('client-token') || h.get('Client-Token');
      } else if (Array.isArray(h)) {
        for (var i = 0; i < h.length; i++) {
          if (!h[i]) continue;
          var key = String(h[i][0]).toLowerCase();
          if (key === 'authorization') {
            authVal = h[i][1];
          } else if (key === 'client-token') {
            ctVal = h[i][1];
          }
        }
      } else if (typeof h === 'object') {
        var keys = Object.keys(h);
        for (var j = 0; j < keys.length; j++) {
          var k = keys[j].toLowerCase();
          if (k === 'authorization') {
            authVal = h[keys[j]];
          } else if (k === 'client-token') {
            ctVal = h[keys[j]];
          }
        }
      }
      if (ctVal) {
        saveClientToken(ctVal);
      }
      if (authVal) {
        checkAuthValue(authVal);
      }
    } catch (_) {}
  }

  function checkSessionElement() {
    try {
      var el = document.getElementById('session');
      if (el && el.textContent) {
        var data = JSON.parse(el.textContent);
        if (data && data.isAnonymous === false && data.accessToken) {
          postToken(
            data.accessToken,
            data.accessTokenExpirationTimestampMs,
            window.__soulstreamClientToken
          );
        }
      }
    } catch (_) {}
  }

  if (!window.__soulstreamHooked) {
    window.__soulstreamHooked = true;

    if (typeof window.fetch === 'function') {
      var origFetch = window.fetch;
      window.fetch = function(input, init) {
        try {
          if (typeof Request !== 'undefined' && input instanceof Request) {
            checkHeaders(input.headers);
          }
          if (init && init.headers) {
            checkHeaders(init.headers);
          }
        } catch (_) {}

        var reqUrl = '';
        try {
          reqUrl = typeof input === 'string'
              ? input
              : (input && input.url ? String(input.url) : '');
        } catch (_) {}

        var promise = origFetch.apply(this, arguments);
        if (
          reqUrl.indexOf('/api/token') !== -1 ||
          reqUrl.indexOf('/get_access_token') !== -1 ||
          reqUrl.indexOf('api-partner.spotify.com') !== -1 ||
          reqUrl.indexOf('open.spotify.com') !== -1
        ) {
          promise.then(function(response) {
            try {
              if (response && response.clone) {
                response.clone().json().then(function(data) {
                  if (data && data.isAnonymous === false && data.accessToken) {
                    postToken(
                      data.accessToken,
                      data.accessTokenExpirationTimestampMs,
                      window.__soulstreamClientToken
                    );
                  }
                  extractProfileAndPlaylists(data);
                }).catch(function() {});
              }
            } catch (_) {}
          }).catch(function() {});
        }
        return promise;
      };
    }

    if (typeof XMLHttpRequest !== 'undefined' && XMLHttpRequest.prototype) {
      var origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
      XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
        try {
          var lower = name ? String(name).toLowerCase() : '';
          if (lower === 'client-token') {
            saveClientToken(value);
          } else if (lower === 'authorization') {
            checkAuthValue(value);
          }
        } catch (_) {}
        return origSetHeader.apply(this, arguments);
      };
    }
  }

  if (!window.__soulstreamDomInterval && window.location.hostname === 'open.spotify.com') {
    window.__soulstreamDomInterval = setInterval(function() {
      collectDomPlaylists(false);
    }, 600);
  }

  checkSessionElement();
  collectDomPlaylists(false);
})();
''';

  late final WebViewController _controller;
  Timer? _finishTimer;
  bool _loading = true;
  bool _done = false;
  bool _tokenCaptured = false;
  bool _profileCaptured = false;
  bool _playlistsCaptured = false;
  bool _onOpenSpotify = false;
  bool _onAccountsSpotify = false;
  bool _switchedToDesktop = false;

  @override
  void initState() {
    super.initState();
    final startUri = Uri.parse(widget.initialUrl ?? _defaultLoginUrl);
    final startHost = startUri.host.toLowerCase();
    _onOpenSpotify = startHost == 'open.spotify.com';
    _onAccountsSpotify = startHost == 'accounts.spotify.com';
    _switchedToDesktop = _onOpenSpotify;

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(_switchedToDesktop ? _desktopUa : _mobileUa)
      ..addJavaScriptChannel(
        'SoulStreamSpotify',
        onMessageReceived: _handleTokenMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (_isOpenSpotifyHost(request.url) && !_switchedToDesktop) {
              _switchToDesktopAndReload();
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageStarted: (url) async {
            if (mounted) {
              setState(() => _loading = true);
            }
            await _handleUrlIfOpenSpotify(url);
          },
          onPageFinished: (url) async {
            if (mounted) {
              setState(() => _loading = false);
            }
            await _handleUrlIfOpenSpotify(url);
          },
          onUrlChange: (change) async {
            final url = change.url;
            if (url != null) {
              await _handleUrlIfOpenSpotify(url);
            }
          },
        ),
      )
      ..loadRequest(startUri);
  }

  @override
  void dispose() {
    _finishTimer?.cancel();
    super.dispose();
  }

  Future<void> _flushDomPlaylists() async {
    try {
      await _controller.runJavaScript(
        'if (window.__soulstreamCollectDomPlaylists) { window.__soulstreamCollectDomPlaylists(true); }',
      );
    } catch (_) {}
  }

  Future<void> _flushAndComplete() async {
    if (_done) {
      return;
    }
    await _flushDomPlaylists();
    await Future<void>.delayed(const Duration(milliseconds: 250));
    _completeSignIn();
  }

  void _completeSignIn() {
    if (_done) {
      return;
    }
    _done = true;
    _finishTimer?.cancel();
    if (mounted) {
      Navigator.pop(context, true);
    }
  }

  Future<void> _handleTokenMessage(JavaScriptMessage message) async {
    if (_done) {
      return;
    }
    try {
      final decoded = jsonDecode(message.message);
      if (decoded is! Map<String, dynamic>) {
        return;
      }

      final profileName = (decoded['profileName'] as String?)?.trim();
      final hasProfile = profileName != null && profileName.isNotEmpty;
      if (hasProfile) {
        _profileCaptured = true;
        await SpotifyCookieService.saveCapturedProfile(profileName);
      }

      final rawPlaylists = decoded['playlists'];
      if (rawPlaylists is List) {
        final playlists = rawPlaylists
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        if (playlists.isNotEmpty) {
          _playlistsCaptured = true;
          await SpotifyCookieService.saveCapturedPlaylists(playlists);
        }
      }

      final token = (decoded['token'] as String?)?.trim() ?? '';
      if (token.length > 20) {
        final rawExpiry = decoded['expiry'];
        final int? expiryMs = rawExpiry is int
            ? rawExpiry
            : (rawExpiry is num ? rawExpiry.toInt() : null);
        final clientToken = (decoded['clientToken'] as String?)?.trim();

        if (!_tokenCaptured) {
          _tokenCaptured = true;
          await SpotifyCookieService.extractFromWebView(clearToken: false);
          await SpotifyCookieService.saveAccessToken(
            token,
            expiryMs: expiryMs,
            clientToken: clientToken,
          );
          _finishTimer?.cancel();
          _finishTimer = Timer(
            const Duration(milliseconds: 3500),
            () {
              unawaited(_flushAndComplete());
            },
          );
        }
      }

      if (_tokenCaptured && _profileCaptured && _playlistsCaptured) {
        _completeSignIn();
      }
    } catch (_) {}
  }

  bool _isOpenSpotifyHost(String url) {
    final uri = Uri.tryParse(url);
    return uri?.host.toLowerCase() == 'open.spotify.com';
  }

  bool _isAccountsSpotifyHost(String url) {
    final uri = Uri.tryParse(url);
    return uri?.host.toLowerCase() == 'accounts.spotify.com';
  }

  Future<void> _switchToDesktopAndReload() async {
    if (_switchedToDesktop || _done) {
      return;
    }
    _switchedToDesktop = true;
    if (mounted) {
      setState(() {
        _onOpenSpotify = true;
        _onAccountsSpotify = false;
      });
    }
    await _controller.setUserAgent(_desktopUa);
    await _controller.loadRequest(Uri.parse('https://open.spotify.com/'));
  }

  Future<void> _handleUrlIfOpenSpotify(String url) async {
    if (_done) {
      return;
    }
    final isOpen = _isOpenSpotifyHost(url);
    final isAccounts = _isAccountsSpotifyHost(url);
    if (isOpen && !_switchedToDesktop) {
      await _switchToDesktopAndReload();
      return;
    }
    if ((isOpen != _onOpenSpotify || isAccounts != _onAccountsSpotify) &&
        mounted) {
      setState(() {
        _onOpenSpotify = isOpen;
        _onAccountsSpotify = isAccounts;
      });
    }
    if (isOpen && _switchedToDesktop) {
      await _injectInterceptor();
    }
  }

  Future<void> _injectInterceptor() async {
    try {
      await _controller.runJavaScript(_interceptorJs);
    } catch (_) {}
  }

  Future<void> _onDonePressed() async {
    if (_done) {
      return;
    }
    if (_onOpenSpotify) {
      await _injectInterceptor();
      await _flushDomPlaylists();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    await SpotifyCookieService.extractFromWebView(clearToken: false);
    final token = await SpotifyCookieService.getValidAccessToken();
    if (!mounted) {
      return;
    }
    if (_done) {
      return;
    }
    if (token != null && token.isNotEmpty) {
      _completeSignIn();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Waiting for Spotify Web Player session… wait a moment on open.spotify.com.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      appBar: AppBar(
        backgroundColor: const Color(0xFF000000),
        title: const Text('Sign in to Spotify'),
        actions: [
          TextButton(
            onPressed: _onDonePressed,
            child: const Text('Done'),
          ),
        ],
        bottom: _loading
            ? const PreferredSize(
                preferredSize: Size.fromHeight(3),
                child: LinearProgressIndicator(minHeight: 3),
              )
            : null,
      ),
      body: Column(
        children: [
          if (!_onOpenSpotify && _onAccountsSpotify && !_done)
            Container(
              width: double.infinity,
              color: const Color(0xFF161616),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: const Text(
                'Sign in with Spotify email or phone (Google sign-in is blocked in embedded browsers).',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
          if (_onOpenSpotify && !_done)
            Container(
              width: double.infinity,
              color: const Color(0xFF161616),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: const Row(
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 10),
                  Text(
                    'Capturing Spotify session…',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ),
            ),
          Expanded(
            child: WebViewWidget(controller: _controller),
          ),
        ],
      ),
    );
  }
}
