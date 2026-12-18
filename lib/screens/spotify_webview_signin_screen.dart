import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/spotify_cookie_service.dart';

/// In-app WebView sign-in to Spotify using the `sp_dc` cookie bridge.
class SpotifyWebViewSignInScreen extends StatefulWidget {
  const SpotifyWebViewSignInScreen({super.key});

  @override
  State<SpotifyWebViewSignInScreen> createState() =>
      _SpotifyWebViewSignInScreenState();
}

class _SpotifyWebViewSignInScreenState
    extends State<SpotifyWebViewSignInScreen> {
  static final Uri _loginUri = Uri.parse(
    'https://accounts.spotify.com/en/login?continue=https%3A%2F%2Fopen.spotify.com%2F',
  );
  static const String _mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  late final WebViewController _controller;
  bool _loading = true;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(_mobileUserAgent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) {
              setState(() => _loading = true);
            }
          },
          onPageFinished: (url) async {
            if (mounted) {
              setState(() => _loading = false);
            }
            await _checkUrlAndExtract(url);
          },
          onUrlChange: (change) async {
            final url = change.url;
            if (url != null) {
              await _checkUrlAndExtract(url);
            }
          },
        ),
      )
      ..loadRequest(_loginUri);
  }

  Future<void> _checkUrlAndExtract(String url) async {
    if (_done) {
      return;
    }
    final uri = Uri.tryParse(url);
    final host = uri?.host.toLowerCase() ?? '';
    final path = uri?.path.toLowerCase() ?? '';
    final isSpotifyHost = host == 'open.spotify.com' ||
        host == 'spotify.com' ||
        host.endsWith('.spotify.com');
    if (!isSpotifyHost) {
      return;
    }
    if (path.contains('/login')) {
      final existing = await SpotifyCookieService.extractFromWebView();
      if (existing != null && mounted && !_done) {
        _done = true;
        Navigator.pop(context, true);
      }
      return;
    }
    final spDc = await SpotifyCookieService.extractFromWebView();
    if (spDc != null && mounted && !_done) {
      _done = true;
      Navigator.pop(context, true);
    }
  }

  Future<void> _onDonePressed() async {
    if (_done) {
      return;
    }
    final spDc = await SpotifyCookieService.extractFromWebView();
    if (!mounted) {
      return;
    }
    if (spDc != null && !_done) {
      _done = true;
      Navigator.pop(context, true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Finish signing in to Spotify first.'),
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
      body: WebViewWidget(controller: _controller),
    );
  }
}import 'package:flutter/material.dart';
