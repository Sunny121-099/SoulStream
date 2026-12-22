import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/song_share_link.dart';

void main() {
  test('Browser input accepts only exact HTTPS YouTube hosts', () {
    const id = 'M7lc1UVf-VE';
    expect(YouTubeApiService.extractBrowserVideoId('https://youtube.com/watch?v=$id'), id);
    expect(YouTubeApiService.extractBrowserVideoId('https://youtu.be/$id'), id);
    expect(YouTubeApiService.extractBrowserVideoId('https://music.youtube.com/watch?v=$id'), id);
    expect(YouTubeApiService.extractBrowserVideoId('https://youtube.com.invalid/watch?v=$id'), isNull);
    expect(YouTubeApiService.extractBrowserVideoId('https://youtube.com@invalid.example/watch?v=$id'), isNull);
    expect(YouTubeApiService.extractBrowserVideoId('http://youtube.com/watch?v=$id'), isNull);
  });

  test('Pages player query selects one valid recording without trusting hints', () {
    const origin = 'https://sunny121-099.github.io/SoulStream/player/';
    expect(SongShareLink.browserPlayerVideoId(Uri.parse('$origin?v=M7lc1UVf-VE')), 'M7lc1UVf-VE');
    expect(SongShareLink.browserPlayerVideoId(Uri.parse('$origin?v=M7lc1UVf-VE&v=aaaaaaaaaaa')), isNull);
    expect(SongShareLink.browserPlayerVideoId(Uri.parse('$origin?v=bad')), isNull);
    expect(SongShareLink.browserPlayerVideoId(Uri.parse('$origin?v=M7lc1UVf-VE#fragment')), isNull);
    expect(SongShareLink.browserPlayerVideoId(Uri.parse('https://sunny121-099.github.io/SoulStream/song/?v=M7lc1UVf-VE')), isNull);
  });

  test('Local browser object URLs are identified as session-only file sources', () {
    const file = Song(id: 'browser_file_0', title: 'Owned audio', artist: 'Local Music',
      album: '', imageUrl: '', audioUrl: 'blob:https://example.com/id', duration: Duration.zero);
    expect(file.isBrowserFile, isTrue);
    expect(file.isLocalDevice, isTrue);
    expect(file.isYouTube, isFalse);
  });
}
