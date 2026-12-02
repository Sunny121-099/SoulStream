import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/youtube_music_auth.dart';

/// In-app WebView sign-in to YouTube Music (captures session cookies locally).
class YouTubeMusicSignInScreen extends StatefulWidget {
  const YouTubeMusicSignInScreen({super.key});

  @override
  State<YouTubeMusicSignInScreen> createState() =>
      _YouTubeMusicSignInScreenState();
}

class _YouTubeMusicSignInScreenState extends State<YouTubeMusicSignInScreen> {
  static final _signInUri = Uri.https('accounts.google.com', '/ServiceLogin', {
    'service': 'youtube',
    'uilel': '3',
    'passive': 'true',
    'continue': 'https://music.youtube.com/',
  });

  late final WebViewController _controller;
  bool _loading = true;
  bool _completing = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) {
              setState(() {
                _loading = true;
                _statusMessage = null;
              });
            }
          },
          onPageFinished: (url) async {
            if (mounted) setState(() => _loading = false);
            final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
            if (host == 'music.youtube.com') {
              await _tryCaptureSession(showFailure: false);
            }
          },
        ),
      )
      ..loadRequest(_signInUri);
  }

  Future<void> _tryCaptureSession({required bool showFailure}) async {
    if (_completing) return;
    _completing = true;
    try {
      final auth = YouTubeMusicAuth();
      var cookie = await auth.readAndroidWebViewCookies();
      if (YouTubeMusicAuth.extractSapisid(cookie) == null) {
        try {
          final jsCookie = await _controller
              .runJavaScriptReturningResult('document.cookie');
          final normalized = jsCookie.toString().replaceAll('"', '').trim();
          if (YouTubeMusicAuth.extractSapisid(normalized) != null) {
            cookie = normalized;
          }
        } catch (_) {}
      }

      if (YouTubeMusicAuth.extractSapisid(cookie) != null) {
        var accountName = '';
        try {
          final rawName = await _controller.runJavaScriptReturningResult(
            'document.querySelector("img#img")?.alt || ""',
          );
          accountName = rawName.toString().replaceAll('"', '').trim();
          if (accountName == 'null' || accountName == 'undefined') {
            accountName = '';
          }
        } catch (_) {}

        await auth.saveSession(cookie: cookie, accountName: accountName);
        if (mounted) Navigator.of(context).pop(true);
        return;
      }

      if (showFailure && mounted) {
        setState(() {
          _statusMessage =
              'Finish signing in to Google/YouTube Music first, then tap Done.';
        });
      }
    } finally {
      _completing = false;
    }
  }

  Future<void> _resetCookies() async {
    await WebViewCookieManager().clearCookies();
    if (!mounted) return;
    setState(() {
      _statusMessage = null;
      _loading = true;
    });
    await _controller.loadRequest(_signInUri);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sign in to YouTube Music'),
        actions: [
          IconButton(
            tooltip: 'Reset session',
            icon: const Icon(Icons.refresh),
            onPressed: _resetCookies,
          ),
          TextButton(
            onPressed: () => _tryCaptureSession(showFailure: true),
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
          if (_statusMessage != null)
            MaterialBanner(
              content: Text(_statusMessage!),
              actions: [
                TextButton(
                  onPressed: () => setState(() => _statusMessage = null),
                  child: const Text('Dismiss'),
                ),
              ],
            ),
          Expanded(child: WebViewWidget(controller: _controller)),
        ],
      ),
    );
  }
}
