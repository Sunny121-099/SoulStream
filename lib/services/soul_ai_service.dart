import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/weather_mood.dart';

/// Structured AI prompt & query plan returned for the 4 Soul tab shelves.
class SoulSectionPlan {
  final String title;
  final String subtitle;
  final String reason;
  final String query;

  const SoulSectionPlan({
    required this.title,
    required this.subtitle,
    required this.reason,
    required this.query,
  });
}

class SoulAiRecommendationPlan {
  final String aiSource;
  final String promptSummary;
  final SoulSectionPlan blendedMix;
  final SoulSectionPlan timeSection;
  final SoulSectionPlan locationSection;
  final SoulSectionPlan weatherTimeSection;

  const SoulAiRecommendationPlan({
    required this.aiSource,
    required this.promptSummary,
    required this.blendedMix,
    required this.timeSection,
    required this.locationSection,
    required this.weatherTimeSection,
  });
}

/// Coordinates Soul AI recommendations across Time, Location, Weather x Time,
/// and the combined 3-factor Soul Mix. Uses Gemini directly when the user or build
/// supplies a Gemini API key, and otherwise runs an offline-resilient smart AI
/// context synthesizer seeded by the listener's taste profile.
class SoulAiService extends ChangeNotifier {
  SoulAiService._() {
    ready = _load();
  }

  static final SoulAiService instance = SoulAiService._();

  static const _geminiKeyPref = 'soul_ai_gemini_api_key_v1';
  static const _buildTimeKey =
      String.fromEnvironment('SOULSTREAM_GEMINI_KEY');
  static const _geminiEndpoint =
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent';

  late final Future<void> ready;
  String _storedKey = '';

  String get effectiveGeminiKey =>
      _storedKey.trim().isNotEmpty ? _storedKey.trim() : _buildTimeKey.trim();

  bool get hasGeminiKey => effectiveGeminiKey.isNotEmpty;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _storedKey = prefs.getString(_geminiKeyPref) ?? '';
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setGeminiKey(String value) async {
    await ready;
    final clean = value.trim();
    _storedKey = clean;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (clean.isEmpty) {
        await prefs.remove(_geminiKeyPref);
      } else {
        await prefs.setString(_geminiKeyPref, clean);
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<SoulAiRecommendationPlan> curate({
    required WeatherData weather,
    required DateTime clock,
    required WeatherEffectType effect,
    required List<String> favoriteArtists,
    required List<String> topTrackTitles,
  }) async {
    await ready;
    final fallback = buildContextualPlan(
      weather: weather,
      clock: clock,
      effect: effect,
      favoriteArtists: favoriteArtists,
      topTrackTitles: topTrackTitles,
    );

    final key = effectiveGeminiKey;
    if (key.isEmpty) {
      return fallback;
    }

    try {
      final aiPlan = await _askGemini(
        apiKey: key,
        weather: weather,
        clock: clock,
        effect: effect,
        favoriteArtists: favoriteArtists,
        topTrackTitles: topTrackTitles,
        baseline: fallback,
      );
      if (aiPlan != null) return aiPlan;
    } catch (_) {}
    return fallback;
  }

  /// Deterministic multi-factor curation engine combining exact hour bucket,
  /// detected GPS place category, Weather x Time intersection, and user taste.
  SoulAiRecommendationPlan buildContextualPlan({
    required WeatherData weather,
    required DateTime clock,
    required WeatherEffectType effect,
    required List<String> favoriteArtists,
    required List<String> topTrackTitles,
  }) {
    final slot = WeatherData.fineTimeSlot(clock);
    final isDay = weather.isDaytimeAt(clock);
    final place = weather.placeType;
    final city = weather.cityName.trim().isNotEmpty &&
            weather.cityName != 'Local Area'
        ? weather.cityName
        : 'your area';
    final temp = weather.temperature.round();
    final tasteArtist =
        favoriteArtists.isNotEmpty ? favoriteArtists.first.trim() : '';
    final tasteSeed = tasteArtist.isNotEmpty ? tasteArtist : 'Arijit Singh';
    final favTrackNote = topTrackTitles.isNotEmpty
        ? 'Inspired by "${topTrackTitles.first}"'
        : 'Tuned to $tasteSeed & your favorites';

    final timeDescriptor = switch (slot) {
      'Early Morning' => (
          subtitle: '$slot • ${clock.hour.toString().padLeft(2, '0')}:${clock.minute.toString().padLeft(2, '0')} dawn light',
          reason: 'Gentle sunrise acoustics to ease you into the day around $tasteSeed.',
          query: 'early morning calm acoustic soft hindi indie $tasteArtist',
        ),
      'Morning' => (
          subtitle: '$slot • Fresh start vibe',
          reason: 'Crisp upbeat melodies to kickstart your morning queue.',
          query: 'fresh morning feel good acoustic pop hindi $tasteArtist',
        ),
      'Noon' => (
          subtitle: '$slot • Peak daylight energy',
          reason: 'Bright high-energy rhythms matching the midday pace.',
          query: 'midday upbeat pop feel good hits $tasteArtist',
        ),
      'Afternoon' => (
          subtitle: '$slot • Easy daytime flow',
          reason: 'Smooth afternoon grooves to keep focus and mood effortless.',
          query: 'afternoon chill indie pop road trip $tasteArtist',
        ),
      'Evening' => (
          subtitle: '$slot • Golden hour unwind',
          reason: 'Warm sunset chords and soulful vocals as the evening settles.',
          query: 'sunset evening romantic acoustic chill hindi $tasteArtist',
        ),
      'Night' => (
          subtitle: '$slot • After-dark lounge',
          reason: 'Deep silky hooks and mellow night grooves for winding down.',
          query: 'night drive chill soulful romantic hits $tasteArtist',
        ),
      _ => (
          subtitle: '$slot • Midnight stillness',
          reason: 'Dreamy late-night reverb, lofi, and intimate unplugged tracks.',
          query: 'late night lofi soft slow reverb acoustic $tasteArtist',
        ),
    };

    final locationDescriptor = switch (place) {
      WeatherPlaceType.beach => (
          title: 'Around You • Coastal / Beach',
          reason: 'Detected shoreline atmosphere near $city — Soul AI picked breezy coastal grooves & sunset acoustic waves.',
          query: 'beach sunset tropical chill acoustic wave vibe $tasteArtist',
        ),
      WeatherPlaceType.mountain => (
          title: 'Around You • Mountain / Highland',
          reason: 'Detected highland terrain near $city — Soul AI selected airy mountain folk, unplugged guitars & open-sky anthems.',
          query: 'mountain travel folk indie unplugged acoustic $tasteArtist',
        ),
      WeatherPlaceType.lake => (
          title: 'Around You • Lakeside Waters',
          reason: 'Detected calm waterfront near $city — Soul AI matched shimmering ripples with serene acoustic & ambient tracks.',
          query: 'lakeside calm ambient peaceful acoustic instrumental $tasteArtist',
        ),
      WeatherPlaceType.forest => (
          title: 'Around You • Forest & Trails',
          reason: 'Detected woodland greenery near $city — Soul AI recommends earthy indie folk & organic acoustic warmth.',
          query: 'forest nature earthy indie folk acoustic $tasteArtist',
        ),
      WeatherPlaceType.park => (
          title: 'Around You • Park & Garden',
          reason: 'Detected open park greenery in $city — Soul AI queued breezy outdoor stroll & acoustic indie favorites.',
          query: 'park walk sunny indie acoustic feel good $tasteArtist',
        ),
      WeatherPlaceType.cafe => (
          title: 'Around You • Cafe & Hangout',
          reason: 'Detected cafe / urban lounge near $city — Soul AI pairs warm espresso jazz, acoustic indie & mellow lo-fi.',
          query: 'coffee shop cafe acoustic jazz chill lofi $tasteArtist',
        ),
      WeatherPlaceType.countryside => (
          title: 'Around You • Open Countryside',
          reason: 'Detected quiet open fields near $city — Soul AI picked wide-road travel songs & nostalgic folk melodies.',
          query: 'long drive countryside road trip indie hindi $tasteArtist',
        ),
      WeatherPlaceType.city => (
          title: city == 'your area'
              ? 'Around You • Cityscape'
              : 'Around You • $city Cityscape',
          reason: 'Detected urban pulse in $city — Soul AI blends skyline R&B, modern Hindi pop & sleek synth grooves.',
          query: 'urban city drive modern pop chill r&b $tasteArtist',
        ),
    };

    final weatherTimeDescriptor = switch ((effect, isDay)) {
      (WeatherEffectType.rain, false) => (
          title: 'Rainy $slot',
          subtitle: '$temp°C Rain at night • Cozy inside',
          reason: 'Night rain calls for slow acoustic drops, nostalgic Bollywood rain classics & midnight lofi.',
          query: 'rainy night romantic slow lofi bollywood acoustic $tasteArtist',
        ),
      (WeatherEffectType.rain, true) => (
          title: 'Rainy $slot',
          subtitle: '$temp°C Daytime drizzle • Fresh air',
          reason: 'Daytime showers pair with crisp coffeehouse indie and upbeat monsoon melodies.',
          query: 'monsoon rainy day cozy acoustic indie hindi $tasteArtist',
        ),
      (WeatherEffectType.thunderstorm, false) => (
          title: 'Stormy $slot',
          subtitle: '$temp°C Lightning night • High drama',
          reason: 'Electric midnight thunder matched with deep atmospheric synthwave & dramatic vocals.',
          query: 'midnight storm dark synthwave atmospheric electronic $tasteArtist',
        ),
      (WeatherEffectType.thunderstorm, true) => (
          title: 'Stormy $slot',
          subtitle: '$temp°C Daytime storm • Bold energy',
          reason: 'Heavy storm clouds during the day call for cinematic rock, bass & intense indie.',
          query: 'dramatic storm atmospheric rock electronic anthem $tasteArtist',
        ),
      (WeatherEffectType.snow, false) => (
          title: 'Snowy $slot',
          subtitle: '$temp°C Winter snowfall night • Warm hearth',
          reason: 'Quiet falling snow at night paired with warm fireside piano and soft winter ballads.',
          query: 'snowy night warm fireplace acoustic piano ambient $tasteArtist',
        ),
      (WeatherEffectType.snow, true) => (
          title: 'Snowy $slot',
          subtitle: '$temp°C Bright snowfall • Crisp frost',
          reason: 'Sunlit winter snowfall balanced with glistening folk and uplifting cozy acoustic hits.',
          query: 'winter snow day cozy indie acoustic warmth $tasteArtist',
        ),
      (WeatherEffectType.fog, false) => (
          title: 'Misty $slot',
          subtitle: '$temp°C Foggy night • Dreamy haze',
          reason: 'Late fog wrapped around quiet streets — ethereal ambient beats and soft vocals.',
          query: 'misty foggy night ethereal lofi ambient chill $tasteArtist',
        ),
      (WeatherEffectType.fog, true) => (
          title: 'Misty $slot',
          subtitle: '$temp°C Morning mist • Mellow calm',
          reason: 'Cool daytime haze fits warm lo-fi guitar, flute fusion, and unhurried indie.',
          query: 'misty morning calm acoustic lofi chill $tasteArtist',
        ),
      (WeatherEffectType.coldFrost, false) => (
          title: 'Chilly $slot',
          subtitle: '$temp°C Cold night breeze • Sweater weather',
          reason: 'Cold night air matched with rich soulful ballads and comforting acoustic warmth.',
          query: 'cold winter night cozy romantic acoustic ballads $tasteArtist',
        ),
      (WeatherEffectType.coldFrost, true) => (
          title: 'Crisp Cold $slot',
          subtitle: '$temp°C Chilly outside • Cozy queue',
          reason: 'Cool chilly air during the day pairs well with warm acoustic pop and feel-good classics.',
          query: 'chilly winter morning warm acoustic indie pop $tasteArtist',
        ),
      (WeatherEffectType.hotSun, _) => (
          title: 'Blazing $slot Sun',
          subtitle: '$temp°C Full sunshine • High warmth',
          reason: 'Intense bright heat matched with tropical bounce, breezy Afro-pop & refreshing upbeat tracks.',
          query: 'hot sunny summer tropical upbeat feel good dance $tasteArtist',
        ),
      (WeatherEffectType.partlyCloudy, false) => (
          title: 'Cloudy $slot',
          subtitle: '$temp°C Breezy night clouds',
          reason: 'Drifting clouds after dusk match smooth late-evening chill and dreamy synth pop.',
          query: 'cloudy evening night dream pop chill r&b $tasteArtist',
        ),
      (WeatherEffectType.partlyCloudy, true) => (
          title: 'Cloudy $slot',
          subtitle: '$temp°C Soft cloud shade',
          reason: 'Mild cloud cover lets effortless indie pop, road trip acoustic, and acoustic covers shine.',
          query: 'cloudy afternoon breezy indie acoustic chill $tasteArtist',
        ),
      (WeatherEffectType.clearNight, _) => (
          title: 'Starlit $slot',
          subtitle: '$temp°C Clear sky at night',
          reason: 'Clear starry night above $city calls for weightless midnight synth and velvet vocals.',
          query: 'clear starry night chill synthwave acoustic $tasteArtist',
        ),
      (WeatherEffectType.clearDay, _) => (
          title: 'Sunny $slot',
          subtitle: '$temp°C Clear blue sky',
          reason: 'Bright clear skies pair with vibrant uplifting choruses and golden acoustic rhythms.',
          query: 'clear sunny day uplifting acoustic pop feel good $tasteArtist',
        ),
    };

    final mixQuery =
        '${slot.toLowerCase()} ${weather.conditionName.split('/').first.trim().toLowerCase()} '
        '${place.label.toLowerCase()} $tasteSeed soulful mix';

    return SoulAiRecommendationPlan(
      aiSource: 'Soul AI • Contextual Synthesizer',
      promptSummary:
          'Asked Soul AI for $slot + ${place.label} ($city) + ${weather.conditionName} ($temp°C) • $favTrackNote',
      blendedMix: SoulSectionPlan(
        title: 'Soul Mix for You',
        subtitle: '$slot • ${place.label} • $temp°C ${weather.conditionName}',
        reason:
            '3-way AI fusion blending $slot pacing, ${place.label} surroundings in $city, and ${weatherTimeDescriptor.title.toLowerCase()} vibes.',
        query: mixQuery.trim(),
      ),
      timeSection: SoulSectionPlan(
        title: 'Time • $slot',
        subtitle: timeDescriptor.subtitle,
        reason: timeDescriptor.reason,
        query: timeDescriptor.query.trim(),
      ),
      locationSection: SoulSectionPlan(
        title: locationDescriptor.title,
        subtitle:
            '${city == 'your area' ? 'Your Area' : city} • Detected atmosphere',
        reason: locationDescriptor.reason,
        query: locationDescriptor.query.trim(),
      ),
      weatherTimeSection: SoulSectionPlan(
        title: weatherTimeDescriptor.title,
        subtitle: weatherTimeDescriptor.subtitle,
        reason: weatherTimeDescriptor.reason,
        query: weatherTimeDescriptor.query.trim(),
      ),
    );
  }

  Future<SoulAiRecommendationPlan?> _askGemini({
    required String apiKey,
    required WeatherData weather,
    required DateTime clock,
    required WeatherEffectType effect,
    required List<String> favoriteArtists,
    required List<String> topTrackTitles,
    required SoulAiRecommendationPlan baseline,
  }) async {
    final slot = WeatherData.fineTimeSlot(clock);
    final dayLabel = weather.isDaytimeAt(clock) ? 'Daytime' : 'Nighttime';
    final place = weather.placeType;
    final artists = favoriteArtists.take(4).join(', ');
    final songs = topTrackTitles.take(4).join(', ');
    final prompt = '''
You are SoulStream's personal music AI curator.
Given this real-time listener snapshot:
- Time window: $slot ($dayLabel, ${clock.hour}:${clock.minute.toString().padLeft(2, '0')})
- Detected place: ${place.label} in ${weather.cityName}
- Weather now: ${weather.conditionName} (${weather.temperature.round()}°C, ${effect.name})
- Favorite artists: ${artists.isEmpty ? 'Varied' : artists}
- Repeated loved songs: ${songs.isEmpty ? 'None yet' : songs}

Provide JSON ONLY (no markdown fences) with 4 tailored keys: "mix", "time", "location", "weather_time".
Remember: weather recommendations MUST reflect weather combined with $dayLabel/$slot (e.g., rain at night differs from rain in morning).
Each key must be an object with:
- "title": short headline (max 34 chars)
- "reason": 1 warm conversational sentence explaining why Soul AI recommends this right now (max 110 chars)
- "query": clean YouTube Music search query (4-7 words)
''';

    final uri = Uri.parse('$_geminiEndpoint?key=$apiKey');
    final resp = await http
        .post(
          uri,
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': prompt}
                ]
              }
            ],
            'generationConfig': {
              'temperature': 0.75,
              'responseMimeType': 'application/json',
            },
          }),
        )
        .timeout(const Duration(seconds: 7));

    if (resp.statusCode != 200) return null;
    final outer = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final candidates = outer['candidates'] as List<dynamic>? ?? const [];
    if (candidates.isEmpty) return null;
    final parts = ((candidates.first as Map<String, dynamic>)['content']
            as Map<String, dynamic>?)?['parts'] as List<dynamic>? ??
        const [];
    if (parts.isEmpty) return null;
    final text = (parts.first as Map<String, dynamic>)['text']?.toString() ?? '';
    final cleaned = text
        .replaceAll(RegExp(r'^```json\s*|\s*```$', multiLine: true), '')
        .trim();
    final parsed = jsonDecode(cleaned) as Map<String, dynamic>;

    SoulSectionPlan parseSection(String key, SoulSectionPlan fallback) {
      final raw = parsed[key];
      if (raw is! Map<String, dynamic>) return fallback;
      final title = raw['title']?.toString().trim();
      final reason = raw['reason']?.toString().trim();
      final query = raw['query']?.toString().trim();
      return SoulSectionPlan(
        title: title != null && title.isNotEmpty ? title : fallback.title,
        subtitle: fallback.subtitle,
        reason: reason != null && reason.isNotEmpty ? reason : fallback.reason,
        query: query != null && query.isNotEmpty ? query : fallback.query,
      );
    }

    return SoulAiRecommendationPlan(
      aiSource: 'Soul AI • Gemini Curated',
      promptSummary:
          'Asked Gemini AI about $slot + ${place.label} (${weather.cityName}) + ${weather.conditionName} ($dayLabel)',
      blendedMix: parseSection('mix', baseline.blendedMix),
      timeSection: parseSection('time', baseline.timeSection),
      locationSection: parseSection('location', baseline.locationSection),
      weatherTimeSection:
          parseSection('weather_time', baseline.weatherTimeSection),
    );
  }
}
