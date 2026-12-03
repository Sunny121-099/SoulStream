import 'package:flutter/material.dart';

enum WeatherEffectType {
  clearDay,
  hotSun,
  partlyCloudy,
  rain,
  thunderstorm,
  snow,
  fog,
  coldFrost,
  clearNight,
}

enum WeatherPlaceType {
  city('City', 'city lights late night chill pop'),
  beach('Beach', 'beach sunset tropical house acoustic waves'),
  mountain('Mountain', 'mountain acoustic folk indie chill travel'),
  lake('Lake', 'lakeside ambient acoustic serene instrumental'),
  forest('Forest', 'forest nature ambient acoustic folk'),
  park('Park', 'sunny park indie stroll acoustic chill'),
  cafe('Cafe & Lounge', 'coffee shop acoustic indie mellow jazz'),
  countryside('Open Fields', 'countryside indie folk road trip acoustic');

  const WeatherPlaceType(this.label, this.query);
  final String label;
  final String query;
}

enum WeatherMetric {
  airQuality('us_aqi', 'US AQI', ''),
  ultraviolet('uv_index', 'UV index', ''),
  humidity('relative_humidity_2m', 'Humidity', '%'),
  wind('wind_speed_10m', 'Wind', ' km/h'),
  dewPoint('dew_point_2m', 'Dew point', '°C'),
  pressure('pressure_msl', 'Sea-level pressure', ' hPa'),
  visibility('visibility', 'Visibility', ' km');

  const WeatherMetric(this.key, this.label, this.unit);
  final String key;
  final String label;
  final String unit;

  String format(num value) => this == visibility
      ? '${(value / 1000).toStringAsFixed(1)}$unit'
      : '${value.toStringAsFixed(this == ultraviolet ? 1 : 0)}$unit';

  static Map<WeatherMetric, num> read(Map data) => {
        for (final metric in values)
          if (data[metric.key] case final num value when value.isFinite)
            metric: value,
      };

  static String? listeningHint(Map<WeatherMetric, num> metrics) {
    if ((metrics[airQuality] ?? 0) >= 151) return 'indoor chill';
    if ((metrics[visibility] ?? 10000) < 2000) return 'misty ambient';
    if ((metrics[wind] ?? 0) >= 30) return 'windswept acoustic';
    if ((metrics[humidity] ?? 0) >= 75 && (metrics[dewPoint] ?? 0) >= 24) {
      return 'mellow chill';
    }
    return null;
  }
}

/// Weather + time-of-day context mapped to a musical mood and query.
class WeatherData {
  final double temperature;
  final int weatherCode;
  final String conditionName;
  final String cityName;
  final String recommendedMood;
  final String searchQuery;
  final Color accentColor;
  final String timePeriod;
  final String timeGreeting;
  final bool isFallback;
  final double? apparentTemperature;
  final int cloudCover;
  final double windSpeed;
  final bool? isDay;
  final double? elevation;
  final WeatherPlaceType placeType;
  final DateTime? sunrise;
  final DateTime? sunset;
  final DateTime? observedAt;
  final Map<WeatherMetric, num> metrics;

  const WeatherData({
    required this.temperature,
    required this.weatherCode,
    required this.conditionName,
    required this.cityName,
    required this.recommendedMood,
    required this.searchQuery,
    required this.accentColor,
    this.timePeriod = 'Day',
    this.timeGreeting = 'Hello',
    this.isFallback = false,
    this.apparentTemperature,
    this.cloudCover = 0,
    this.windSpeed = 0,
    this.isDay,
    this.elevation,
    this.placeType = WeatherPlaceType.city,
    this.sunrise,
    this.sunset,
    this.observedAt,
    this.metrics = const {},
  });

  /// Maps WMO weather codes and current hour into a tailored mood profile.
  factory WeatherData.fromWmoCode({
    required double temperature,
    required int code,
    required String cityName,
    DateTime? now,
    bool isFallback = false,
    double? apparentTemperature,
    int cloudCover = 0,
    double windSpeed = 0,
    bool? isDay,
    double? elevation,
    WeatherPlaceType placeType = WeatherPlaceType.city,
    DateTime? sunrise,
    DateTime? sunset,
    Map<WeatherMetric, num> metrics = const {},
  }) {
    final clock = now ?? DateTime.now();
    final hour = clock.hour;
    final (timePeriod, timeGreeting, timeQueryHint) = _timeContextForHour(hour);

    String conditionName;
    String baseMood;
    String baseQuery;
    Color color;

    switch (code) {
      case 0:
      case 1:
        conditionName = 'Clear / Sunny';
        baseMood = hour >= 20 || hour < 5 ? 'Starlit Chill' : 'Sunny & Upbeat';
        baseQuery = hour >= 20 || hour < 5
            ? 'chill midnight synth acoustic'
            : 'upbeat feel good hits';
        color = Colors.orangeAccent;
        break;
      case 2:
      case 3:
        conditionName = 'Partly Cloudy';
        baseMood = 'Chill Vibes';
        baseQuery = 'indie chill acoustic';
        color = Colors.lightBlueAccent;
        break;
      case 45:
      case 48:
        conditionName = 'Fog / Mist';
        baseMood = 'Ambient & Lo-Fi';
        baseQuery = 'lofi chill beats';
        color = Colors.blueGrey;
        break;
      case 51:
      case 53:
      case 55:
      case 56:
      case 57:
      case 61:
      case 63:
      case 65:
      case 66:
      case 67:
      case 80:
      case 81:
      case 82:
        conditionName = 'Rain / Drizzle';
        baseMood = 'Rainy Day Acoustic';
        baseQuery = 'rainy day romantic acoustic';
        color = Colors.indigoAccent;
        break;
      case 71:
      case 73:
      case 75:
      case 77:
      case 85:
      case 86:
        conditionName = 'Snow';
        baseMood = 'Cozy Warmth';
        baseQuery = 'cozy winter piano';
        color = Colors.cyanAccent;
        break;
      case 95:
      case 96:
      case 99:
        conditionName = 'Thunderstorm';
        baseMood = 'Electric Energy';
        baseQuery = 'synthwave electronic';
        color = Colors.deepPurpleAccent;
        break;
      default:
        conditionName = 'Mild Breeze';
        baseMood = 'Chill Vibes';
        baseQuery = 'indie chill acoustic';
        color = Colors.blueAccent;
        break;
    }

    final combinedQuery = '$timeQueryHint $baseQuery'.trim();

    return WeatherData(
      temperature: temperature,
      weatherCode: code,
      conditionName: conditionName,
      cityName: cityName,
      recommendedMood: '$timePeriod • $baseMood',
      searchQuery: combinedQuery,
      accentColor: color,
      timePeriod: timePeriod,
      timeGreeting: timeGreeting,
      isFallback: isFallback,
      apparentTemperature: apparentTemperature,
      cloudCover: cloudCover,
      windSpeed: windSpeed,
      isDay: isDay,
      elevation: elevation,
      placeType: placeType,
      sunrise: sunrise,
      sunset: sunset,
      observedAt: clock,
      metrics: metrics,
    );
  }

  Map<String, dynamic> toJson() => {
        'temperature': temperature,
        'weatherCode': weatherCode,
        'cityName': cityName,
        'apparentTemperature': apparentTemperature,
        'cloudCover': cloudCover,
        'windSpeed': windSpeed,
        'isDay': isDay,
        'elevation': elevation,
        'placeType': placeType.name,
        'sunrise': sunrise?.toIso8601String(),
        'sunset': sunset?.toIso8601String(),
        'observedAt': observedAt?.toIso8601String(),
        'metrics': {
          for (final entry in metrics.entries) entry.key.key: entry.value
        },
      };

  factory WeatherData.fromJson(Map<String, dynamic> json) {
    final placeName = json['placeType']?.toString();
    final place =
        WeatherPlaceType.values.where((e) => e.name == placeName).firstOrNull;
    return WeatherData.fromWmoCode(
      temperature: (json['temperature'] as num?)?.toDouble() ?? 24.0,
      code: (json['weatherCode'] as num?)?.toInt() ?? 0,
      cityName: (json['cityName'] ?? 'Local Area').toString(),
      now: DateTime.tryParse(json['observedAt']?.toString() ?? ''),
      apparentTemperature: (json['apparentTemperature'] as num?)?.toDouble(),
      cloudCover: (json['cloudCover'] as num?)?.toInt() ?? 0,
      windSpeed: (json['windSpeed'] as num?)?.toDouble() ?? 0,
      isDay: json['isDay'] as bool?,
      elevation: (json['elevation'] as num?)?.toDouble(),
      placeType: place ?? WeatherPlaceType.city,
      sunrise: DateTime.tryParse(json['sunrise']?.toString() ?? ''),
      sunset: DateTime.tryParse(json['sunset']?.toString() ?? ''),
      metrics: WeatherMetric.read(
          json['metrics'] is Map ? json['metrics'] as Map : const {}),
    );
  }

  bool isDaytimeAt(DateTime now) {
    final rise = sunrise;
    final set = sunset;
    if (rise != null && set != null) {
      final afterRise =
          now.hour * 60 + now.minute >= rise.hour * 60 + rise.minute;
      final beforeSet = now.hour * 60 + now.minute < set.hour * 60 + set.minute;
      return afterRise && beforeSet;
    }
    return isDay ?? (now.hour >= 6 && now.hour < 18);
  }

  /// Normalized arc progress [0.0..1.0] for the sun (daytime) or moon (nighttime).
  double celestialProgress(DateTime now) {
    final minutes = now.hour * 60 + now.minute + (now.second / 60.0);
    final riseMin =
        sunrise != null ? sunrise!.hour * 60 + sunrise!.minute : 6 * 60;
    final setMin =
        sunset != null ? sunset!.hour * 60 + sunset!.minute : 18 * 60 + 30;
    if (minutes >= riseMin && minutes < setMin) {
      final span = (setMin - riseMin).clamp(60, 18 * 60);
      return ((minutes - riseMin) / span).clamp(0.0, 1.0);
    }
    final nightSpan = (24 * 60 - setMin + riseMin).clamp(60, 18 * 60);
    final elapsed =
        minutes >= setMin ? minutes - setMin : (24 * 60 - setMin) + minutes;
    return (elapsed / nightSpan).clamp(0.0, 1.0);
  }

  WeatherEffectType effectType([DateTime? now]) {
    final clock = now ?? DateTime.now();
    final day = isDaytimeAt(clock);
    if (const [71, 73, 75, 77, 85, 86].contains(weatherCode) ||
        (temperature <= 1.5 &&
            const [51, 53, 55, 61, 63, 65, 80, 81, 82].contains(weatherCode))) {
      return WeatherEffectType.snow;
    }
    if (const [95, 96, 99].contains(weatherCode)) {
      return WeatherEffectType.thunderstorm;
    }
    if (const [51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82]
        .contains(weatherCode)) {
      return WeatherEffectType.rain;
    }
    if (const [45, 48].contains(weatherCode)) {
      return WeatherEffectType.fog;
    }
    if (temperature <= 14.0 && day) {
      return WeatherEffectType.coldFrost;
    }
    if (!day) {
      if (weatherCode == 2 || weatherCode == 3 || cloudCover >= 65) {
        return WeatherEffectType.partlyCloudy;
      }
      return WeatherEffectType.clearNight;
    }
    if (weatherCode == 2 || weatherCode == 3 || cloudCover >= 55) {
      return WeatherEffectType.partlyCloudy;
    }
    if (temperature >= 31.0 ||
        (clock.hour >= 11 && clock.hour < 16 && temperature >= 28.0)) {
      return WeatherEffectType.hotSun;
    }
    return WeatherEffectType.clearDay;
  }

  String smartGreeting([DateTime? now]) {
    final clock = now ?? DateTime.now();
    final h = clock.hour;
    final effect = effectType(clock);
    return switch (effect) {
      WeatherEffectType.snow =>
        h >= 20 || h < 5 ? "Snowfall tonight" : "It's snowing out there",
      WeatherEffectType.thunderstorm => "Stormy skies outside",
      WeatherEffectType.rain =>
        h >= 19 || h < 5 ? "Rainy night vibes" : "It's raining out there",
      WeatherEffectType.fog => "Misty skies outside",
      WeatherEffectType.coldFrost => h < 12
          ? "Crisp cold morning"
          : (h >= 18 ? "Chilly night out there" : "It's cold out there"),
      WeatherEffectType.hotSun =>
        h >= 11 && h < 16 ? "Blazing hot noon" : "Warm sunny day out there",
      WeatherEffectType.partlyCloudy => h < 12
          ? "Soft cloudy morning"
          : (h >= 17 ? "Breezy cloudy evening" : "Mild cloudy afternoon"),
      WeatherEffectType.clearNight =>
        h >= 22 || h < 4 ? "Quiet starry night" : "Clear evening skies",
      WeatherEffectType.clearDay => switch (h) {
          >= 5 && < 8 => "Golden sunrise",
          >= 8 && < 12 => "Bright morning",
          >= 12 && < 16 => "Sunlit noon",
          >= 16 && < 18 => "Golden afternoon",
          >= 18 && < 20 => "Sunset glow",
          _ => "Good night",
        },
    };
  }

  String weatherFeeling([DateTime? now]) {
    final clock = now ?? DateTime.now();
    final temp = temperature.round();
    final place = cityName.isNotEmpty && cityName != 'Local Area'
        ? 'in $cityName'
        : 'nearby';
    return switch (effectType(clock)) {
      WeatherEffectType.snow =>
        "$temp°C $place • Fresh frost drifting down, keep the warm tracks playing",
      WeatherEffectType.thunderstorm =>
        "$temp°C $place • Thunder rolling outside — high energy inside",
      WeatherEffectType.rain =>
        "$temp°C $place • Raindrops on the glass — cozy melodies ready",
      WeatherEffectType.fog =>
        "$temp°C $place • Soft mist in the air — mellow lo-fi fits right in",
      WeatherEffectType.coldFrost =>
        "$temp°C $place • Cold breeze out there — warm acoustic queue",
      WeatherEffectType.hotSun =>
        "$temp°C $place • Sun at full brightness — feel the noon heat",
      WeatherEffectType.partlyCloudy =>
        "$temp°C $place • Cool clouds rolling past — easy listening",
      WeatherEffectType.clearNight =>
        "$temp°C $place • Clear night sky — smooth late-hour picks",
      WeatherEffectType.clearDay =>
        "$temp°C $place • Crisp clear skies — sunlit soundtrack queued",
    };
  }

  static (String, String, String) _timeContextForHour(int hour) {
    if (hour >= 5 && hour < 12) {
      return ('Morning', 'Good Morning', 'morning');
    }
    if (hour >= 12 && hour < 17) {
      return ('Afternoon', 'Good Afternoon', 'afternoon');
    }
    if (hour >= 17 && hour < 21) {
      return ('Evening', 'Good Evening', 'evening');
    }
    return ('Late Night', 'Late Night Vibes', 'late night');
  }

  /// Fine-grained clock bucket used by Soul AI time recommendations.
  static String fineTimeSlot(DateTime clock) {
    final h = clock.hour;
    if (h >= 5 && h < 8) return 'Early Morning';
    if (h >= 8 && h < 12) return 'Morning';
    if (h >= 12 && h < 15) return 'Noon';
    if (h >= 15 && h < 17) return 'Afternoon';
    if (h >= 17 && h < 20) return 'Evening';
    if (h >= 20 && h < 23) return 'Night';
    return 'Late Night';
  }
}
