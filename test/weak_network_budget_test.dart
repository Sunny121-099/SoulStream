import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/weak_network_budget.dart';

void main() {
  test('a stalled or failed shelf does not discard a ready shelf', () async {
    final stalled = Completer<List<int>>();
    const empty = <int>[];
    final result = await Future.wait([
      boundedHomePart(Future.value([1, 2]), empty, budget: Duration.zero),
      boundedHomePart(stalled.future, empty, budget: Duration.zero),
      boundedHomePart(Future<List<int>>.error(StateError('offline')), empty),
    ]);
    expect(result, [[1, 2], empty, empty]);
    stalled.complete([3]);
    expect(result[1], isEmpty);
  });

  test('next-track work gets only measurable nonbuffering headroom', () {
    bool canWarm(int buffered, int position, {bool buffering = false}) =>
        hasNextTrackWarmupHeadroom(
          buffered: Duration(seconds: buffered),
          position: Duration(seconds: position),
          buffering: buffering,
        );
    expect(canWarm(2, 0), isFalse);
    expect(canWarm(18, 9), isFalse);
    expect(canWarm(19, 9), isTrue);
    expect(canWarm(40, 0, buffering: true), isFalse);
  });
}
