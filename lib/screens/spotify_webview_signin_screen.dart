import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/spotify_cookie_service.dart';

/// In-app WebView sign-in to Spotify that captures both the `sp_dc` cookie and
/// Spotify's own live `accessToken` directly from `open.spotify.com`.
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

  function postToken(raw, expiry, clientToken) {
    try {
      if (clientToken) {
        saveClientToken(clientToken);
      }
      if (!window.SoulStreamSpotify || typeof raw !== 'string') return;
      var cleaned = raw.replace(/^Bearer\s+/i, '').trim();
      if (cleaned.length > 20) {
        var payload = { token: cleaned };
        if (typeof expiry === 'number' && expiry > 0) {
          payload.expiry = expiry;
        }
        var ct = clientToken || window.__soulstreamClientToken;
        if (typeof ct === 'string' && ct.trim().length > 0) {
          payload.clientToken = ct.trim();
        }
        window.SoulStreamSpotify.postMessage(JSON.stringify(payload));
      }
    } catch (_) {}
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
          reqUrl.indexOf('/get_access_token') !== -1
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
  bool _loading = true;
  bool _done = false;
  bool _onOpenSpotify = false;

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

  Future<void> _handleTokenMessage(JavaScriptMessage message) async {
    if (_done) {
      return;
    }
    try {
      final decoded = jsonDecode(message.message);
      if (decoded is! Map<String, dynamic>) {
        return;
      }
      final token = (decoded['token'] as String?)?.trim() ?? '';
      if (token.length <= 20) {
        return;
      }
      final rawExpiry = decoded['expiry'];
      final int? expiryMs = rawExpiry is int
          ? rawExpiry
          : (rawExpiry is num ? rawExpiry.toInt() : null);
      final clientToken = (decoded['clientToken'] as String?)?.trim();

      _done = true;
      await SpotifyCookieService.extractFromWebView(clearToken: false);
      await SpotifyCookieService.saveAccessToken(
        token,
        expiryMs: expiryMs,
        clientToken: clientToken,
      );
      if (mounted) {
        Navigator.pop(context, true);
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
      _done = true;
      Navigator.pop(context, true);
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
