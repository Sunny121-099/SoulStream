import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/list_autoplay_session.dart';
import 'package:soulstream/services/session_discovery.dart';

Song song(String id) => Song(id: id, title: id, artist: 'Band', album: '',
    imageUrl: '', audioUrl: 'https://example.test/$id.mp3',
    duration: const Duration(minutes: 3));

void main() {
  test('A single normal song is not a list; explicit one-item Downloads is', () {
    final track = song('a');
    expect(ListAutoPlaySession.isListOrigin([track], null, null), false);
    expect(ListAutoPlaySession.isListOrigin([track], 'Downloads', null), true);
    expect(ListAutoPlaySession.isListOrigin(null, 'Downloads', null), false);
    expect(ListAutoPlaySession.isListOrigin([track, song('b')], 'Playlist', null), true);
    expect(ListAutoPlaySession.isListOrigin([track], 'Soulmate', null), false);
  });

  test('Radio parks remaining list, preserves manual entries, current and history', () {
    final previous = song('previous'), current = song('current'),
        next = song('next'), last = song('last'), manual = song('manual'),
        generated = song('related');
    final queue = [previous, current, next, last];
    final session = ListAutoPlaySession()..start(queue, listOrigin: true);
    queue.insert(2, manual);
    final index = session.park(queue, 1, shuffling: false, visited: {}, played: [previous]);
    expect(index, 1);
    expect(queue, [previous, current, manual]);
    expect(session.mode, ListAutoPlayMode.similarSongs);
    queue.add(generated);
    final autoplay = {generated};
    expect(session.resume(queue, index, automatic: autoplay, played: [previous],
        shuffling: false, visited: {}, allowed: (_) => true), 1);
    expect(queue, [previous, current, manual, next, last]);
    expect(autoplay, isEmpty);
    expect(session.mode, ListAutoPlayMode.continueList);
    expect(session.hasParked, false);
  });

  test('Shuffle parks only unvisited list songs, including earlier positions; previous remains', () {
    final a = song('a'), b = song('b'), current = song('c'), d = song('d');
    final queue = [a, b, current, d];
    final session = ListAutoPlaySession()..start(queue, listOrigin: true);
    final index = session.park(queue, 2, shuffling: true, visited: {b}, played: [b]);
    expect(index, 1);
    expect(queue, [b, current]);
    session.resume(queue, index, automatic: {}, played: [b], shuffling: true,
        visited: {b}, allowed: (_) => true);
    expect(queue, [b, current, a, d]);
  });

  test('Checkpoint restores parked tracks and owned identity; deleted tracks stay gone', () {
    final a = song('a'), b = song('b'), c = song('c');
    final queue = [a,b,c];
    final session = ListAutoPlaySession()..start(queue, listOrigin: true);
    session.park(queue, 0, shuffling: false, visited: {}, played: []);
    session.forgetWhere((item) => item.id == b.id);
    final checkpoint = session.snapshot(queue);
    final restored = ListAutoPlaySession()..restore(checkpoint, {0:a}, (_) => true);
    expect(restored.mode, ListAutoPlayMode.similarSongs);
    restored.resume(queue, 0, automatic: {}, played: [], shuffling: false,
        visited: {}, allowed: (_) => true);
    expect(queue.map((s) => s.id), [a.id,c.id]);
  });

  test('Automatic fallback restores only the allowed remainder', () {
    final a = song('a'), bad = song('bad'), good = song('good');
    final queue = [a,bad,good];
    final session = ListAutoPlaySession()..start(queue, listOrigin: true);
    session.park(queue, 0, shuffling: false, visited: {}, played: []);
    session.resume(queue, 0, automatic: {}, played: [], shuffling: false,
        visited: {}, allowed: (s) => s.id != bad.id);
    expect(queue, [a,good]);
  });

  test('Attempt budget is bounded until a fresh request or deliberate generation', () {
    final budget = AutoPlayAttemptBudget();
    expect(budget.reserve(1,0), true);
    expect(budget.reserve(1,0), true);
    expect(budget.reserve(1,0), false);
    expect(budget.exhausted(1,0), true);
    expect(budget.reserve(1,1), true);
    expect(budget.reserve(2,1), true);
  });

  test('List shuffle exhausts without restarting and can continue a new radio entry', () {
    final first = song('first'), next = song('next'), radio = song('radio');
    final cycle = ShuffleCycle();
    final queue = [first, next];
    expect(cycle.next(queue, 0, automatic: {}, allowRepeat: false), 1);
    expect(cycle.next(queue, 1, automatic: {}, allowRepeat: false), -1);
    queue.add(radio);
    expect(cycle.next(queue, 1, automatic: {radio}, allowRepeat: false), 2);
    expect(cycle.next(queue, 2, automatic: {radio}, allowRepeat: false), -1);
  });
}
