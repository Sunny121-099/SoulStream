import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/disliked_tracks.dart';
import 'package:soulstream/services/recommendation_filter.dart';
import 'package:soulstream/services/youtube_api_service.dart';

Song track(String video, {bool saved = false}) => Song(
  id: 'yt_$video', title: 'Same title', artist: 'Same artist', album: 'Album',
  imageUrl: '', audioUrl: saved ? '/download.mp3' : 'https://music.youtube.com/watch?v=$video',
  duration: const Duration(minutes: 3), youtubeVideoId: saved ? '' : video,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Dislike is recording-exact, survives reload, and can be reversed', () async {
    SharedPreferences.setMockInitialValues({});
    final store = DislikedTracks();
    await store.ready;
    final selected = track('abcdefghijk');
    expect(await store.toggle(selected), true);
    expect(store.hides(track('abcdefghijk', saved: true)), true);
    expect(store.hides(track('bcdefghijkl')), false);
    final restored = DislikedTracks();
    await restored.ready;
    expect(restored.hides(selected), true);
    expect(await restored.toggle(selected), false);
    expect(restored.hides(selected), false);
  });

  test('Automatic hidden duplicate pruned, manual duplicate and current retained', () {
    final manual = track('abcdefghijk');
    final automatic = track('abcdefghijk');
    final actual = track('bcdefghijkl');
    final queue = [automatic, actual, manual];
    final tags = Set<Song>.identity()..addAll([automatic, actual]);
    final dropped = <Song>[];
    final current = pruneHiddenAutomaticTracks(queue: queue, automatic: tags,
        currentIndex: 1, hidden: (s) => s.youtubeVideoId == 'abcdefghijk',
        removed: dropped.add);
    expect(queue, [actual, manual]);
    expect(current, 0);
    expect(dropped, [automatic]);
    expect(tags.contains(actual), true);
    expect(tags.contains(manual), false);
  });

  test('Hidden recording excluded on recommendation filter and in-flight radio', () async {
    SharedPreferences.setMockInitialValues({});
    final store = DislikedTracks.instance;
    await store.ready;
    final song = track('abcdefghijk');
    final hidden = YouTubeVideoItem(videoId: 'abcdefghijk', title: 'Song',
        channelTitle: 'Artist - Topic', thumbnailUrl: '', album: 'Album');
    final other = YouTubeVideoItem(videoId: 'bcdefghijkl', title: 'Different',
        channelTitle: 'Artist - Topic', thumbnailUrl: '', album: 'Album');
    await store.toggle(song);
    try {
      expect(RecommendationFilter.filterVideos([hidden, other]), [other]);
      final picks = await RecommendationFilter.autoPlayCandidates(
        mix: () async => [hidden, other],
        fallback: () async => [],
        isQueued: (_) => false,
      );
      expect(picks, [other]);
    } finally {
      await store.toggle(song);
    }
  });
}
