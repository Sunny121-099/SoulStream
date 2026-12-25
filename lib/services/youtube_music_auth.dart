import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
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
  static const _likedSongsImportKey = 'ytm_liked_songs_import_session_v1';
  static const _givenNameKey = 'ytm_given_name';
  static const _channel = MethodChannel('com.soulstream.app/local_audio');

  String _cookie = '';
  String _accountName = '';
  String _givenName = '';
  int _sessionChange = 0;
  int _historyConsentRevision = 0;
  String _historySession = '';
  String _historyConsent = '';
  String _likedSongsConsent = '';
  int _likedSongsConsentChange = 0;
  Future<void>? _loadFuture;
  Future<String?>? _profileLookup;
  int _profileLookupRevision = -1;
  DateTime? _profileAttemptAt;

  bool get isSignedIn => extractSapisid(_cookie) != null;
  String get accountName => _accountName;
  String get cookie => _cookie;
  int get sessionRevision => _sessionChange;
  int get historyConsentRevision => _historyConsentRevision;
  bool get historySyncEnabled => isSignedIn &&
      _historySession.isNotEmpty && _historyConsent == _historySession;

  /// Read-only account library permission; separate from listening history sync.
  /// The stored marker binds to the same local session, never a remote identity.
  bool get likedSongsImportEnabled => isSignedIn &&
      _historySession.isNotEmpty && _likedSongsConsent == _historySession;

  Future<void> setLikedSongsImportEnabled(bool enabled) async {
    if (enabled && !isSignedIn) return;
    final revision = _sessionChange;
    final change = ++_likedSongsConsentChange;
    final session = _historySession;
    if (!enabled) {
      _likedSongsConsent = '';
      notifyListeners();
    }
    final prefs = await SharedPreferences.getInstance();
    if (revision != _sessionChange || change != _likedSongsConsentChange) return;
    final saved = enabled
        ? await prefs.setString(_likedSongsImportKey, session)
        : await prefs.remove(_likedSongsImportKey);
    if (!saved) throw StateError('Could not save liked songs preference.');
    if (revision != _sessionChange || change != _likedSongsConsentChange) return;
    _likedSongsConsent = enabled ? session : '';
    notifyListeners();
  }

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
    if (const {'you', 'listener', 'user', 'guest', 'anonymous', 'google',
      'youtube', 'spotify', 'account', 'unknown', 'null', 'undefined',
      'profile'}.contains(first.toLowerCase())) return null;
    return RegExp(r"^\p{L}[\p{L}\p{M}\u200c\u200d'’.-]*$", unicode: true).hasMatch(first)
        ? first : null;
  }

  /// Repair an existing authenticated session whose WebView surfaced cookies
  /// before its account header rendered. This reads only the active name from
  /// the same YouTube Music web session; no new scopes, account IDs or analytics.
  Future<String?> refreshListenerName() async {
    await ensureLoaded();
    if (!isSignedIn) return null;
    final known = safeFirstName(listenerName);
    if (known != null) return known;
    final revision = _sessionChange;
    final pending = _profileLookup;
    if (_profileLookupRevision == revision && pending != null) {
      return pending;
    }
    final now = DateTime.now();
    if (_profileLookupRevision == revision && _profileAttemptAt != null &&
        now.difference(_profileAttemptAt!) < const Duration(seconds: 30)) {
      return null;
    }
    _profileLookupRevision = revision;
    _profileAttemptAt = now;
    final lookup = _readActiveProfile(revision, authHeaders());
    _profileLookup = lookup;
    try {
      return await lookup;
    } finally {
      if (identical(_profileLookup, lookup)) _profileLookup = null;
    }
  }

  static String? activeProfileFirstName(Object? response) {
    // Read only the active account header; never select an account switcher,
    // channel handle, email, artist, or other text from an unrelated renderer.
    if (response is! Map || response['actions'] is! List) return null;
    final names = <String>{};
    for (final action in response['actions'] as List) {
      if (action is! Map) continue;
      final open = action['openPopupAction'];
      final popup = open is Map ? open['popup'] : null;
      final menu = popup is Map ? popup['multiPageMenuRenderer'] : null;
      final header = menu is Map ? menu['header'] : null;
      final active = header is Map ? header['activeAccountHeaderRenderer'] : null;
      final name = active is Map ? active['accountName'] : null;
      if (name is! Map) continue;
      final runs = name['runs'];
      final raw = runs is List && runs.isNotEmpty &&
              runs.every((run) => run is Map && run['text'] is String)
          ? runs.map((run) => (run as Map)['text'] as String).join()
          : name['simpleText'];
      if (raw is String) {
        final safe = safeFirstName(raw);
        if (safe != null) names.add(safe);
      }
    }
    return names.length == 1 ? names.single : null;
  }

  Future<String?> _readActiveProfile(int revision, Map<String, String> headers) async {
    final client = http.Client();
    try {
      if (headers.isEmpty) return null;
      final date = DateTime.now();
      final day = '${date.year}${date.month.toString().padLeft(2, '0')}${date.day.toString().padLeft(2, '0')}';
      final request = http.Request('POST', Uri.https('music.youtube.com',
          '/youtubei/v1/account/account_menu', {'prettyPrint': 'false'}))
        ..followRedirects = false
        ..headers.addAll({...headers, 'Content-Type': 'application/json',
          'Accept': 'application/json', 'Origin': 'https://music.youtube.com'})
        ..body = jsonEncode({'context': {'client': {'clientName': 'WEB_REMIX',
          'clientVersion': '1.$day.01.00', 'hl': 'en', 'gl': 'IN'}}});
      final reply = await client.send(request).timeout(const Duration(seconds: 3));
      if (reply.statusCode != 200 || revision != _sessionChange || !isSignedIn) return null;
      final bytes = await reply.stream.fold<List<int>>(<int>[], (all, chunk) {
        if (all.length + chunk.length > 512 * 1024) {
          throw const FormatException('Profile response too large');
        }
        return all..addAll(chunk);
      }).timeout(const Duration(seconds: 1));
      final name = activeProfileFirstName(jsonDecode(utf8.decode(bytes)));
      if (name == null || revision != _sessionChange || !isSignedIn) return null;
      final prefs = await SharedPreferences.getInstance();
      if (revision != _sessionChange || !isSignedIn) return null;
      // Persist only the sanitized first name, without changing cookie or
      // history-sync revisions; a newer session always wins.
      await prefs.setString(_givenNameKey, name);
      if (revision != _sessionChange || !isSignedIn) return null;
      _givenName = name;
      notifyListeners();
      return name;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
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
      _likedSongsConsent = prefs.getString(_likedSongsImportKey) ?? '';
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
    if (!sameSession) {
      _likedSongsConsent = '';
      _likedSongsConsentChange++;
    }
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
      if (!sameSession) await prefs.remove(_likedSongsImportKey);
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
    _likedSongsConsent = '';
    _likedSongsConsentChange++;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (change != _sessionChange) return;
      await Future.wait([
        prefs.remove(_cookieKey),
        prefs.remove(_accountKey),
        prefs.remove(_givenNameKey),
        prefs.remove(_historySyncKey),
        prefs.remove(_likedSongsImportKey),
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
