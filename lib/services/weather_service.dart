import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../models/weather_mood.dart';

class WeatherService {
  Future<WeatherData?> getCurrentWeather({
    required bool requestPermission,
    required bool Function() isEnabled,
  }) async {
    try {
      if (!isEnabled() || !await Geolocator.isLocationServiceEnabled()) {
        return null;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied &&
          requestPermission &&
          isEnabled()) {
        permission = await Geolocator.requestPermission();
      }
      if (!isEnabled() ||
          (permission != LocationPermission.whileInUse &&
              permission != LocationPermission.always)) {
        return null;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 5),
        ),
      );
      if (!isEnabled()) return null;

      final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': position.latitude.toStringAsFixed(2),
        'longitude': position.longitude.toStringAsFixed(2),
        'current_weather': 'true',
      });
      final response = await http.get(uri).timeout(const Duration(seconds: 5));
      if (!isEnabled() || response.statusCode != 200) return null;

      final data = jsonDecode(response.body);
      final weather = data['current_weather'];
      if (weather == null) return null;
      return WeatherData.fromWmoCode(
        temperature: (weather['temperature'] as num).toDouble(),
        code: (weather['weathercode'] as num).toInt(),
        cityName: 'Near you',
      );
    } catch (_) {
      return null;
    }
  }
}
