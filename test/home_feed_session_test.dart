import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/home_feed_session.dart';

void main() {
  test('play ranking and repeated IDs do not count as new content', () {
    expect(hasNewRecommendationIds(['a', 'b'], ['b', 'a', 'a', '']), isFalse);
    expect(hasNewRecommendationIds(['a', 'b'], ['b', 'c']), isTrue);
    expect(hasNewRecommendationIds(['a'], []), isFalse);
  });

  test('first result is shown and newer results wait for manual refresh', () {
    final session = HomeFeedSession<List<String>>((songs) => songs.join(','));
    expect(session.offer(['a', 'b']), isTrue);
    expect(session.visible, ['a', 'b']);
    expect(session.pending, isNull);

    expect(session.offer(['b', 'c']), isTrue);
    expect(session.offer(['b', 'c']), isFalse);
    expect(session.visible, ['a', 'b']);
    expect(session.pending, ['b', 'c']);

    session.replace(session.pending!);
    expect(session.visible, ['b', 'c']);
    expect(session.pending, isNull);
  });

  test('stable repeats do not prompt and promote no background changes', () {
    final session = HomeFeedSession<String>((value) => value);
    session.offer('opening list');
    expect(session.offer('opening list'), isFalse);
    session.offer('candidate');
    expect(session.offer('newer candidate'), isTrue);
    expect(session.visible, 'opening list');
    expect(session.pending, 'newer candidate');
    expect(session.offer('opening list'), isTrue);
    expect(session.pending, isNull);
  });

  test('account changes clear both visible and waiting private results', () {
    final session = HomeFeedSession<String>((value) => value);
    session.offer('old account list');
    session.offer('old account candidate');
    session.clear();
    expect(session.visible, isNull);
    expect(session.pending, isNull);
    session.offer('new account list');
    expect(session.visible, 'new account list');
  });
}
