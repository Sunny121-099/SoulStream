/// Handles the loopback response for the installed app, not the web build.
class SpotifyAndroidCallback {
  static const androidReturnUrl = 'soulstream://spotify-return';

  static bool matches(Uri uri, String path, String state) {
    final states = uri.queryParametersAll['state'];
    final codes = uri.queryParametersAll['code'];
    final errors = uri.queryParametersAll['error'];
    if (uri.path != path || states == null || states.length != 1 ||
        states.single != state) {
      return false;
    }
    return (codes != null && codes.length == 1 && codes.single.isNotEmpty &&
            errors == null) ||
        (errors != null && errors.length == 1 && errors.single.isNotEmpty &&
            codes == null);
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
