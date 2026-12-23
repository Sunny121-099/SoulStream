import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'youtube_music_auth.dart';

class SpotifyCookieService {
  static const _channel = MethodChannel('com.soulstream/spotify_cookie');
  static const _prefKey = 'spotify_sp_dc_token';
  static const _accessTokenKey = 'spotify_web_access_token';
  static const _clientTokenKey = 'spotify_web_client_token';
  static const _expiryKey = 'spotify_web_token_expiry';
  static const _profileNameKey = 'spotify_cached_profile_name';
  static const _tokenProvenanceKey = 'spotify_local_token_provenance_v1';
  static const _profileProvenanceKey = 'spotify_local_profile_provenance_v1';
  static int _sessionRevision = 0;
  static int get sessionRevision => _sessionRevision;
  static final identityChanges = ValueNotifier<int>(0);
  static void _notifyIdentity() => identityChanges.value++;

  // Local cache provenance only, never sent to any service or analytics.
  // Existing unbound legacy cache entries cannot prove their account.
  static String _provenance(String cookie, String value) =>
      sha256.convert(utf8.encode('soulstream-spotify-cache-v1:$cookie:$value')).toString();
  static bool _tokenMatches(SharedPreferences prefs, String cookie, String token) =>
      prefs.getString(_prefKey) == cookie &&
      prefs.getString(_accessTokenKey) == token &&
      prefs.getString(_tokenProvenanceKey) == _provenance(cookie, token);
  static String? _verifiedName(SharedPreferences prefs, String cookie) {
    final name = YouTubeMusicAuth.safeFirstName(prefs.getString(_profileNameKey) ?? '');
    if (name == null || prefs.getString(_profileProvenanceKey) !=
        _provenance(cookie, name)) return null;
    return name;
  }
  static Future<void> _cacheVerifiedName(SharedPreferences prefs, String cookie,
      String token, String name) async {
    final safe = YouTubeMusicAuth.safeFirstName(name);
    if (safe == null || !_tokenMatches(prefs, cookie, token)) return;
    if (_verifiedName(prefs, cookie) == safe) return;
    final revision = _sessionRevision;
    await prefs.setString(_profileNameKey, name);
    if (revision == _sessionRevision && _tokenMatches(prefs, cookie, token)) {
      await prefs.setString(_profileProvenanceKey, _provenance(cookie, safe));
      if (revision == _sessionRevision && _tokenMatches(prefs, cookie, token)) {
        _notifyIdentity();
      }
    }
  }
  static const _playlistsKey = 'spotify_cached_playlists_json';
  static String? lastError;

  /// Extracts `sp_dc` from Android WebView CookieManager after login
  static Future<String?> extractFromWebView({bool clearToken = true}) async {
    try {
      final String? spDc = await _channel.invokeMethod('getSpDcCookie');
      if (spDc != null && spDc.isNotEmpty) {
        await saveSpDc(spDc, clearToken: clearToken);
        return spDc;
      }
    } catch (_) {}
    return null;
  }

  /// Cleans and stores a manually pasted or extracted `sp_dc` value
  static Future<void> saveSpDc(
    String rawInput, {
    bool clearToken = true,
  }) async {
    final cleaned = rawInput
        .trim()
        .replaceFirst(RegExp(r'^sp_dc='), '')
        .split(';')
        .first
        .trim();

    final prefs = await SharedPreferences.getInstance();
    final changed = prefs.getString(_prefKey) != cleaned;
    if (changed) _sessionRevision++;
    await prefs.setString(_prefKey, cleaned);
    if (changed) {
      // Do not retain a previous account's display label. The current
      // WebView capture will repopulate the raw cache after cookie capture.
      await prefs.remove(_profileNameKey);
      await prefs.remove(_profileProvenanceKey);
    }
    if (clearToken || changed) {
      await prefs.remove(_tokenProvenanceKey);
      // Clear cached bearer token so next call fetches a fresh one
      await prefs.remove(_accessTokenKey);
      await prefs.remove(_clientTokenKey);
      await prefs.remove(_expiryKey);
    }
    if (changed) _notifyIdentity();
  }

  /// Saves a live Spotify Web Player Bearer token captured from the WebView.
  static Future<void> saveAccessToken(
    String token, {
    int? expiryMs,
    String? clientToken,
    String? capturedCookie,
  }) async {
    final cleaned = token
        .trim()
        .replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '')
        .trim();
    if (cleaned.isEmpty) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final expiry =
        expiryMs ?? (DateTime.now().millisecondsSinceEpoch + 55 * 60 * 1000);
    await prefs.setString(_accessTokenKey, cleaned);
    await prefs.setInt(_expiryKey, expiry);
    if (capturedCookie != null && capturedCookie.isNotEmpty &&
        prefs.getString(_prefKey) == capturedCookie) {
      await prefs.setString(_tokenProvenanceKey,
          _provenance(capturedCookie, cleaned));
    } else {
      await prefs.remove(_tokenProvenanceKey);
    }
    if (clientToken != null && clientToken.trim().isNotEmpty) {
      await prefs.setString(_clientTokenKey, clientToken.trim());
    }
    lastError = null;
  }

  /// Save the current-user profile observed by the existing Spotify WebView.
  /// Only an authenticated response bound to its current captured cookie and
  /// bearer can promote the label to the shared verified identity cache.
  static Future<bool> saveCapturedProfile(String? name,
      {String? capturedCookie, String? capturedToken}) async {
    final cleaned = name?.trim() ?? '';
    final safe = YouTubeMusicAuth.safeFirstName(cleaned);
    if (safe == null) return false;
    final prefs = await SharedPreferences.getInstance();
    if (capturedCookie != null && capturedToken != null &&
        _tokenMatches(prefs, capturedCookie, capturedToken)) {
      final revision = _sessionRevision;
      await _cacheVerifiedName(prefs, capturedCookie, capturedToken, cleaned);
      return revision == _sessionRevision &&
          _tokenMatches(prefs, capturedCookie, capturedToken) &&
          _verifiedName(prefs, capturedCookie) == safe;
    }
    if (capturedCookie != null || capturedToken != null) return false;
    // Account-page convenience only; never promote a legacy/cache-only name
    // to the identity shared with Soulmate or the Settings footer.
    final cookie = prefs.getString(_prefKey);
    if (cookie != null && _verifiedName(prefs, cookie) != null) return false;
    await prefs.setString(_profileNameKey, cleaned);
    lastError = null;
    return false;
  }

  /// Saves captured Spotify playlists from WebView or API.
  static Future<void> saveCapturedPlaylists(
    List<Map<String, dynamic>> playlists,
  ) async {
    if (playlists.isEmpty) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_playlistsKey, jsonEncode(playlists));
    lastError = null;
  }

  static Future<String?> getSavedSpDc() async {
    final prefs = await SharedPreferences.getInstance();
    final val = prefs.getString(_prefKey);
    return (val != null && val.isNotEmpty) ? val : null;
  }

  static Future<bool> hasConnectedSession() async => await getSavedSpDc() != null;

  static Future<String?> getSavedClientToken() async {
    final prefs = await SharedPreferences.getInstance();
    final val = prefs.getString(_clientTokenKey);
    return (val != null && val.isNotEmpty) ? val : null;
  }

  static Future<void> disconnect() async {
    _sessionRevision++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefKey);
    await prefs.remove(_accessTokenKey);
    await prefs.remove(_clientTokenKey);
    await prefs.remove(_expiryKey);
    await prefs.remove(_profileNameKey);
    await prefs.remove(_profileProvenanceKey);
    await prefs.remove(_tokenProvenanceKey);
    await prefs.remove(_playlistsKey);
    lastError = null;
    _notifyIdentity();
    try {
      await _channel.invokeMethod('clearSpotifyCookies');
    } catch (_) {}
  }

  /// Exchanges `sp_dc` for a valid Spotify Web Player Bearer token
  static Future<String?> getValidAccessToken({bool requireCurrentSession = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final cachedToken = prefs.getString(_accessTokenKey);
    final expiryMs = prefs.getInt(_expiryKey) ?? 0;

    final cookie = prefs.getString(_prefKey);
    if (cachedToken != null &&
        cachedToken.isNotEmpty &&
        (!requireCurrentSession || (cookie != null && cookie.isNotEmpty &&
            _tokenMatches(prefs, cookie, cachedToken))) &&
        DateTime.now().millisecondsSinceEpoch < expiryMs - 60000) {
      lastError = null;
      return cachedToken;
    }

    final revision = _sessionRevision;
    final spDc = await getSavedSpDc();
    if (spDc == null) {
      return null;
    }

    try {
      final request = http.get(
        Uri.parse(
          'https://open.spotify.com/get_access_token?reason=transport&productType=web_player',
        ),
        headers: {
          'Cookie': 'sp_dc=$spDc',
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
          'Accept': 'application/json',
        },
      );

      final response = await (requireCurrentSession
          ? request.timeout(const Duration(seconds: 2)) : request);
      if (prefs.getString(_prefKey) != spDc ||
          (requireCurrentSession && revision != _sessionRevision)) return null;
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        if (data['isAnonymous'] == false && data['accessToken'] != null) {
          final token = data['accessToken'] as String;
          final expiry = data['accessTokenExpirationTimestampMs'] as int? ??
              (DateTime.now().millisecondsSinceEpoch + 3600 * 1000);

          await prefs.setString(_accessTokenKey, token);
          await prefs.setInt(_expiryKey, expiry);
          if (prefs.getString(_prefKey) != spDc ||
              (requireCurrentSession && revision != _sessionRevision)) return null;
          await prefs.setString(_tokenProvenanceKey, _provenance(spDc, token));
          lastError = null;
          return token;
        }
      }
      lastError =
          'No Web Player token captured (HTTP ${response.statusCode}). Tap Refresh to sign in via Web Player.';
    } catch (_) {
      lastError = 'No Web Player token captured.';
    }
    return null;
  }

  /// Fetches the connected Spotify user's display name using the derived bearer token
  static Future<String?> fetchUserProfileName() async {
    final token = await getValidAccessToken();
    if (token == null) {
      return null;
    }

    final prefs = await SharedPreferences.getInstance();
    final cachedName = prefs.getString(_profileNameKey)?.trim() ?? '';
    final connectedCookie = prefs.getString(_prefKey);
    final clientToken = await getSavedClientToken();
    final headers = <String, String>{
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
    };
    if (clientToken != null) {
      headers['client-token'] = clientToken;
    }

    try {
      final res = await http.get(
        Uri.parse('https://api.spotify.com/v1/me'),
        headers: headers,
      );

      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final displayName = (json['display_name'] as String?)?.trim() ?? '';
        if (displayName.isNotEmpty) {
          if (connectedCookie != null &&
              _tokenMatches(prefs, connectedCookie, token)) {
            await _cacheVerifiedName(prefs, connectedCookie, token, displayName);
          } else if (prefs.getString(_prefKey) == connectedCookie &&
              prefs.getString(_accessTokenKey) == token) {
            await saveCapturedProfile(displayName);
          }
          return displayName;
        }
        lastError = null;
        return cachedName.isNotEmpty ? cachedName : 'Spotify account';
      }
    } catch (_) {}

    // Fall back to cached profile name (or generic connected label) when
    // api.spotify.com returns 429 or fails with a valid Web Player token.
    lastError = null;
    return cachedName.isNotEmpty ? cachedName : 'Spotify account';
  }

  /// Soulmate only needs a current-session, sanitized display name. Do not
  /// read playlists, open sign-in or reuse a previous account's legacy name.
  /// Called from a deliberate room action or the account-personalized Settings footer.
  static Future<String?> soulmateProfileName() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cookie = prefs.getString(_prefKey);
      if (cookie == null || cookie.isEmpty) return null;
      final revision = _sessionRevision;
      final cached = _verifiedName(prefs, cookie);
      if (cached != null) return cached;

      // Freshly bind legacy sessions using the existing authenticated route.
      // No re-login or new scopes. The whole fallback is bounded.
      final token = await getValidAccessToken(requireCurrentSession: true)
          .timeout(const Duration(milliseconds: 2200));
      if (token == null || revision != _sessionRevision ||
          !_tokenMatches(prefs, cookie, token)) return null;
      final clientToken = await getSavedClientToken();
      if (revision != _sessionRevision || !_tokenMatches(prefs, cookie, token)) return null;
      final res = await http.get(Uri.https('api.spotify.com', '/v1/me'),
          headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json',
            if (clientToken != null) 'client-token': clientToken})
          .timeout(const Duration(milliseconds: 1800));
      if (res.statusCode != 200 || revision != _sessionRevision ||
          !_tokenMatches(prefs, cookie, token)) return null;
      final data = jsonDecode(res.body);
      final raw = data is Map ? data['display_name'] : null;
      if (raw is! String) return null;
      final name = YouTubeMusicAuth.safeFirstName(raw);
      if (name == null) return null;
      await _cacheVerifiedName(prefs, cookie, token, raw);
      return revision == _sessionRevision && _tokenMatches(prefs, cookie, token) ? name : null;
    } catch (_) {
      return null;
    }
  }

  /// Fetch user's Spotify playlists using the derived bearer token
  static Future<List<Map<String, dynamic>>> fetchUserPlaylists() async {
    final token = await getValidAccessToken();
    if (token == null) {
      return [];
    }

    final clientToken = await getSavedClientToken();
    final headers = <String, String>{
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
    };
    if (clientToken != null) {
      headers['client-token'] = clientToken;
    }

    try {
      final res = await http.get(
        Uri.parse('https://api.spotify.com/v1/me/playlists'),
        headers: headers,
      );

      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final items = (json['items'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
        await saveCapturedPlaylists(items);
        lastError = null;
        return items;
      }
    } catch (_) {}

    // Fall back to cached playlists captured from open.spotify.com
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_playlistsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        lastError = null;
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return [];
  }
}
