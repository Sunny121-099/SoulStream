import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/ai_catalog_policy.dart';
import 'package:soulstream/services/recommendation_filter.dart';
import 'package:soulstream/services/youtube_api_service.dart';

void main() {
  Map<String, Object> row(String id, String title, String artist,
          {Map<String, Object> disclosure = const {}}) =>
      {'musicResponsiveListItemRenderer': {
        'playlistItemData': {'videoId': id},
        'overlay': {'musicItemThumbnailOverlayRenderer': {
          'content': {'musicPlayButtonRenderer': {
            'playNavigationEndpoint': {'watchEndpoint': {
              'videoId': id,
              'watchEndpointMusicSupportedConfigs': {
                'watchEndpointMusicConfig': {'musicVideoType': 'MUSIC_VIDEO_TYPE_ATV'},
              },
            }},
          }},
        }},
        'flexColumns': [
          for (final name in [title, artist])
            {'musicResponsiveListItemFlexColumnRenderer': {
              'text': {'runs': [{'text': name}]},
            }},
        ],
        ...disclosure,
      }};

  test('Default automatic results exclude disclosed tracks; explicit search can select them', () {
    final data = [
      row('AIexample01', 'Night Waves', 'Artist A',
          disclosure: {'metadata': {'isAiGeneratedAudio': true}}),
      row('AIexample02', 'Night Waves (A.I. Cover)', 'Artist B'),
      row('human000001', 'Suno Na', 'Artist C'),
    ];
    final automatic = YouTubeApiService.parseCatalogTracks(data);
    expect(automatic.map((item) => item.videoId), ['human000001']);
    final raw = YouTubeApiService.parseCatalogTracks(data,
        includeBlockedForExplicitSearch: true);
    final result = YouTubeSearchResult(items: raw);
    expect(result.items.map((item) => item.videoId), ['human000001']);
    expect(result.explicitItems.map((item) => item.videoId),
        ['AIexample01', 'AIexample02', 'human000001']);
    final manual = result.explicitItems.first.toSong(explicitSearchSelection: true);
    expect(AiCatalogPolicy.allowsPlayback(manual), isTrue);
    expect(AiCatalogPolicy.allowsPlayback(manual, automatic: true), isFalse);
    expect(AiCatalogPolicy.allowsSong(manual), isFalse);
    final restored = Song.fromJson(manual.toJson());
    expect(restored.catalogAiDisclosed, isTrue);
    expect(restored.explicitSearchSelection, isTrue);
    expect(AiCatalogPolicy.allowsPlayback(restored), isTrue);
    expect(RecommendationFilter.isEligibleSong(restored), isFalse);
    expect(YouTubeVideoItem.fromSong(restored).isBlockedByCatalogPolicy, isTrue);
    expect(AiCatalogPolicy.allowsPlayback(raw.first.toSong()), isFalse);
  });

  test('Explicit audio tags and metadata improve detection without assuming every AI mention is music', () {
    bool blocked(String title) => AiCatalogPolicy.blocksPublishedTrack(
        id: '', title: title, artist: 'Human artist');
    for (final title in [
      'Rain — AI‑generated song', 'Night (A.I. version)', 'Track #AICover',
      'Made using Suno AI', 'Night (AI rendition)', 'Night #UdioAI',
    ]) {
      expect(blocked(title), isTrue, reason: title);
    }
    for (final title in [
      'Suno Na', 'AI', 'Cover Me', 'Official Music Video (AI-generated visuals)',
      'A human song',
    ]) {
      expect(blocked(title), isFalse, reason: title);
    }
    const humanSuno = YouTubeVideoItem(
      videoId: 'humanSuno01', title: 'Suno Na', channelTitle: 'Artist - Topic',
      thumbnailUrl: '', duration: Duration(minutes: 3),
    );
    expect(RecommendationFilter.isEligibleVideo(humanSuno), isTrue);
    expect(AiCatalogPolicy.blocksPublishedTrack(id: '', title: 'Neon Horizon',
        artist: 'Suno Beats', album: 'Generated'), isTrue);
    expect(AiCatalogPolicy.recordDisclosure('', {
      'metadata': {'containsSyntheticAudio': true},
    }), isTrue);
    expect(AiCatalogPolicy.recordDisclosure('', {
      'metadata': {'isAiGeneratedAudio': false},
      'badges': [{'label': 'Altered or synthetic content'}],
      'syntheticContentLabel': 'AI-generated visuals',
    }), isFalse);
  });
}
