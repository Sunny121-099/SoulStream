import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../models/lake_weather.dart';

enum SeasonalShelfKind {
  christmas('Christmas Special'),
  newYear('New Year Special');

  const SeasonalShelfKind(this.title);
  final String title;
}

/// Pure local-calendar inputs for the future visual component. No weather
/// labels, coordinates, account information or remote configuration.
@immutable
class SeasonalExperience {
  const SeasonalExperience._({
    required this.christmasWeight,
    required this.newYearWeight,
    this.shelf,
  });

  static const normal = SeasonalExperience._(
    christmasWeight: 0, newYearWeight: 0,
  );

  final double christmasWeight;
  final double newYearWeight;
  final SeasonalShelfKind? shelf;
  bool get active => shelf != null;

  /// December 20 is a design default, not a remotely controlled date. Tests
  /// and future designs can choose any December start through Christmas Day.
  factory SeasonalExperience.at(DateTime phoneTime, {
    bool enabled = true,
    int christmasStartDay = 20,
  }) {
    assert(christmasStartDay >= 1 && christmasStartDay <= 25);
    if (!enabled) return normal;
    final now = phoneTime.toLocal();
    // Civil days/minutes, not Duration between local midnights (DST can shift
    // those instants). This also works across a year or timezone change.
    final dayPart = (now.hour * 60 + now.minute) / 1440;
    if (now.month == 12 && now.day >= christmasStartDay) {
      if (now.day <= 25) {
        return const SeasonalExperience._(
          christmasWeight: 1, newYearWeight: 0,
          shelf: SeasonalShelfKind.christmas,
        );
      }
      final blend = ((now.day - 26 + dayPart) / 6).clamp(0.0, 1.0).toDouble();
      return SeasonalExperience._(
        christmasWeight: 1 - blend,
        newYearWeight: blend,
        shelf: now.day == 26
            ? SeasonalShelfKind.christmas
            : SeasonalShelfKind.newYear,
      );
    }
    if (now.month == 1 && now.day <= 3) {
      final blend = now.day == 1
          ? 1.0
          : (1 - (now.day - 2 + dayPart) / 2).clamp(0.0, 1.0).toDouble();
      return SeasonalExperience._(
        christmasWeight: 0,
        newYearWeight: blend,
        shelf: SeasonalShelfKind.newYear,
      );
    }
    return normal;
  }

  @override
  bool operator ==(Object other) => other is SeasonalExperience &&
      christmasWeight == other.christmasWeight &&
      newYearWeight == other.newYearWeight && shelf == other.shelf;
  @override
  int get hashCode => Object.hash(christmasWeight, newYearWeight, shelf);
}

/// Read existing weather presentation data only. Festive snowfall is
/// decorative: it does not mutate LakeWeather or imply real local snow.
@immutable
class SeasonalVisualInputs {
  const SeasonalVisualInputs._({
    required this.season,
    required this.fallingSnow,
    required this.settledSnow,
    required this.sparkle,
    required this.confetti,
    required this.fireworks,
    required this.motionScale,
  });

  final SeasonalExperience season;
  final double fallingSnow;
  final double settledSnow;
  final double sparkle;
  final double confetti;
  final double fireworks;
  /// Zero pauses dynamic frames; retain the static scene when motion is off.
  final double motionScale;

  factory SeasonalVisualInputs.fromSeason(
    SeasonalExperience season, {
    required LakeWeather weather,
    required bool daytime,
    required bool reducedMotion,
    required bool foreground,
    bool lowPower = false,
    double visualIntensity = 1,
  }) {
    final snowBase = switch (weather.conditions) {
      LakeConditions.snow => .9,
      LakeConditions.overcast || LakeConditions.cold || LakeConditions.fog
          => daytime ? .55 : .72,
      LakeConditions.wind => daytime ? .35 : .55,
      LakeConditions.rain || LakeConditions.thunder => daytime ? .12 : .22,
      LakeConditions.clear => daytime ? .07 : .48,
      LakeConditions.neutral => daytime ? .15 : .42,
    };
    final effect = visualIntensity.isFinite
        ? visualIntensity.clamp(0.0, 1.0).toDouble() : 0.0;
    final motion = !season.active || reducedMotion || !foreground
        ? 0.0 : (lowPower ? .55 : 1.0) * effect;
    return SeasonalVisualInputs._(
      season: season,
      fallingSnow: snowBase * season.christmasWeight * motion,
      settledSnow: season.christmasWeight * effect *
          (weather.cold || weather.snowing ? .95 : .78),
      sparkle: season.christmasWeight * effect * (daytime ? .72 : .45),
      confetti: season.newYearWeight * motion * .8,
      fireworks: daytime ? 0 : season.newYearWeight * motion * .44,
      motionScale: motion,
    );
  }
}

/// The shared clock starts only while a visible subscriber needs it, pauses
/// in background, and resamples local time on resume. A minute-aligned timer
/// handles midnight, yearly rollover, and manual date/timezone adjustments.
/// It never owns an animation ticker or requests location.
class SeasonalExperienceClock extends ChangeNotifier
    with WidgetsBindingObserver {
  SeasonalExperienceClock({DateTime Function()? now}) : _now = now ?? DateTime.now;
  static final instance = SeasonalExperienceClock();

  final DateTime Function() _now;
  Timer? _timer;
  bool _observing = false;
  bool _foreground = true;
  SeasonalExperience _last = SeasonalExperience.normal;

  SeasonalExperience get current => SeasonalExperience.at(_now());
  bool get foreground => _foreground;

  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (first) {
      _last = current;
      final binding = WidgetsBinding.instance;
      _foreground = binding.lifecycleState == null ||
          binding.lifecycleState == AppLifecycleState.resumed;
      binding.addObserver(this);
      _observing = true;
      _schedule();
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) _stop();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    if (!_foreground || !hasListeners) return;
    final now = _now();
    final untilMinute = 60000 - (now.second * 1000 + now.millisecond);
    _timer = Timer(Duration(milliseconds: untilMinute), () {
      refresh();
      _schedule();
    });
  }

  void refresh({bool force = false}) {
    final next = current;
    if (!force && next == _last) return;
    _last = next;
    if (hasListeners) notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final next = state == AppLifecycleState.resumed;
    if (next == _foreground) return;
    _foreground = next;
    refresh(force: true);
    _schedule();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      _observing = false;
    }
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }
}
