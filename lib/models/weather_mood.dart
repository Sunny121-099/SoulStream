import 'package:flutter/material.dart';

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
  });

  /// Maps WMO weather codes and current hour into a tailored mood profile.
  factory WeatherData.fromWmoCode({
    required double temperature,
    required int code,
    required String cityName,
    DateTime? now,
    bool isFallback = false,
  }) {
    final hour = (now ?? DateTime.now()).hour;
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
    );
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
}
