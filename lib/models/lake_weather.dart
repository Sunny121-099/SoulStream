import 'dart:math' as math;

import 'lake_sky.dart';
import 'weather_mood.dart';

enum LakeConditions { neutral, clear, overcast, rain, snow, cold, wind, thunder, fog }

/// The landscape only describes conditions already returned by weather.
/// It never treats a low temperature as evidence of snow.
class LakeWeather {
  const LakeWeather({
    required this.conditions,
    this.haze = 0,
    this.wind = 0,
    this.precipitation = 0,
    this.cold = false,
  });

  static const neutral = LakeWeather(conditions: LakeConditions.neutral);
  final LakeConditions conditions;
  final double haze;
  final double wind;
  final double precipitation;
  final bool cold;

  bool get raining => conditions == LakeConditions.rain ||
      conditions == LakeConditions.thunder;
  bool get snowing => conditions == LakeConditions.snow;
  bool get thunder => conditions == LakeConditions.thunder;
  bool get mist => conditions == LakeConditions.fog ||
      conditions == LakeConditions.cold;
  bool get umbrella => raining || conditions == LakeConditions.wind;
  bool get sweater => cold && !umbrella;

  factory LakeWeather.forReport(WeatherData? weather) {
    if (weather == null || weather.isFallback) return neutral;
    final code = weather.weatherCode;
    final speed = weather.windSpeed.isFinite ? weather.windSpeed : 0.0;
    final cold = (weather.apparentTemperature ?? weather.temperature) <= 8;
    final wind = ((speed - 6) / 52).clamp(0.0, 1.0);
    var haze = lakeCloudHaze(weatherCode: code, cloudCover: weather.cloudCover);
    final LakeConditions conditions;
    var precipitation = 0.0;
    switch (code) {
      case 95 || 96 || 99:
        conditions = LakeConditions.thunder;
        precipitation = code == 95 ? .84 : 1;
        haze = math.max(haze, .94);
      case 71 || 73 || 75 || 77 || 85 || 86:
        conditions = LakeConditions.snow;
        precipitation = switch (code) { 71 || 77 => .42, 75 || 86 => .94, _ => .66 };
        haze = math.max(haze, .87);
      case 51 || 53 || 55 || 56 || 57 || 61 || 63 || 65 || 66 || 67 || 80 || 81 || 82:
        conditions = LakeConditions.rain;
        precipitation = switch (code) {
          51 || 53 || 56 => .35,
          55 || 57 || 61 || 66 || 80 => .54,
          65 || 67 || 82 => .95,
          _ => .73,
        };
        haze = math.max(haze, .86);
      case 45 || 48:
        conditions = LakeConditions.fog;
        haze = math.max(haze, .89);
      default:
        conditions = speed >= 28 ? LakeConditions.wind
            : cold ? LakeConditions.cold
            : haze >= .55 ? LakeConditions.overcast
            : (code >= 0 && code <= 3) ? LakeConditions.clear
            : LakeConditions.neutral;
    }
    return LakeWeather(
      conditions: conditions,
      haze: haze,
      wind: wind,
      precipitation: precipitation,
      cold: cold || conditions == LakeConditions.snow,
    );
  }

  @override
  bool operator ==(Object other) => other is LakeWeather &&
      other.conditions == conditions && other.haze == haze &&
      other.wind == wind && other.precipitation == precipitation &&
      other.cold == cold;

  @override
  int get hashCode => Object.hash(conditions, haze, wind, precipitation, cold);
}
