import 'dart:math' as math;

enum LakeDayPhase { dawn, day, dusk, night }

typedef SkyCoordinates = ({double latitude, double longitude});
typedef SkyBody = ({double altitude, double azimuth});

class LakeSky {
  const LakeSky({
    required this.phase,
    required this.daylight,
    required this.twilight,
    required this.east,
    required this.warmthTone,
    required this.ambient,
    required this.nightVisibility,
    this.solarAltitude,
    this.sun,
    this.moon,
  });

  final LakeDayPhase phase;
  final double daylight;
  final double twilight;
  final bool east;
  final double warmthTone;
  final double ambient;
  final double nightVisibility;
  /// Actual approximate solar altitude, only when a coordinate fix was used.
  final double? solarAltitude;
  final SkyBody? sun;
  final SkyBody? moon;

  static const preview = LakeSky(
    phase: LakeDayPhase.night, daylight: 0, twilight: 0, east: false,
    warmthTone: .5, ambient: 0, nightVisibility: 1,
  );

  static LakeSky at(
    DateTime clock, {
    SkyCoordinates? coordinates,
    DateTime? sunrise,
    DateTime? sunset,
  }) {
    final loc = coordinates;
    if (loc != null && loc.latitude.isFinite && loc.longitude.isFinite &&
        loc.latitude.abs() <= 90 && loc.longitude.abs() <= 180) {
      final days = clock.toUtc().millisecondsSinceEpoch / 86400000 + 2440587.5 - 2451545;
      // Local horizontal coordinates, north=0°, east=90°. This is a visual
      // approximation, not an ephemeris for navigation or observation.
      // Solar elements: https://aa.usno.navy.mil/faq/sun_approx
      // Lunar elements: https://www.stjarnhimlen.se/comp/ppcomp.html
      final solarAnomaly = _degrees(357.529 + .98560028 * days);
      final solarMean = _degrees(280.459 + .98564736 * days);
      final solarLon = solarMean + 1.915 * _sin(solarAnomaly) + .020 * _sin(2 * solarAnomaly);
      final sidereal = _degrees(280.46061837 + 360.98564736629 * days + loc.longitude);
      final obliquity = 23.439 - .00000036 * days;
      final sun = _horizontal(solarLon, 0, obliquity, sidereal, loc.latitude);
      final moon = _moon(days, solarAnomaly, solarMean, obliquity, sidereal, loc.latitude);
      return _fromLight(
        sun.body.altitude, sun.hourAngle < 0,
        warmthTone: .5 + .5 * _sin(sun.hourAngle),
        sun: sun.body, moon: moon,
      );
    }

    final localRise = sunrise?.toLocal();
    final localSet = sunset?.toLocal();
    final wall = clock.toLocal();
    var rise = 6 * 60.0;
    var set = 18 * 60.0;
    if (localRise != null && localSet != null &&
        _dayMatches(localRise, wall) && _dayMatches(localSet, wall)
        && localRise.isBefore(localSet)) {
      final r = _minute(localRise);
      final s = _minute(localSet);
      if (s > r + 1 && s - r < 1439) {
        rise = r;
        set = s;
      }
    }
    final now = _minute(wall);
    final east = now <= (rise + set) / 2;
    final dayLength = set - rise;
    final nightLength = 1440 - dayLength;
    final dayProgress = (now - rise) / dayLength;
    final nightProgress = ((now - set) % 1440) / nightLength;
    final altitude = dayProgress >= 0 && dayProgress < 1
        ? 62 * math.sin(math.pi * dayProgress)
        : -62 * math.sin(math.pi * nightProgress);
    // A neutral clock-only palette makes no claim about an actual body.
    return _fromLight(altitude, east,
      warmthTone: ((now - rise) / dayLength).clamp(0.0, 1.0));
  }

  static LakeSky _fromLight(
    double altitude, bool east, {required double warmthTone, SkyBody? sun, SkyBody? moon}
  ) {
    // Visual daylight is close to full well before the sun reaches its zenith;
    // hourly change continues in the body's position and local reflections.
    final lift = ((altitude + 7) / 43).clamp(0.0, 1.0);
    final highSun = ((altitude + 7) / 97).clamp(0.0, 1.0);
    final light = .82 * (lift * lift * (3 - 2 * lift)) + .18 * highSun;
    double ease(double x) {
      final value = x.clamp(0.0, 1.0);
      return value * value * (3 - 2 * value);
    }
    // The sun lights the atmosphere and its reflection before its disc is
    // visible. This is a continuous altitude response, never an hour preset.
    final twilight = ease((altitude + 9) / 12) * (1 - ease((altitude - 3) / 16));
    final ambient = .075 * (1 - (-altitude / 90).clamp(0.0, 1.0)) +
        .125 * twilight;
    final nightVisibility = ((-altitude - 3) / 10).clamp(0.0, 1.0);
    return LakeSky(
      phase: altitude < -8 ? LakeDayPhase.night
          : altitude >= 10 ? LakeDayPhase.day
          : east ? LakeDayPhase.dawn : LakeDayPhase.dusk,
      daylight: light,
      twilight: twilight,
      east: east,
      warmthTone: warmthTone,
      ambient: ambient,
      nightVisibility: nightVisibility,
      solarAltitude: sun?.altitude,
      sun: sun != null && sun.altitude > .2 ? sun : null,
      moon: moon != null && moon.altitude > .2 ? moon : null,
    );
  }
}

bool _dayMatches(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
double _minute(DateTime t) => t.hour * 60.0 + t.minute + t.second / 60;
double _degrees(double value) => value % 360;
double _radians(double value) => value * math.pi / 180;
double _toDegrees(double value) => value * 180 / math.pi;
double _sin(double degrees) => math.sin(_radians(degrees));
double _cos(double degrees) => math.cos(_radians(degrees));

({SkyBody body, double hourAngle}) _horizontal(
  double longitude, double latitude, double obliquity,
  double sidereal, double observerLatitude,
) {
  final x = _cos(longitude) * _cos(latitude);
  final eclipticY = _sin(longitude) * _cos(latitude);
  final eclipticZ = _sin(latitude);
  final y = eclipticY * _cos(obliquity) - eclipticZ * _sin(obliquity);
  final z = eclipticY * _sin(obliquity) + eclipticZ * _cos(obliquity);
  final ra = _toDegrees(math.atan2(y, x));
  final declination = _toDegrees(math.atan2(z, math.sqrt(x * x + y * y)));
  final hourAngle = _degrees(sidereal - ra + 180) - 180;
  final east = -_cos(declination) * _sin(hourAngle);
  final north = _sin(declination) * _cos(observerLatitude) -
      _cos(declination) * _sin(observerLatitude) * _cos(hourAngle);
  final up = _sin(declination) * _sin(observerLatitude) +
      _cos(declination) * _cos(observerLatitude) * _cos(hourAngle);
  return (
    body: (
      altitude: _toDegrees(math.asin(up.clamp(-1.0, 1.0))),
      azimuth: _degrees(_toDegrees(math.atan2(east, north))),
    ),
    hourAngle: hourAngle,
  );
}

SkyBody _moon(double days, double solarAnomaly, double solarMean,
    double obliquity, double sidereal, double latitude) {
  final d = days + 1.5; // The orbital element epoch is 2000 Jan 0.0.
  final node = _degrees(125.1228 - .0529538083 * d);
  final perigee = _degrees(318.0634 + .1643573223 * d);
  const inclination = 5.1454;
  const eccentricity = .054900;
  final anomaly = _degrees(115.3654 + 13.0649929509 * d);
  final mean = _radians(anomaly);
  final eccentric = mean + eccentricity * math.sin(mean) *
      (1 + eccentricity * math.cos(mean));
  final xv = math.cos(eccentric) - eccentricity;
  final yv = math.sqrt(1 - eccentricity * eccentricity) * math.sin(eccentric);
  final argument = _toDegrees(math.atan2(yv, xv)) + perigee;
  final x = _cos(node) * _cos(argument) -
      _sin(node) * _sin(argument) * _cos(inclination);
  final y = _sin(node) * _cos(argument) +
      _cos(node) * _sin(argument) * _cos(inclination);
  final z = _sin(argument) * _sin(inclination);
  final elongation = node + perigee + anomaly - solarMean;
  final lunarLongitude = _toDegrees(math.atan2(y, x)) -
      1.274 * _sin(anomaly - 2 * elongation) +
      .658 * _sin(2 * elongation) - .186 * _sin(solarAnomaly);
  final lunarLatitude = _toDegrees(math.atan2(z, math.sqrt(x * x + y * y))) -
      .173 * _sin(perigee + anomaly - 2 * elongation);
  final body = _horizontal(lunarLongitude, lunarLatitude, obliquity, sidereal, latitude).body;
  final distanceEarthRadii = 60.2666 * math.sqrt(xv * xv + yv * yv);
  final parallax = _toDegrees(math.asin(_cos(body.altitude) / distanceEarthRadii));
  return (altitude: body.altitude - parallax, azimuth: body.azimuth);
}

/// Amount of optical diffusion for the already available weather report.
double lakeCloudHaze({int? weatherCode, int? cloudCover}) {
  final coverage = (cloudCover ?? 0).clamp(0, 100) / 100;
  final minimum = switch (weatherCode ?? 0) {
    2 => .25,
    >= 3 => .86,
    _ => 0.0,
  };
  return math.max(minimum, coverage);
}

double lakeDirectLight(double haze) =>
    math.pow(1 - haze.clamp(0.0, 1.0), 2.4).toDouble();

/// Tile traversal in banner widths. A full cycle is periodic, and wraps only
/// after the entire silhouette has left the frame on the right.
double lakeCloudOffset({
  required double initial,
  required double width,
  required int turns,
  required double elapsed,
}) {
  const margin = .025;
  final left = -width - margin;
  final distance = 1 + width + 2 * margin;
  return left + (initial - left + (elapsed % 1) * turns * distance) % distance;
}
