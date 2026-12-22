import '../models/lake_weather.dart';
import '../models/song.dart';
import 'session_discovery.dart';

/// No coordinates, weather reports or personal data are used in searches.
/// The two directions deliberately give the listener the final say.
enum WeatherSound {
  window('Acoustic soul', 'acoustic soul unplugged songs', -1),
  vinyl('Mellow R&B', 'mellow r&b chill singles', -1),
  dawn('Gentle folk', 'soft indie folk acoustic songs', -1),
  glow('Dream pop', 'dream pop mellow alternative songs', -1),
  fireside('Soft piano', 'piano ballad acoustic songs', -1),
  bright('Sunny indie', 'upbeat indie pop songs', 1),
  movement('Disco funk', 'disco funk dance singles', 1),
  openRoad('Guitar pop', 'upbeat indie guitar pop songs', 1),
  pulse('Night drive', 'synth pop electronic dance songs', 1);

  const WeatherSound(this.label, this.query, this.energy);
  final String label;
  final String query;
  final int energy;

  /// Unknown texture in a provider result is fine. Local substitutions
  /// need an explicit match to avoid relabelling unrelated chart music.
  List<Song> complement(Iterable<Song> candidates) =>
      candidates.where((song) => texture(song) == energy).take(12).toList();
}

typedef WeatherProgram = ({
  String scene,
  WeatherSound match,
  WeatherSound contrast,
});

WeatherProgram weatherProgram(
  LakeConditions conditions, {
  required int hour,
  required bool day,
}) {
  final evening = hour >= 17 && hour < 22;
  final morning = hour >= 5 && hour < 11;
  final night = hour >= 22 || hour < 5;
  return switch (conditions) {
    LakeConditions.rain => (
      scene: 'Rain',
      match: WeatherSound.window,
      contrast: WeatherSound.movement,
    ),
    LakeConditions.thunder => (
      scene: 'Thunder',
      match: WeatherSound.pulse,
      contrast: WeatherSound.fireside,
    ),
    LakeConditions.cold || LakeConditions.snow => (
      scene: conditions == LakeConditions.snow ? 'Snow' : 'Chilly air',
      match: WeatherSound.fireside,
      contrast: WeatherSound.openRoad,
    ),
    LakeConditions.fog => (
      scene: 'Mist',
      match: WeatherSound.glow,
      contrast: WeatherSound.bright,
    ),
    LakeConditions.wind => (
      scene: 'Wind',
      match: WeatherSound.openRoad,
      contrast: WeatherSound.dawn,
    ),
    LakeConditions.overcast => (
      scene: day ? 'Cloudy skies' : 'Cloudy night',
      match: day ? WeatherSound.dawn : WeatherSound.vinyl,
      contrast: WeatherSound.bright,
    ),
    LakeConditions.clear when day => (
      scene: 'Sunshine',
      match: WeatherSound.bright,
      contrast: WeatherSound.dawn,
    ),
    LakeConditions.clear => (
      scene: 'Clear night',
      match: WeatherSound.glow,
      contrast: WeatherSound.pulse,
    ),
    LakeConditions.neutral => (
      scene: night
          ? 'Late night'
          : morning
          ? 'Morning'
          : evening
          ? 'Evening'
          : 'Afternoon',
      match: night
          ? WeatherSound.vinyl
          : morning
          ? WeatherSound.dawn
          : evening
          ? WeatherSound.glow
          : WeatherSound.openRoad,
      contrast: night || evening
          ? WeatherSound.pulse
          : morning
          ? WeatherSound.bright
          : WeatherSound.window,
    ),
  };
}
