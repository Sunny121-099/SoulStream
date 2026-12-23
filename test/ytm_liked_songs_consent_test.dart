import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/youtube_music_auth.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('liked songs read permission is explicit, persisted for same session, revoked on account switch and logout', () async {
    SharedPreferences.setMockInitialValues({});
    final auth = YouTubeMusicAuth();
    await auth.ensureLoaded();
    expect(auth.likedSongsImportEnabled, isFalse);
    await auth.setLikedSongsImportEnabled(true);
    expect(auth.likedSongsImportEnabled, isFalse);
    await auth.saveSession(cookie: 'SAPISID=fixture-one', accountName: 'First');
    expect(auth.likedSongsImportEnabled, isFalse);
    await auth.setLikedSongsImportEnabled(true);
    expect(auth.likedSongsImportEnabled, isTrue);
    expect(auth.historySyncEnabled, isFalse);
    final prefs = await SharedPreferences.getInstance();
    final marker = prefs.getString('ytm_liked_songs_import_session_v1')!;
    expect(marker, isNot(contains('fixture-one')));
    await auth.saveSession(cookie: 'SAPISID=fixture-one', accountName: 'First');
    expect(auth.likedSongsImportEnabled, isTrue);
    await auth.saveSession(cookie: 'SAPISID=fixture-two', accountName: 'Second');
    expect(auth.likedSongsImportEnabled, isFalse);
    expect(prefs.containsKey('ytm_liked_songs_import_session_v1'), isFalse);
    await auth.setLikedSongsImportEnabled(true);
    expect(auth.likedSongsImportEnabled, isTrue);
    await auth.setLikedSongsImportEnabled(false);
    expect(auth.likedSongsImportEnabled, isFalse);
    await auth.setLikedSongsImportEnabled(true);
    await auth.signOut();
    expect(auth.likedSongsImportEnabled, isFalse);
    expect(prefs.containsKey('ytm_liked_songs_import_session_v1'), isFalse);
  });
}
