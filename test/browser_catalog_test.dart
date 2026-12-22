import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

  test('Browser-only catalog uses official embeddable music Data API and never falls back', () async {
    var requests = 0;
    final result = await http.runWithClient(() async {
      final api = YouTubeApiService();
      final denied = await api.searchMusicVideos(query: 'Example', apiKey: '',
          backendUrl: 'https://not-allowed.invalid', browserOnly: true);
      expect(denied.error, contains('key required'));
      expect(requests, 0);
      return api.searchMusicVideos(query: 'Example', apiKey: 'LOCAL_TEST_ONLY',
          backendUrl: 'https://not-allowed.invalid', browserOnly: true);
    }, () => MockClient((request) async {
      requests++;
      expect(request.url.host, 'www.googleapis.com');
      expect(request.url.path, '/youtube/v3/search');
      expect(request.url.queryParameters, containsPair('type', 'video'));
      expect(request.url.queryParameters, containsPair('videoCategoryId', '10'));
      expect(request.url.queryParameters, containsPair('videoEmbeddable', 'true'));
      expect(request.url.queryParameters, containsPair('videoSyndicated', 'true'));
      return http.Response('{"items":[{"id":{"videoId":"M7lc1UVf-VE"},'
          '"snippet":{"title":"Mock catalog title","channelTitle":"Test artist"}}]}', 200);
    }));
    expect(requests, 1);
    expect(result.error, isNull);
    expect(result.items.single.title, 'Mock catalog title');
    expect(result.items.single.videoId, 'M7lc1UVf-VE');
  });

  test('Local browser object URLs are identified as session-only file sources', () {
    const file = Song(id: 'browser_file_0', title: 'Owned audio', artist: 'Local Music',
      album: '', imageUrl: '', audioUrl: 'blob:https://example.com/id', duration: Duration.zero);
    expect(file.isBrowserFile, isTrue);
    expect(file.isLocalDevice, isTrue);
    expect(file.isYouTube, isFalse);
  });
}
