import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/scroll_frame_budget.dart';

void main() {
  const quick = Duration(milliseconds: 4);
  const slow = Duration(milliseconds: 24);

  test('ignores spikes and adapts only once during sustained missed frames', () {
    final budget = ScrollFrameBudget();
    for (var i = 0; i < 20; i++) {
      expect(budget.record(quick, i == 0 ? slow : quick, refreshRate: 60), isFalse);
    }
    for (var i = 0; i < 39; i++) {
      expect(budget.record(quick, slow, refreshRate: 60), isFalse);
    }
    expect(budget.record(quick, slow, refreshRate: 60), isTrue);
    budget.clearSamples();
    expect(budget.record(quick, slow, refreshRate: 60), isFalse);
  });

  test('uses the display budget and drops stale scroll samples', () {
    final budget = ScrollFrameBudget();
    const ten = Duration(milliseconds: 10);
    for (var i = 0; i < 40; i++) {
      expect(budget.record(ten, quick, refreshRate: 60), isFalse);
    }
    for (var i = 0; i < 20; i++) {
      expect(budget.record(ten, quick, refreshRate: 120), isFalse);
    }
    budget.clearSamples();
    for (var i = 0; i < 39; i++) {
      expect(budget.record(ten, quick, refreshRate: 120), isFalse);
    }
    expect(budget.record(ten, quick, refreshRate: 120), isTrue);
  });
}
