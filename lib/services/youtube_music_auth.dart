import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<Map<String, String>> youtubeMusicCatalogHeaders() async {
  final auth = YouTubeMusicAuth();
  await auth.ensureLoaded();
  return auth.authHeaders();
}

/// Manages the user's in-app YouTube Music web session cookies and SAPISIDHASH auth.
class YouTubeMusicAuth extends ChangeNotifier {
  static final YouTubeMusicAuth _instance = YouTubeMusicAuth._internal();
  factory YouTubeMusicAuth() => _instance;

  YouTubeMusicAuth._internal();

  static const _cookieKey = 'ytm_auth_cookie';
  static const _accountKey = 'ytm_account_name';
  static const _historySyncKey = 'ytm_history_sync_session_v1';
  static const _givenNameKey = 'ytm_given_name';
  static const _channel = MethodChannel('com.soulstream.app/local_audio');

  String _cookie = '';
  String _accountName = '';
  String _givenName = '';
  int _sessionChange = 0;
  int _historyConsentRevision = 0;
  String _historySession = '';
  String _historyConsent = '';
  Future<void>? _loadFuture;

  bool get isSignedIn => extractSapisid(_cookie) != null;
  String get accountName => _accountName;
  String get cookie => _cookie;
  int get sessionRevision => _sessionChange;
  int get historyConsentRevision => _historyConsentRevision;
  bool get historySyncEnabled => isSignedIn &&
      _historySession.isNotEmpty && _historyConsent == _historySession;

  static String _historySessionFor(String cookie) =>
      extractSapisid(cookie) == null ? '' :
          sha256.convert(utf8.encode('soulstream-history-consent-v1:$cookie')).toString();

  Future<void> setHistorySyncEnabled(bool enabled) async {
    if (enabled && !isSignedIn) return;
    final revision = _sessionChange;
    final consentRevision = ++_historyConsentRevision;
    final session = _historySession;
    if (!enabled) {
      _historyConsent = '';
      notifyListeners();
    }
    final prefs = await SharedPreferences.getInstance();
    if (revision != _sessionChange ||
        consentRevision != _historyConsentRevision) return;
    final saved = enabled
        ? await prefs.setString(_historySyncKey, session)
        : await prefs.remove(_historySyncKey);
    if (!saved) throw StateError('Could not save history sync preference.');
    if (revision != _sessionChange ||
        consentRevision != _historyConsentRevision) return;
    _historyConsent = enabled ? session : '';
    notifyListeners();
  }

  Future<String> scopedPlaybackCookies(String host) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return '';
    return (await _channel.invokeMethod<String>(
      'getYouTubePlaybackCookies', {'host': host},
    )) ?? '';
  }

  String get listenerName {
    if (!isSignedIn) return 'you';
    return safeFirstName(_givenName) ?? safeFirstName(_accountName) ?? 'you';
  }

  static String? safeFirstName(String name) {
    final value = name.trim();
    if (value.isEmpty || value.contains('@') || value.contains(',') ||
        RegExp(r'^(?:account|profile|avatar|google account|user photo|sign in|spotify account|unknown|null|undefined)\b',
            caseSensitive: false).hasMatch(value)) {
      return null;
    }
    final first = value.split(RegExp(r'\s+')).first;
    return RegExp(r"^\p{L}[\p{L}\p{M}\u200c\u200d'’.-]*$", unicode: true).hasMatch(first)
        ? first : null;
  }

  Future<void> ensureLoaded() => _loadFuture ??= _load();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_sessionChange != 0) return;
      _givenName = prefs.getString(_givenNameKey) ?? '';
      _cookie = (prefs.getString(_cookieKey) ?? '').trim();
      _accountName = (prefs.getString(_accountKey) ?? '').trim();
      _historySession = _historySessionFor(_cookie);
      _historyConsent = prefs.getString(_historySyncKey) ?? '';
      notifyListeners();
    } catch (_) {}
  }

  Future<void> saveSession({
    required String cookie,
    String accountName = '',
    String givenName = '',
  }) async {
    final change = ++_sessionChange;
    final sameSession = _historySessionFor(cookie.trim()) == _historySession && _historySession.isNotEmpty;
    final oldGivenName = _givenName;
    final oldAccountName = _accountName;
    _givenName = safeFirstName(givenName) ?? (sameSession ? oldGivenName : '');
    _cookie = cookie.trim();
    _historySession = _historySessionFor(_cookie);
    _accountName = safeFirstName(accountName) != null ? accountName.trim() : (sameSession ? oldAccountName : '');
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (change != _sessionChange) return;
      await prefs.setString(_cookieKey, _cookie);
      if (change != _sessionChange) return;
      if (_givenName.isEmpty) {
        await prefs.remove(_givenNameKey);
      } else {
        await prefs.setString(_givenNameKey, _givenName);
      }
      if (change != _sessionChange) return;
      if (_accountName.isNotEmpty) {
        await prefs.setString(_accountKey, _accountName);
      } else {
        await prefs.remove(_accountKey);
      }
    } catch (_) {}
  }

  Future<void> signOut() async {
    final change = ++_sessionChange;
    _givenName = '';
    _cookie = '';
    _accountName = '';
    _historySession = '';
    _historyConsent = '';
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (change != _sessionChange) return;
      await Future.wait([
        prefs.remove(_cookieKey),
        prefs.remove(_accountKey),
        prefs.remove(_givenNameKey),
        prefs.remove(_historySyncKey),
      ]);
    } catch (_) {}
  }

  /// Reads all cookies (including HttpOnly) for music.youtube.com from Android WebView.
  Future<String> readAndroidWebViewCookies() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return '';
    try {
      final raw = await _channel.invokeMethod<String>('getYouTubeMusicCookies');
      return (raw ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  /// Extracts SAPISID or __Secure-3PAPISID from a raw Cookie header string.
  static String? extractSapisid(String cookieHeader) {
    if (cookieHeader.trim().isEmpty) return null;
    String? fallback;
    for (final part in cookieHeader.split(';')) {
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final name = part.substring(0, idx).trim();
      final value = part.substring(idx + 1).trim();
      if (value.isEmpty) continue;
      if (name == 'SAPISID') return value;
      if (name == '__Secure-3PAPISID') fallback = value;
    }
    return fallback;
  }

  /// Builds the `SAPISIDHASH <timestamp>_<sha1>` Authorization header for youtubei.
  static String buildSapisidHashHeader({
    required String sapisid,
    String origin = 'https://music.youtube.com',
    int? timestampSeconds,
  }) {
    final ts = timestampSeconds ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000);
    final digest = sha1.convert(utf8.encode('$ts $sapisid $origin')).toString();
    return 'SAPISIDHASH ${ts}_$digest';
  }

  Map<String, String> authHeaders({String origin = 'https://music.youtube.com'}) {
    final sapisid = extractSapisid(_cookie);
    if (sapisid == null) return const {};
    return {
      'Cookie': _cookie,
      'Authorization': buildSapisidHashHeader(sapisid: sapisid, origin: origin),
      'X-Origin': origin,
      'X-Goog-AuthUser': '0',
    };
  }
}
