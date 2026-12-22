import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/models/song.dart';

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

  test('Local browser object URLs are identified as session-only file sources', () {
    const file = Song(id: 'browser_file_0', title: 'Owned audio', artist: 'Local Music',
      album: '', imageUrl: '', audioUrl: 'blob:https://example.com/id', duration: Duration.zero);
    expect(file.isBrowserFile, isTrue);
    expect(file.isLocalDevice, isTrue);
    expect(file.isYouTube, isFalse);
  });
}
