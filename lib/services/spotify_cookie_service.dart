import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class SpotifyCookieService {
  static const _channel = MethodChannel('com.soulstream/spotify_cookie');
  static const _prefKey = 'spotify_sp_dc_token';
  static const _accessTokenKey = 'spotify_web_access_token';
  static const _clientTokenKey = 'spotify_web_client_token';
  static const _expiryKey = 'spotify_web_token_expiry';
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
    await prefs.setString(_prefKey, cleaned);
    if (clearToken) {
      // Clear cached bearer token so next call fetches a fresh one
      await prefs.remove(_accessTokenKey);
      await prefs.remove(_clientTokenKey);
      await prefs.remove(_expiryKey);
    }
  }

  /// Saves a live Spotify Web Player Bearer token captured from the WebView.
  static Future<void> saveAccessToken(
    String token, {
    int? expiryMs,
    String? clientToken,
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
    if (clientToken != null && clientToken.trim().isNotEmpty) {
      await prefs.setString(_clientTokenKey, clientToken.trim());
    }
    lastError = null;
  }

  static Future<String?> getSavedSpDc() async {
    final prefs = await SharedPreferences.getInstance();
    final val = prefs.getString(_prefKey);
    return (val != null && val.isNotEmpty) ? val : null;
  }

  static Future<String?> getSavedClientToken() async {
    final prefs = await SharedPreferences.getInstance();
    final val = prefs.getString(_clientTokenKey);
    return (val != null && val.isNotEmpty) ? val : null;
  }

  static Future<void> disconnect() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefKey);
    await prefs.remove(_accessTokenKey);
    await prefs.remove(_clientTokenKey);
    await prefs.remove(_expiryKey);
    lastError = null;
    try {
      await _channel.invokeMethod('clearSpotifyCookies');
    } catch (_) {}
  }

  /// Exchanges `sp_dc` for a valid Spotify Web Player Bearer token
  static Future<String?> getValidAccessToken() async {
    final prefs = await SharedPreferences.getInstance();
    final cachedToken = prefs.getString(_accessTokenKey);
    final expiryMs = prefs.getInt(_expiryKey) ?? 0;

    if (cachedToken != null &&
        cachedToken.isNotEmpty &&
        DateTime.now().millisecondsSinceEpoch < expiryMs - 60000) {
      lastError = null;
      return cachedToken;
    }

    final spDc = await getSavedSpDc();
    if (spDc == null) {
      return null;
    }

    try {
      final response = await http.get(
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

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        if (data['isAnonymous'] == false && data['accessToken'] != null) {
          final token = data['accessToken'] as String;
          final expiry = data['accessTokenExpirationTimestampMs'] as int? ??
              (DateTime.now().millisecondsSinceEpoch + 3600 * 1000);

          await prefs.setString(_accessTokenKey, token);
          await prefs.setInt(_expiryKey, expiry);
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
        lastError = null;
        return displayName.isNotEmpty ? displayName : 'Spotify account';
      }
      lastError = 'Spotify API returned HTTP ${res.statusCode}.';
    } catch (_) {
      lastError = 'Spotify API request failed.';
    }
    return null;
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
        final items = (json['items'] as List<dynamic>? ?? []);
        lastError = null;
        return items.cast<Map<String, dynamic>>();
      }
      lastError = 'Spotify API returned HTTP ${res.statusCode}.';
    } catch (_) {
      lastError = 'Spotify API request failed.';
    }
    return [];
  }
}
