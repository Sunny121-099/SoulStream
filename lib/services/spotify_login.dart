import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// A fresh, single-use Spotify OAuth authorization-code transaction.
class SpotifyLogin {
  SpotifyLogin() : verifier = _nonce(), state = _nonce();

  static const callbackPath = '/spotify/callback';
  static const registeredRedirect = 'http://127.0.0.1$callbackPath';
  static const androidReturnUrl = 'soulstream://spotify-return';

  final String verifier;
  final String state;

  static String _nonce() {
    final random = Random.secure();
    return _encode(List.generate(32, (_) => random.nextInt(256)));
  }

  static String _encode(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static Uri callbackUri(int port) =>
      Uri(scheme: 'http', host: '127.0.0.1', port: port, path: callbackPath);

  Uri authorizeUri(String clientId, Uri redirect) =>
      Uri.https('accounts.spotify.com', '/authorize', {
        'client_id': clientId,
        'response_type': 'code',
        'redirect_uri': redirect.toString(),
        'scope': 'user-top-read',
        'code_challenge_method': 'S256',
        'code_challenge': _encode(sha256.convert(ascii.encode(verifier)).bytes),
        'state': state,
      });

  bool matchesCallback(Uri uri) {
    final states = uri.queryParametersAll['state'];
    final codes = uri.queryParametersAll['code'];
    final errors = uri.queryParametersAll['error'];
    if (uri.path != callbackPath ||
        states?.length != 1 ||
        states!.single != state) {
      return false;
    }
    return (codes?.length == 1 && codes!.single.isNotEmpty && errors == null) ||
        (errors?.length == 1 && errors!.single.isNotEmpty && codes == null);
  }

  /// Never include authorization codes, tokens, or request data in this page.
  static String returnPage({required bool accepted, required bool android}) =>
      '''
<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Spotify · SoulStream</title>
<style>
body { font: 18px system-ui, sans-serif; max-width: 32rem; margin: 15vh auto; padding: 0 1.25rem; }
a { display: inline-block; padding: .75rem 1.25rem; background: #14823e; color: white; border-radius: 2rem; }
</style>
<h1>${accepted ? 'Spotify sign-in complete' : 'Spotify sign-in not completed'}</h1>
<p>Return to SoulStream to continue.</p>
${android ? '<p><a href="$androidReturnUrl">Return to SoulStream</a></p>' : ''}
<p>You can also close this browser tab and switch back to SoulStream.</p>
</html>
''';
}
