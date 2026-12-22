import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/song_share_link.dart';

const publicSong = Song(id:'yt_12345678901',title:'A & B? / Song',artist:'Test Artist',
    album:'',imageUrl:'',audioUrl:'https://music.youtube.com/watch?v=12345678901',
    youtubeVideoId:'12345678901',duration:Duration.zero);
const downloaded = Song(id:'yt_12345678901',title:'A & B? / Song',artist:'Test Artist',
    album:'',imageUrl:'',audioUrl:'/private/downloads/audio.mp3',duration:Duration.zero);
const ownFile = Song(id:'local-123',title:'Personal song',artist:'Test Artist',
    album:'',imageUrl:'',audioUrl:'/private/downloads/audio.mp3',duration:Duration.zero);

void main() {
  const preview = bool.fromEnvironment('SOULSTREAM_PREVIEW');
  const enabled = bool.fromEnvironment('SOULSTREAM_TRACK_LINKS_READY');
  const expectedPath = preview ? '/SoulStream/test-song/' : '/SoulStream/song/';
  test('shares branded URL including safe metadata for exact song', () {
    final link = SongShareLink.landingPage(publicSong)!;
    expect(link.scheme,'https');
    expect(link.host, SongShareLink.host);
    expect(link.path, expectedPath);
    expect(SongShareLink.outgoingPath, expectedPath);
    expect(link.queryParameters['v'],'12345678901');
    expect(link.queryParameters['title'],publicSong.title);
    expect(link.queryParameters['artist'],publicSong.artist);
    expect(SongShareLink.videoIdFromLink(link.toString()),'12345678901');
    final text = SongShareLink.shareText(publicSong,enabled:true);
    expect(text,contains(link.toString()));
    expect(text,isNot(contains('music.youtube.com')));
  });
  test('download retains exact catalog identity; local file is not exposed', () {
    final url = SongShareLink.landingPage(downloaded)!;
    expect(url.queryParameters['v'],'12345678901');
    expect(url.toString(),isNot(contains('private')));
    expect(SongShareLink.landingPage(ownFile),isNull);
    expect(SongShareLink.shareText(ownFile,enabled:true),isNot(contains('/private/')));
  });
  test('native and web allow only exact host/path/id, reject ambiguous or unsafe URI', () {
    expect(SongShareLink.videoIdFromLink('soulstream://song/?v=12345678901'),'12345678901');
    expect(SongShareLink.videoIdFromLink('https://sunny121-099.github.io/SoulStream/song/?v=12345678901'),'12345678901');
    expect(SongShareLink.videoIdFromLink('https://sunny121-099.github.io/SoulStream/test-song/?v=12345678901'),'12345678901');
    expect(SongShareLink.videoIdFromLink('https://sunny121-099.github.io:444/SoulStream/test-song/?v=12345678901'),isNull);
    for (final link in [
      'soulstream://song/?v=12345678901&v=00000000000',
      'soulstream://song/?v=12345678901%0A',
      'soulstream://account/?v=12345678901',
      'https://example.org/SoulStream/song/?v=12345678901',
      'https://sunny121-099.github.io/SoulStream/?v=12345678901',
      'https://sunny121-099.github.io/SoulStream/song/?v=https://example.org',
      'http://sunny121-099.github.io/SoulStream/song/?v=12345678901',
      'https://user@sunny121-099.github.io/SoulStream/song/?v=12345678901',
      'https://sunny121-099.github.io/SoulStream/song/?v=12345678901#bad',
    ]) { expect(SongShareLink.videoIdFromLink(link),isNull,reason:link); }
  });
  test('activation selects exact verified route or the old functional link', () {
    expect(soulStreamShareLinksReady,enabled);
    final shared = SongShareLink.shareText(publicSong);
    if (enabled) {
      expect(shared,contains('https://sunny121-099.github.io$expectedPath?v=12345678901'));
      expect(shared,isNot(contains('music.youtube.com')));
    } else {
      expect(shared,contains('music.youtube.com'));
      expect(shared,isNot(contains('sunny121-099.github.io')));
    }
    expect(SongShareLink.shareText(publicSong,enabled:false),contains('music.youtube.com'));
  });
}
