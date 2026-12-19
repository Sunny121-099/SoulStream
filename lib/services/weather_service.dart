import 'dart:convert';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import '../models/weather_mood.dart';
import '../models/lake_sky.dart';

class WeatherService {
  static const double defaultLat = 24.8333;
  static const double defaultLon = 92.7789;

  // Reuse a coarse copy of the opted-in weather fix for this foreground scene.
  // It is only kept in memory, not included in the weather cache or telemetry.
  ({SkyCoordinates value, DateTime measured})? _sceneFix;
  SkyCoordinates? get sceneCoordinates {
    final fix = _sceneFix;
    if (fix == null) return null;
    final age = DateTime.now().difference(fix.measured);
    return age.isNegative || age > const Duration(hours: 6) ? null : fix.value;
  }

  void clearSceneCoordinates() => _sceneFix = null;

  static const _surfaceMetrics =
      'relative_humidity_2m,wind_speed_10m,dew_point_2m,pressure_msl,visibility';

  Future<Map<WeatherMetric, num>> _airQuality(Position position) async {
    try {
      final response = await http
          .get(Uri.https(
            'air-quality-api.open-meteo.com',
            '/v1/air-quality',
            {
              'latitude': position.latitude.toStringAsFixed(1),
              'longitude': position.longitude.toStringAsFixed(1),
              'current': 'us_aqi,uv_index',
            },
          ))
          .timeout(const Duration(seconds: 3));
      if (response.statusCode == 200) {
        final current = jsonDecode(response.body)['current'];
        if (current is Map) return WeatherMetric.read(current);
      }
    } catch (_) {}
    return const {};
  }

  Future<({String condition, bool highland, String? hint})?>
      getListeningWeather() async {
    try {
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return null;
      }
      final position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 4)));
      final air = _airQuality(position);
      final response = await http
          .get(Uri.https(
            'api.open-meteo.com',
            '/v1/forecast',
            {
              'latitude': position.latitude.toStringAsFixed(1),
              'longitude': position.longitude.toStringAsFixed(1),
              'current': 'weather_code,temperature_2m,$_surfaceMetrics',
            },
          ))
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body);
      final current = data['current'];
      final weather = WeatherData.fromWmoCode(
        temperature: (current['temperature_2m'] as num).toDouble(),
        code: current['weather_code'] as int,
        cityName: '',
      );
      return (
        condition: weather.conditionName,
        highland: (data['elevation'] as num? ?? 0) >= 1400,
        hint: WeatherMetric.listeningHint({
          ...WeatherMetric.read(current as Map),
          ...await air,
        })
      );
    } catch (_) {
      return null;
    }
  }

  Future<WeatherData?> getDetailedWeather(
      {bool promptPermission = false}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && promptPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return null;
      }
      Position? pos = await Geolocator.getLastKnownPosition();
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.low,
            timeLimit: Duration(seconds: 5),
          ),
        );
      } catch (_) {
        if (pos == null) rethrow;
      }

      _sceneFix = (
        value: (
          latitude: (pos.latitude * 100).round() / 100,
          longitude: (pos.longitude * 100).round() / 100,
        ),
        measured: pos.timestamp,
      );
      final geoFuture = _reverseGeocode(pos.latitude, pos.longitude);
      final air = _airQuality(pos);
      final weatherUri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': pos.latitude.toStringAsFixed(3),
        'longitude': pos.longitude.toStringAsFixed(3),
        'current':
            'temperature_2m,apparent_temperature,weather_code,is_day,cloud_cover,$_surfaceMetrics',
        'daily': 'sunrise,sunset',
        'timezone': 'auto',
      });
      final weatherResp =
          await http.get(weatherUri).timeout(const Duration(seconds: 6));
      final geo = await geoFuture;
      if (weatherResp.statusCode != 200) return null;

      final data = jsonDecode(weatherResp.body) as Map<String, dynamic>;
      final current = data['current'] as Map<String, dynamic>?;
      if (current == null) return null;

      final elevation = (data['elevation'] as num?)?.toDouble();
      final daily = data['daily'] as Map<String, dynamic>?;
      final sunrise = DateTime.tryParse(
          (daily?['sunrise'] as List?)?.firstOrNull?.toString() ?? '');
      final sunset = DateTime.tryParse(
          (daily?['sunset'] as List?)?.firstOrNull?.toString() ?? '');

      final placeType = geo.placeType ??
          ((elevation ?? 0) >= 1100
              ? WeatherPlaceType.mountain
              : WeatherPlaceType.city);

      return WeatherData.fromWmoCode(
        temperature: (current['temperature_2m'] as num).toDouble(),
        apparentTemperature:
            (current['apparent_temperature'] as num?)?.toDouble(),
        code: (current['weather_code'] as num).toInt(),
        cloudCover: (current['cloud_cover'] as num?)?.toInt() ?? 0,
        windSpeed: (current['wind_speed_10m'] as num?)?.toDouble() ?? 0,
        isDay: (current['is_day'] as num?)?.toInt() == 1,
        elevation: elevation,
        placeType: placeType,
        cityName: geo.city,
        sunrise: sunrise,
        sunset: sunset,
        metrics: {...WeatherMetric.read(current), ...await air},
      );
    } catch (_) {
      return null;
    }
  }

  Future<({String city, WeatherPlaceType? placeType})> _reverseGeocode(
      double lat, double lon) async {
    try {
      final geoUri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'format': 'jsonv2',
        'lat': lat.toStringAsFixed(4),
        'lon': lon.toStringAsFixed(4),
        'zoom': '14',
        'addressdetails': '1',
      });
      final resp = await http.get(geoUri, headers: {
        'User-Agent': 'SoulStreamApp/1.0',
      }).timeout(const Duration(seconds: 5));
      if (resp.statusCode != 200) {
        return (city: 'Local Area', placeType: null);
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final address = data['address'] as Map<String, dynamic>? ?? const {};
      final city = (address['city'] ??
              address['town'] ??
              address['suburb'] ??
              address['village'] ??
              address['county'] ??
              address['state'] ??
              'Local Area')
          .toString();

      final blob = [
        data['category'],
        data['type'],
        data['addresstype'],
        address['amenity'],
        address['shop'],
        address['natural'],
        address['leisure'],
        address['water'],
        address['tourism'],
        address['road'],
        data['display_name'],
      ].whereType<Object>().map((e) => e.toString().toLowerCase()).join(' ');

      WeatherPlaceType? place;
      if (RegExp(r'beach|coast|bay|sea|ocean|harbour|shore').hasMatch(blob)) {
        place = WeatherPlaceType.beach;
      } else if (RegExp(r'lake|river|pond|reservoir|lagoon|canal')
          .hasMatch(blob)) {
        place = WeatherPlaceType.lake;
      } else if (RegExp(r'peak|mountain|ridge|hill|valley|alpine|cliff')
          .hasMatch(blob)) {
        place = WeatherPlaceType.mountain;
      } else if (RegExp(r'cafe|coffee|bistro|bakery|lounge|tea')
          .hasMatch(blob)) {
        place = WeatherPlaceType.cafe;
      } else if (RegExp(r'park|garden|botanical|lawn|playground')
          .hasMatch(blob)) {
        place = WeatherPlaceType.park;
      } else if (RegExp(r'forest|wood|nature|reserve|trail').hasMatch(blob)) {
        place = WeatherPlaceType.forest;
      } else if (address['village'] != null || address['hamlet'] != null) {
        place = WeatherPlaceType.countryside;
      } else if (address['city'] != null ||
          address['town'] != null ||
          address['suburb'] != null) {
        place = WeatherPlaceType.city;
      }
      return (city: city, placeType: place);
    } catch (_) {
      return (city: 'Local Area', placeType: null);
    }
  }

  Future<WeatherData> getCurrentWeather() async {
    double lat = defaultLat;
    double lon = defaultLon;

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (serviceEnabled) {
        LocationPermission permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always) {
          Position pos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: Duration(seconds: 5),
            ),
          );
          lat = pos.latitude;
          lon = pos.longitude;
        }
      }
    } catch (_) {
      // Fallback to default Silchar coordinates on any error
    }

    String cityName = "Local Area";
    try {
      final geoUri = Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lon');
      final geoResp = await http.get(geoUri, headers: {
        'User-Agent': 'SoulStreamApp/1.0',
      }).timeout(const Duration(seconds: 5));

      if (geoResp.statusCode == 200) {
        final data = jsonDecode(geoResp.body);
        final address = data['address'];
        if (address != null) {
          cityName = address['city'] ??
              address['town'] ??
              address['village'] ??
              address['county'] ??
              address['state'] ??
              "Local Area";
        }
      }
    } catch (_) {
      // Fallback to "Local Area"
    }

    try {
      final weatherUri = Uri.parse(
          'https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current_weather=true');
      final weatherResp =
          await http.get(weatherUri).timeout(const Duration(seconds: 5));

      if (weatherResp.statusCode == 200) {
        final data = jsonDecode(weatherResp.body);
        final currentWeather = data['current_weather'];
        if (currentWeather != null) {
          final double temp = (currentWeather['temperature'] as num).toDouble();
          final int code = (currentWeather['weathercode'] as num).toInt();

          return WeatherData.fromWmoCode(
            temperature: temp,
            code: code,
            cityName: cityName,
          );
        }
      }
    } catch (_) {
      // Fallback to default weather if Open-Meteo fails
    }

    return WeatherData.fromWmoCode(
      temperature: 25.0,
      code: 1,
      cityName: cityName,
      isFallback: true,
    );
  }
}
