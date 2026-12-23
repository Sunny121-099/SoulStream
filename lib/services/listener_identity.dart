import 'package:flutter/foundation.dart';

import 'spotify_cookie_service.dart';
import 'spotify_oauth.dart';
import 'youtube_music_auth.dart';

typedef ListenerSession = ({
  bool youtube,
  bool spotify,
  int youtubeRevision,
  int spotifyRevision,
  String webSpotifyName,
});

/// Account-personalized labels for the Settings footer and Soulmate prefill.
/// Only names from the connected account(s) are considered. No analytics,
/// login prompts, new OAuth scopes, account IDs, emails, or device labels here.
class ListenerIdentity {
  static final Listenable changes = Listenable.merge([
    YouTubeMusicAuth(),
    if (kIsWeb) spotifySessionConnected,
    if (kIsWeb) spotifyListenerName,
    if (!kIsWeb) SpotifyCookieService.identityChanges,
  ]);

  static String? accountLabel(String raw) {
    final name = YouTubeMusicAuth.safeFirstName(raw);
    return name != null && name.length <= 40 ? name : null;
  }

  static String? get immediateName {
    final auth = YouTubeMusicAuth();
    final youtube = auth.isSignedIn
        ? accountLabel(auth.listenerName) ?? accountLabel(auth.accountName)
        : null;
    return youtube ?? (kIsWeb && spotifySessionConnected.value
        ? accountLabel(spotifyListenerName.value)
        : null);
  }

  static Future<ListenerSession> snapshot() async {
    final auth = YouTubeMusicAuth();
    await auth.ensureLoaded();
    final youtubeRevision = auth.sessionRevision;
    final spotifyRevision = SpotifyCookieService.sessionRevision;
    final spotify = kIsWeb ? spotifySessionConnected.value
        : await SpotifyCookieService.hasConnectedSession();
    return (youtube: auth.isSignedIn, spotify: spotify,
      youtubeRevision: youtubeRevision, spotifyRevision: spotifyRevision,
      webSpotifyName: kIsWeb ? spotifyListenerName.value : '');
  }

  static bool stillCurrent(ListenerSession session) {
    final auth = YouTubeMusicAuth();
    return auth.sessionRevision == session.youtubeRevision &&
        auth.isSignedIn == session.youtube &&
        (kIsWeb ? spotifySessionConnected.value == session.spotify &&
            spotifyListenerName.value == session.webSpotifyName
            : SpotifyCookieService.sessionRevision == session.spotifyRevision);
  }

  static Future<String?>? _spotifyLookup;
  static int _spotifyRevision = -1;

  static Future<String?> _readSpotify(ListenerSession session) async {
    if (!session.spotify) return null;
    if (kIsWeb) return accountLabel(session.webSpotifyName);
    final pending = _spotifyLookup;
    if (_spotifyRevision == session.spotifyRevision && pending != null) {
      return pending;
    }
    final lookup = SpotifyCookieService.soulmateProfileName();
    _spotifyRevision = session.spotifyRevision;
    _spotifyLookup = lookup;
    try {
      return accountLabel(await lookup ?? '');
    } finally {
      if (identical(_spotifyLookup, lookup)) _spotifyLookup = null;
    }
  }

  static Future<String?> resolve(ListenerSession session) async {
    if (!stillCurrent(session)) return null;
    final auth = YouTubeMusicAuth();
    final youtube = session.youtube
        ? accountLabel(auth.listenerName) ?? accountLabel(auth.accountName)
        : null;
    if (youtube != null) return youtube;
    // Missing metadata on older sessions is recovered lazily, not at startup.
    // Start both bounded lookups when necessary; prefer verified YouTube
    // identity even if Spotify responds first. A known YTM name avoids Spotify I/O.
    final names = await Future.wait<String?>([
      if (session.youtube) auth.refreshListenerName() else Future<String?>.value(null),
      _readSpotify(session),
    ]);
    if (!stillCurrent(session)) return null;
    return accountLabel(names[0] ?? '') ?? accountLabel(names[1] ?? '');
  }

  static Future<({bool signedIn, String? name})> current() async {
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        final session = await snapshot();
        final name = await resolve(session);
        if (stillCurrent(session)) {
          return (signedIn: session.youtube || session.spotify, name: name);
        }
      }
      final session = await snapshot();
      return (signedIn: session.youtube || session.spotify, name: null);
    } catch (_) {
      return (signedIn: YouTubeMusicAuth().isSignedIn, name: immediateName);
    }
  }
}
