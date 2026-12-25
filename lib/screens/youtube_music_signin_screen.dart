import 'dart:convert';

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
        var givenName = '';
        // The authenticated cookie can arrive before the account header
        // finishes rendering. Give its own profile menu a short chance to load.
        for (var attempt = 0; attempt < 12 && mounted; attempt++) {
          try {
            final profile = await _controller.runJavaScriptReturningResult(r"""
              (() => {
                if (location.hostname !== 'music.youtube.com') return '{}';
                const avatar = document.querySelector(
                  'ytmusic-nav-bar #avatar-btn, ytmusic-nav-bar ytmusic-settings-button-renderer, ytmusic-nav-bar #avatar');
                const header = document.querySelector(
                  'ytmusic-active-account-header-renderer, yt-active-account-header-renderer, ytmusic-account-header-renderer');
                const given = avatar?.getAttribute('data-given-name') ||
                  header?.querySelector('[itemprop="givenName"]')?.textContent || '';
                const display = header?.querySelector('#account-name, [itemprop="name"]')?.textContent || '';
                return JSON.stringify({given, display});
              })()
            """);
            final raw = jsonDecode(profile.toString());
            final names = raw is String ? jsonDecode(raw) : raw;
            if (names is Map) {
              accountName = names['display']?.toString().trim() ?? '';
              givenName = names['given']?.toString().trim() ?? '';
              if (YouTubeMusicAuth.safeFirstName(givenName) != null ||
                  YouTubeMusicAuth.safeFirstName(accountName) != null) break;
            }
            if (attempt == 2) {
              await _controller.runJavaScript(r"""
                (() => {
                  if (location.hostname === 'music.youtube.com' &&
                      !document.querySelector('ytmusic-active-account-header-renderer, yt-active-account-header-renderer, ytmusic-account-header-renderer')) {
                    document.querySelector('ytmusic-nav-bar #avatar-btn')?.click();
                  }
                })()
              """);
            }
          } catch (_) {}
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        if (!mounted) return;
        // Avoid binding a profile observed before/after a WebView account
        // switch to the wrong cookie. Missing metadata is recovered later
        // from the currently authenticated account, without opening login.
        final fresh = await auth.readAndroidWebViewCookies();
        if (!mounted) return;
        if (YouTubeMusicAuth.extractSapisid(fresh) != null &&
            YouTubeMusicAuth.extractSapisid(fresh) != YouTubeMusicAuth.extractSapisid(cookie)) {
          cookie = fresh;
          accountName = '';
          givenName = '';
        }
        await auth.saveSession(cookie: cookie, accountName: accountName, givenName: givenName);
        if (mounted && !auth.likedSongsImportEnabled) {
          final consentRevision = auth.sessionRevision;
          final allow = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('Sync your liked songs?'),
              content: const Text('Show your YouTube Music likes in SoulStream automatically when you sign in. Device favorites stay separate. You can turn this off in Account settings.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialogContext, false),
                    child: const Text('Not now')),
                FilledButton(onPressed: () => Navigator.pop(dialogContext, true),
                    child: const Text('Sync liked songs')),
              ],
            ),
          );
          if (allow == true && mounted && auth.sessionRevision == consentRevision) {
            try {
              await auth.setLikedSongsImportEnabled(true);
            } catch (_) {
              // Signing in still succeeds; the account settings can retry consent.
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Could not save liked songs permission.')),
              );
            }
          }
        }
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
