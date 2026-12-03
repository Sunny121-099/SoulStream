import 'package:flutter/foundation.dart';

import '../models/weather_mood.dart';
import 'youtube_api_service.dart';

class RecommendationCopy extends ChangeNotifier {
  RecommendationCopy._();
  static final instance = RecommendationCopy._();

  int? _partOfDay;
  Map<String, String> _lines = const {};
  Map<String, String> _tracks = const {};

  static int _dayPart(DateTime now) {
    final day = DateTime.utc(now.year, now.month, now.day);
    final part = switch (now.hour) {
      >= 5 && < 12 => 1,
      >= 12 && < 17 => 2,
      >= 17 && < 22 => 3,
      _ => 0,
    };
    return day.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay * 4 + part;
  }

  static String? _line(Object? text) {
    if (text is! String) return null;
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) return null;
    return String.fromCharCodes(clean.runes.take(96));
  }

  void updateFromRanking(
    Object? copy,
    List<YouTubeVideoItem> tracks,
    DateTime clock,
  ) {
    if (copy is! Map) return;
    _partOfDay = _dayPart(clock);
    _lines = {
      for (final key in [
        'headline',
        'greeting',
        'soul',
        for (final key in ['mix', 'time', 'location', 'weather']) ...[
          key,
          '${key}_title',
        ],
      ])
        if (_line(copy[key]) case final value?) key: value,
    };
    final captions = copy['captions'];
    final lines = <String, String>{};
    final used = <String>{};
    if (captions is List) {
      for (final item in captions.take(8)) {
        if (item case {'index': final int index, 'line': final String line}
            when index >= 0 && index < tracks.length) {
          final caption = _line(line);
          if (caption != null && used.add(caption.toLowerCase())) {
            lines[tracks[index].videoId] = caption;
          }
        }
      }
    }
    _tracks = lines;
    notifyListeners();
  }

  void clear() {
    if (_partOfDay == null) return;
    _partOfDay = null;
    _lines = const {};
    _tracks = const {};
    notifyListeners();
  }

  String? _currentLine(String key, DateTime clock) =>
      _dayPart(clock) == _partOfDay ? _lines[key] : null;

  String headline(DateTime clock) =>
      _currentLine('headline', clock) ??
      _local(clock, const [
        ['After hours', 'Night sounds', 'The late set'],
        ['Morning light', 'A fresh start', 'The morning set'],
        ['Midday sounds', 'The afternoon set', 'A little interlude'],
        ['Evening glow', 'The evening set', 'Golden hour sounds'],
      ]);

  String greeting(DateTime clock, {WeatherEffectType? sky}) =>
      _currentLine('greeting', clock) ??
      (switch (sky) {
        WeatherEffectType.snow => 'Let the snow fall between songs.',
        WeatherEffectType.rain => 'A few good songs for a rainy window.',
        WeatherEffectType.thunderstorm => 'Let the music roll with the thunder.',
        WeatherEffectType.fog => 'Take the day a little slower in the mist.',
        _ => null,
      }) ??
      _local(clock, const [
        [
          'A softer soundtrack for later.',
          'Leave a little room for quiet.',
          'The day can slow down now.'
        ],
        [
          'Find a rhythm for the day ahead.',
          'Something warm to start with.',
          'Take the morning at your own pace.'
        ],
        [
          'Find something to carry you through the afternoon.',
          'Give the day a change of tempo.',
          'A few songs for the space in between.'
        ],
        [
          'Settle into the songs that fit tonight.',
          'A little music to end the day.',
          'Let the evening take its time.'
        ],
      ]);

  String soulGreeting(DateTime clock) =>
      _currentLine('soul', clock) ??
      [
        'A little company for the quiet hours.',
        'Start wherever the music takes you.',
        'Take a breath and find your next song.',
        'Settle in with something worth hearing.',
      ][_dayPart(clock) % 4];

  String sectionTitle(String key, DateTime clock) =>
      _currentLine('${key}_title', clock) ??
      (switch (key) {
        'time' => const [
            'Late-night set',
            'First light',
            'Midday break',
            'Afterglow'
          ],
        'location' => const [
            'Quiet corners',
            'Out and about',
            'Along the way',
            'A different route'
          ],
        'weather' => const [
            'Open windows',
            'A little air',
            'Room to breathe',
            'Soft skies'
          ],
        _ => const [
            'Night rotation',
            'A fresh mix',
            'The day in songs',
            'Evening rotation'
          ],
      })[_dayPart(clock) % 4];

  String section(String key, DateTime clock) =>
      _currentLine(key, clock) ??
      (switch (key) {
        'time' => const [
            'Let the last few hours linger.',
            'Ease into the day at your pace.',
            'Break up the day with a good chorus.',
            'A few songs for winding down.',
          ],
        'location' => const [
            'Music for the places in between.',
            'A good reason to take the scenic route.',
            'Find a soundtrack wherever you land.',
            'Take these along for the way home.',
          ],
        'weather' => const [
            'A little atmosphere for the night.',
            'A few songs to leave the window open for.',
            'A change of pace for the afternoon.',
            'Something to play as the light fades.',
          ],
        _ => const [
            'Old favourites and a few quiet discoveries.',
            'Start with something familiar and see where it goes.',
            'A few favourites with room for a surprise.',
            'Come back to a favourite or stay for something new.',
          ],
      })[_dayPart(clock) % 4];

  static String _local(DateTime clock, List<List<String>> selections) {
    final options = selections[_dayPart(clock) % 4];
    return options[(clock.day + clock.month) % options.length];
  }

  String track(
    YouTubeVideoItem item,
    int index, {
    DateTime? now,
    String seed = '',
    String shelf = '',
  }) {
    final clock = now ?? DateTime.now();
    final written =
        _dayPart(clock) == _partOfDay ? _tracks[item.videoId] : null;
    if (written != null) return written;
    final variation = _dayPart(clock) +
        index +
        shelf.codeUnits.fold<int>(
          0,
          (total, unit) => total + unit,
        );
    if (seed.isNotEmpty) {
      final title = String.fromCharCodes(seed.runes.take(42));
      final stems = [
        'A companion to',
        'A detour from',
        'In the orbit of',
        'A new thread from',
        'One to follow',
        'A close cousin to',
        'Another stop after',
        'A fresh turn from',
      ];
      return '${stems[variation % stems.length]} “$title”';
    }
    final artist = item.channelTitle;
    final lines = [
      'A moment with $artist.',
      'Give this one a little room.',
      'A change of pace from $artist.',
      'One to carry into the next hour.',
      'Spend a few minutes with $artist.',
      'A small detour for your queue.',
      'A place for $artist in the mix.',
      'A different sound for this moment.',
      'Save a moment for this one.',
      'A few minutes for “${item.title}”.',
      'Take $artist along for the ride.',
      'Hear where $artist takes this one.',
    ];
    return lines[variation % lines.length];
  }
}
