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
  static const String _desktopUserAgent =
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

  function extractProfileAndPlaylists(data, reqUrl) {
    if (!data || typeof data !== 'object') return;
    var changed = false;

    try {
      // Promote a name only from the explicit current-account shape on
      // Spotify's own profile response, never an arbitrary playlist/user item.
      var endpoint = new URL(reqUrl || '', location.href);
      var profileName = null;
      if (endpoint.protocol === 'https:' &&
          endpoint.hostname === 'api-partner.spotify.com') {
        profileName =
          (data.data && data.data.me && data.data.me.profile && data.data.me.profile.name) ||
          (data.me && data.me.profile && data.me.profile.name) || null;
      } else if (endpoint.protocol === 'https:' &&
          endpoint.hostname === 'api.spotify.com' && endpoint.pathname === '/v1/me') {
        profileName = data.display_name || null;
      }
      if (typeof profileName === 'string' && profileName.trim().length > 0) {
        var trimmed = profileName.trim();
        if (window.__soulstreamProfileName !== trimmed) {
          window.__soulstreamProfileName = trimmed;
          changed = true;
        }
      }
    } catch (_) {}

    try {
      var rawItems = [];
      if (data.data && data.data.me && data.data.me.libraryV3 && Array.isArray(data.data.me.libraryV3.items)) {
        rawItems = data.data.me.libraryV3.items;
      } else if (Array.isArray(data.items)) {
        rawItems = data.items;
      }

      if (rawItems.length > 0) {
        var found = Array.isArray(window.__soulstreamPlaylists) ? window.__soulstreamPlaylists.slice() : [];
        var seen = {};
        for (var s = 0; s < found.length; s++) {
          if (found[s] && found[s].uri) seen[found[s].uri] = true;
        }

        for (var i = 0; i < rawItems.length; i++) {
          var entry = rawItems[i];
          if (!entry || typeof entry !== 'object') continue;
          var itemData = (entry.item && entry.item.data) || (entry.itemV2 && entry.itemV2.data) || entry;
          var uri = (itemData && itemData.uri) || entry.uri || '';
          if (typeof uri === 'string' && uri.indexOf('spotify:playlist:') === 0 && !seen[uri]) {
            var name = (itemData && itemData.name) || entry.name || '';
            if (typeof name === 'string' && name.trim().length > 0) {
              var id = uri.replace('spotify:playlist:', '');
              var imageUrl = '';
              try {
                if (itemData.images && Array.isArray(itemData.images.items) && itemData.images.items[0] && Array.isArray(itemData.images.items[0].sources) && itemData.images.items[0].sources[0]) {
                  imageUrl = itemData.images.items[0].sources[0].url || '';
                } else if (Array.isArray(itemData.images) && itemData.images[0] && itemData.images[0].url) {
                  imageUrl = itemData.images[0].url || '';
                }
              } catch (_) {}
              found.push({
                id: id,
                uri: uri,
                name: name.trim(),
                images: imageUrl ? [{ url: imageUrl }] : []
              });
              seen[uri] = true;
              changed = true;
            }
          }
        }

        if (changed && found.length > 0) {
          window.__soulstreamPlaylists = found;
        }
      }
    } catch (_) {}

    if (changed) {
      postMessagePayload();
    }
  }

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
          reqUrl.indexOf('https://api.spotify.com/v1/me') !== -1 ||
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
                  extractProfileAndPlaylists(data, reqUrl);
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

  checkSessionElement();
})();
''';

  late final WebViewController _controller;
  Timer? _finishTimer;
  bool _loading = true;
  bool _done = false;
  bool _tokenCaptured = false;
  bool _onOpenSpotify = false;
  Future<void> _captureQueue = Future.value();

  @override
  void initState() {
    super.initState();
    final startUri = Uri.parse(widget.initialUrl ?? _defaultLoginUrl);
    _onOpenSpotify = startUri.host.toLowerCase() == 'open.spotify.com';

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(_desktopUserAgent)
      ..addJavaScriptChannel(
        'SoulStreamSpotify',
        onMessageReceived: _handleTokenMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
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

  Future<void> _handleTokenMessage(JavaScriptMessage message) {
    // Cookie, bearer and user-profile messages can arrive simultaneously.
    // Serialize their persistence so the profile is never attached to a
    // different or only partially stored session.
    final next = _captureQueue.then((_) => _captureTokenMessage(message));
    _captureQueue = next;
    return next;
  }

  Future<void> _captureTokenMessage(JavaScriptMessage message) async {
    if (_done || !_onOpenSpotify) {
      return;
    }
    try {
      final decoded = jsonDecode(message.message);
      if (decoded is! Map<String, dynamic>) {
        return;
      }

      final profileName = (decoded['profileName'] as String?)?.trim();
      final hasProfile = profileName != null && profileName.isNotEmpty;
      final rawPlaylists = decoded['playlists'];
      if (rawPlaylists is List) {
        final playlists = rawPlaylists
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        if (playlists.isNotEmpty) {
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
          final capturedCookie = await SpotifyCookieService.extractFromWebView(clearToken: false);
          await SpotifyCookieService.saveAccessToken(
            token,
            expiryMs: expiryMs,
            clientToken: clientToken,
            capturedCookie: capturedCookie,
          );
          _finishTimer?.cancel();
          _finishTimer = Timer(
            const Duration(milliseconds: 1500),
            _completeSignIn,
          );
        }
      }

      if (hasProfile && token.isNotEmpty && _onOpenSpotify && !_done) {
        final cookie = await SpotifyCookieService.extractFromWebView(clearToken: false);
        if (!_onOpenSpotify || _done) return;
        final verified = await SpotifyCookieService.saveCapturedProfile(profileName,
          capturedCookie: cookie, capturedToken: token);
        if (_tokenCaptured && verified) _completeSignIn();
      }
    } catch (_) {}
  }

  bool _isOpenSpotifyHost(String url) {
    final uri = Uri.tryParse(url);
    return uri?.host.toLowerCase() == 'open.spotify.com';
  }

  Future<void> _handleUrlIfOpenSpotify(String url) async {
    if (_done) {
      return;
    }
    final isOpen = _isOpenSpotifyHost(url);
    if (isOpen != _onOpenSpotify && mounted) {
      setState(() => _onOpenSpotify = isOpen);
    }
    if (isOpen) {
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
