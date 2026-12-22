/// Detects sustained missed frame budgets, not individual loading spikes.
class ScrollFrameBudget {
  static const _window = 20;
  int _frames = 0;
  int _late = 0;
  int _badWindows = 0;
  bool _adapted = false;

  bool record(Duration build, Duration raster, {required double refreshRate}) {
    if (_adapted) return false;
    final hz = refreshRate.isFinite && refreshRate >= 30 && refreshRate <= 240
        ? refreshRate : 60.0;
    final budgetUs = 1000000 / hz;
    // Build and raster are pipelined; either may miss its own budget.
    if (build.inMicroseconds > budgetUs * 1.1 ||
        raster.inMicroseconds > budgetUs * 1.1) {
      _late++;
    }
    if (++_frames < _window) return false;
    _badWindows = _late >= 6 ? _badWindows + 1 : 0;
    _frames = 0;
    _late = 0;
    if (_badWindows < 2) return false;
    // Keep the chosen fallback stable until the next app session.
    _adapted = true;
    return true;
  }

  void clearSamples() {
    _frames = 0;
    _late = 0;
    _badWindows = 0;
  }
}
