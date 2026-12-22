import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/disliked_tracks.dart';
import 'package:soulstream/services/home_recommendations.dart';
import 'package:soulstream/services/original_recording_policy.dart';
import 'package:soulstream/services/recommendation_filter.dart';
import 'package:soulstream/services/settings_registry.dart';
import 'package:soulstream/services/youtube_api_service.dart';

YouTubeVideoItem item(String id, String title, {String album = 'Studio Album',
  String artist = 'Artist - Topic', String artistId = 'UC_artist', String albumId = ''}) =>
    YouTubeVideoItem(videoId:id, title:title, channelTitle:artist,
      thumbnailUrl:'', duration:const Duration(minutes:3),
      artistId:artistId, album:album, albumId:albumId);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final prefs = AppPreferences.instance;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await prefs.init();
    await DislikedTracks.instance.ready;
  });
  tearDown(() async { await prefs.setPreferOriginalRecordings(false); });

  test('Content Preferences is searchable, default OFF, saves both choices', () async {
    expect(prefs.preferOriginalRecordings, isFalse);
    final entry = SettingsRegistry.search('Prefer original recordings')
        .firstWhere((e) => e.id == 'content_prefer_original_recordings');
    expect(entry.category, SettingsCategory.contentPreferences);
    await prefs.setPreferOriginalRecordings(true);
    expect((await SharedPreferences.getInstance()).getBool(
        'content_prefer_original_recordings_v1'),isTrue);
    await prefs.init();
    expect(prefs.preferOriginalRecordings,isTrue);
    await prefs.setPreferOriginalRecordings(false);
    await prefs.init();
    expect(prefs.preferOriginalRecordings,isFalse);
  });

  test('Explicit version labels are recognized, ambiguous song names are not', () {
    for (final title in ['A song (DJ X Remix)', 'A song - Acoustic Cover',
      'A song [Slowed + Reverb]', 'A song - Sped Up', 'A song (Nightcore)',
      'A song remix', 'A song cover by Singer', 'A song (Cover)']) {
      expect(OriginalRecordingPolicy.isExplicitAlternate(title:title),isTrue,reason:title);
    }
    expect(OriginalRecordingPolicy.isExplicitAlternate(title:'A song',
        album:'Studio (Remixes)'),isTrue);
    for (final title in ['Cover Me','Undercover Lover','Cover','Remix',
      'Remix to Ignition','A Song (Cover Me)','A song (Official Audio)',
      'A song - 2024 Remaster','A song (Acoustic)', 'A song (Live)']) {
      expect(OriginalRecordingPolicy.isExplicitAlternate(title:title,
        album:'Cover Me'),isFalse,reason:title);
    }
  });

  test('Only opt-in automatic feed and AutoPlay excludes labeled alternates', () async {
    final remix = item('aaaaaaaaaaa','A song (Remix)');
    final cover = item('bbbbbbbbbbb','Another song [Cover]');
    final original = item('ccccccccccc','Cover Me',albumId:'MPRE_original');
    final ai = item('ddddddddddd','AI generated track');
    final hidden = item('eeeeeeeeeee','A hidden song');
    final store = DislikedTracks.instance;
    await store.toggle(hidden.toSong());
    try {
      final catalog = [remix,cover,original,ai,hidden];
      expect(RecommendationFilter.filterVideos(catalog),[remix,cover,original]);
      await prefs.setPreferOriginalRecordings(true);
      expect(RecommendationFilter.filterAutomaticVideos(catalog),[original]);
      expect(RecommendationFilter.filterVideos(catalog),[original]);
      expect(homeRecommendations([catalog]).map((s) => s.youtubeVideoId),
          [original.videoId]);
      final autoplay = await RecommendationFilter.autoPlayCandidates(
        mix:() async => [remix,cover,hidden], fallback:() async => [original],
        isQueued:(_) => false,
      );
      expect(autoplay,[original]);
      // Search still returns intentionally requested human remixes/covers;
      // the opt-in lives solely at automatic candidate boundaries.
      expect(YouTubeSearchResult(items:[remix,cover]).items,[remix,cover]);
      expect(remix.toSong().youtubeVideoId,remix.videoId);
      await prefs.setPreferOriginalRecordings(false);
      expect(RecommendationFilter.filterVideos(catalog),[remix,cover,original]);
    } finally {
      await store.toggle(hidden.toSong());
    }
  });

  test('Strong exact catalog metadata takes priority only when opted in', () async {
    final labelOnly = item('aaaaaaaaaaa','A song', artist:'Uploader', artistId:'');
    final officialTopic = item('bbbbbbbbbbb','B song', artistId:'');
    final catalogRecording = item('ccccccccccc','C song',albumId:'MPRE_exact');
    expect(RecommendationFilter.filterVideos([labelOnly,officialTopic,catalogRecording]),
      [labelOnly,officialTopic,catalogRecording]);
    await prefs.setPreferOriginalRecordings(true);
    expect(RecommendationFilter.filterVideos([labelOnly,officialTopic,catalogRecording]),
      [catalogRecording,officialTopic,labelOnly]);
  });

  test('Changing preference prunes only future automatic tracks, not manual duplicates', () async {
    final edit = item('aaaaaaaaaaa','A song (Remix)');
    final current = edit.toSong();
    final auto = edit.toSong();
    final manual = edit.toSong();
    final original = item('bbbbbbbbbbb','Cover Me').toSong();
    final queue = [current,auto,manual,original];
    final automatic = Set<Song>.identity()..addAll([current,auto,original]);
    await prefs.setPreferOriginalRecordings(true);
    final dropped = <Song>[];
    final index = pruneHiddenAutomaticTracks(queue:queue,automatic:automatic,currentIndex:0,
      hidden:(song) => !RecommendationFilter.allowsAutomaticSong(song),
      removed:dropped.add);
    expect(index,0);
    expect(queue,[current,manual,original]);
    expect(dropped,[auto]);
  });
}
