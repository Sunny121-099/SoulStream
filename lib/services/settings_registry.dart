import 'dart:async';
import 'package:flutter/widgets.dart';

enum SettingsCategory {
  playback('Playback'),
  contentPreferences('Content Preferences'),
  appearance('Appearance'),
  sources('Sources'),
  downloads('Downloads'),
  storage('Storage'),
  haptics('Feel & Haptics'),
  recommendations('Recommendations'),
  misc('Miscellaneous');

  const SettingsCategory(this.label);

  final String label;
}

class SettingsControlEntry {
  const SettingsControlEntry({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.category,
    this.synonyms = const <String>[],
    this.specNumber,
  });

  final String id;
  final String title;
  final String subtitle;
  final SettingsCategory category;
  final List<String> synonyms;
  final int? specNumber;

  int matchScore(String rawQuery) {
    final query = rawQuery.trim().toLowerCase();
    if (query.isEmpty) return 0;

    final titleLower = title.toLowerCase();
    final subtitleLower = subtitle.toLowerCase();
    final categoryLower = category.label.toLowerCase();

    if (titleLower == query) return 100;
    if (titleLower.startsWith(query)) return 85;
    if (titleLower.contains(query)) return 70;

    for (final synonym in synonyms) {
      final synLower = synonym.toLowerCase();
      if (synLower == query) return 80;
      if (synLower.startsWith(query)) return 65;
      if (synLower.contains(query)) return 55;
    }

    if (subtitleLower.contains(query)) return 40;
    if (categoryLower.contains(query)) return 25;

    final tokens = query
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList(growable: false);
    if (tokens.length > 1) {
      final haystack =
          '$titleLower $subtitleLower $categoryLower ${synonyms.join(' ').toLowerCase()}';
      if (tokens.every(haystack.contains)) {
        return 45;
      }
    }

    return 0;
  }

  bool matches(String query) => matchScore(query) > 0;
}

class SettingsRegistry {
  const SettingsRegistry._();

  static const List<SettingsControlEntry> entries = <SettingsControlEntry>[
    // Playback (1-13)
    SettingsControlEntry(
      id: 'playback_output_precision',
      specNumber: 1,
      title: 'Output precision',
      subtitle: 'Choose 16-bit PCM or 32-bit float audio output',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'pcm16',
        'float32',
        '32-bit',
        '16-bit',
        'bit depth',
        'sample format',
        'hi-res',
      ],
    ),
    SettingsControlEntry(
      id: 'playback_prefer_usb_dac',
      specNumber: 2,
      title: 'Prefer USB DAC',
      subtitle: 'Route playback to connected USB audio hardware when available',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'usb',
        'dac',
        'dongle',
        'external audio',
        'usb headset',
        'audiophile',
      ],
    ),
    SettingsControlEntry(
      id: 'playback_bit_perfect',
      specNumber: 3,
      title: 'Bit-Perfect output',
      subtitle: 'Bypass Android mixer for direct USB DAC playback',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'bit perfect',
        'bitperfect',
        'direct usb',
        'exclusive mode',
        'bypass mixer',
        'lossless',
      ],
    ),
    SettingsControlEntry(
      id: 'playback_loudness_normalization',
      specNumber: 4,
      title: 'Loudness normalization',
      subtitle: 'Balance perceived volume across tracks using LUFS targets',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'loudness',
        'normalization',
        'lufs',
        'replaygain',
        'replay gain',
        'volume leveling',
        'auto volume',
      ],
    ),
    SettingsControlEntry(
      id: 'playback_disable_loudness_on_speaker',
      specNumber: 5,
      title: 'Disable loudness on phone speaker',
      subtitle: 'Keep built-in speaker output unattenuated',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'speaker loudness',
        'phone speaker',
        'speaker bypass',
        'loudness speaker',
      ],
    ),
    SettingsControlEntry(
      id: 'playback_automix',
      specNumber: 6,
      title: 'Automix',
      subtitle: 'Beat-matched transitions between compatible tracks',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'automix',
        'auto mix',
        'dj mix',
        'beat match',
        'bpm',
        'smart transition',
      ],
    ),
    SettingsControlEntry(
      id: 'playback_automix_performance',
      specNumber: 7,
      title: 'Automix performance mode',
      subtitle: 'Control worker threads, look-ahead, and metered data usage',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'automix performance',
        'battery saver',
        'balanced',
        'high performance',
        'workers',
        'look ahead',
      ],
    ),
    SettingsControlEntry(
      id: 'playback_spatial_audio',
      specNumber: 8,
      title: 'Spatial audio',
      subtitle: 'Enable Android Spatializer for supported headphones',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'spatial',
        '3d audio',
        'surround',
        'spatializer',
        'head tracking',
      ],
    ),
    SettingsControlEntry(
      id: 'playback_dolby_atmos',
      specNumber: 9,
      title: 'Dolby Atmos',
      subtitle: 'Direct immersive E-AC3 JOC / AC4 stream when supported',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'atmos',
        'dolby',
        'eac3',
        'ac4',
        'immersive',
        'passthrough',
      ],
    ),
    SettingsControlEntry(
      id: 'playback_equalizer',
      specNumber: 10,
      title: '7-Band Equalizer & tone controls',
      subtitle: '7-band EQ, presets, bass, treble, L/R balance & system EQ',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'eq',
        'equalizer',
        '7-band',
        'bass',
        'treble',
        'balance',
        'preset',
        '60hz',
        '150hz',
        '400hz',
        '1khz',
        '2.4khz',
        '6khz',
        '15khz',
        'tone',
      ],
    ),
    SettingsControlEntry(
      id: 'playback_crossfade',
      specNumber: 11,
      title: 'Crossfade',
      subtitle: 'Equal-power overlapping blend from one track into the next',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'crossfade',
        'fade',
        'blend',
        'gapless',
        'overlap',
        'transition',
      ],
    ),
    SettingsControlEntry(
      id: 'playback_skip_silence',
      specNumber: 12,
      title: 'Skip silence',
      subtitle: 'Trim quiet gaps between phrases and track intros/outros',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'skip silence',
        'silence',
        'trim',
        'quiet',
        'gaps',
      ],
    ),
    SettingsControlEntry(
      id: 'playback_fade_out_on_pause',
      specNumber: 13,
      title: 'Fade out before pausing',
      subtitle: 'Smoothly lower volume over the final 30s of the sleep timer',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'fade out',
        'sleep fade',
        '30s fade',
        'smooth pause',
        'fades',
      ],
    ),
    SettingsControlEntry(
      id: 'playback_sleep_timer',
      title: 'Sleep timer',
      subtitle: 'Pause playback after a duration or stop after current track',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'sleep',
        'timer',
        'stop after track',
        'bedtime',
        'auto pause',
      ],
    ),
    SettingsControlEntry(
      id: 'playback_speed',
      title: 'Playback speed',
      subtitle: 'Adjust tempo from 0.5x to 2.0x',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'speed',
        'tempo',
        'rate',
        '0.5x',
        '2.0x',
        'playback rate',
      ],
    ),

    // Content Preferences (14-19)
    SettingsControlEntry(
      id: 'content_prefer_music_only',
      specNumber: 14,
      title: 'Prefer music-only version',
      subtitle: 'Swap queued music videos for matching official audio tracks',
      category: SettingsCategory.contentPreferences,
      synonyms: <String>[
        'music only',
        'audio only',
        'music video',
        'official audio',
        'skip video',
      ],
    ),
    SettingsControlEntry(
      id: 'content_prefer_original_recordings',
      title: 'Prefer original recordings',
      subtitle: 'Prefer originals in recommendations and AutoPlay',
      category: SettingsCategory.contentPreferences,
      synonyms: ['original songs', 'remix', 'cover', 'slowed', 'sped up', 'original recording'],
    ),
    SettingsControlEntry(
      id: 'content_hide_recents',
      specNumber: 15,
      title: 'Hide Recents',
      subtitle: 'Hide the recently played shelf from Home',
      category: SettingsCategory.contentPreferences,
      synonyms: <String>[
        'hide recents',
        'recent plays',
        'recently played',
        'history shelf',
        'home',
      ],
    ),
    SettingsControlEntry(
      id: 'content_hide_videos_from_home',
      specNumber: 16,
      title: 'Hide videos from Home',
      subtitle: 'Remove music video shelves from the Home feed',
      category: SettingsCategory.contentPreferences,
      synonyms: <String>[
        'hide videos',
        'video shelf',
        'music videos',
        'home feed',
      ],
    ),
    SettingsControlEntry(
      id: 'content_hide_top_picks',
      specNumber: 17,
      title: 'Hide Top Picks',
      subtitle: 'Hide the Top Picks shelf from Home',
      category: SettingsCategory.contentPreferences,
      synonyms: <String>[
        'hide top picks',
        'top picks',
        'quick picks',
        'home shelf',
      ],
    ),
    SettingsControlEntry(
      id: 'content_hide_find_your_mood',
      specNumber: 18,
      title: 'Hide Find Your Mood',
      subtitle: 'Hide mood discovery chips and shelves from Home',
      category: SettingsCategory.contentPreferences,
      synonyms: <String>[
        'find your mood',
        'hide mood',
        'moods',
        'mood chips',
      ],
    ),
    SettingsControlEntry(
      id: 'content_square_video_thumbnails',
      specNumber: 19,
      title: 'Square video thumbnails',
      subtitle: 'Crop widescreen video artwork into 1:1 square cards',
      category: SettingsCategory.contentPreferences,
      synonyms: <String>[
        'square thumbnails',
        'video thumbnails',
        '1:1',
        'aspect ratio',
        'artwork',
      ],
    ),

    // Appearance
    SettingsControlEntry(
      id: 'appearance_lyrics_style',
      title: 'Lyrics style',
      subtitle: 'Customize lyrics typography, alignment, and display mode',
      category: SettingsCategory.appearance,
      synonyms: <String>[
        'lyrics',
        'karaoke',
        'minimal',
        'font',
        'lyrics appearance',
      ],
    ),
    SettingsControlEntry(
      id: 'appearance_lyrics_sources',
      title: 'Lyrics sources',
      subtitle: 'Reorder lyrics providers and prioritize syllable lyrics',
      category: SettingsCategory.appearance,
      synonyms: <String>[
        'lyrics providers',
        'syllable lyrics',
        'word timing',
        'synced lyrics',
      ],
    ),
    SettingsControlEntry(
      id: 'appearance_weather_sky',
      title: 'Weather & sky preview',
      subtitle: 'Atmospheric sky backdrop and animation intensity',
      category: SettingsCategory.appearance,
      synonyms: <String>[
        'weather',
        'sky',
        'atmosphere',
        'backdrop',
        'intensity',
      ],
    ),
    SettingsControlEntry(
      id: 'appearance_weather_clock_format',
      title: '24-hour weather clock',
      subtitle: 'Choose 12-hour AM/PM or 24-hour time for the Home weather banner.',
      category: SettingsCategory.appearance,
      synonyms: <String>['weather', 'clock', 'time format', 'AM PM'],
    ),
    SettingsControlEntry(
      id: 'appearance_shimmer_blur',
      title: 'Shimmer & blur previews',
      subtitle: 'Shimmering skeleton screens and progressive photo reveal',
      category: SettingsCategory.appearance,
      synonyms: <String>[
        'shimmer',
        'blur',
        'skeleton',
        'progressive',
        'glass',
      ],
    ),
    SettingsControlEntry(
      id: 'appearance_multi_wave_progress',
      title: 'Multi-wave progress bar',
      subtitle: 'Overlapping multi-wave player slider',
      category: SettingsCategory.appearance,
      synonyms: <String>[
        'multi-wave',
        'wave',
        'progress bar',
        'slider',
        'seekbar',
      ],
    ),
    SettingsControlEntry(
      id: 'appearance_beat_reactive_waves',
      title: 'Beat-reactive waves',
      subtitle: 'Animate player waves from the live playback signal',
      category: SettingsCategory.appearance,
      synonyms: <String>[
        'beat',
        'pulse',
        'visualizer',
        'waves',
        'microphone',
      ],
    ),
    SettingsControlEntry(
      id: 'appearance_playful_errors',
      title: 'Playful error messages',
      subtitle: 'Rotating witty lines when streams or network hiccup',
      category: SettingsCategory.appearance,
      synonyms: <String>[
        'error messages',
        'humor',
        'witty',
        'errors',
      ],
    ),
    SettingsControlEntry(
      id: 'appearance_reduce_animation',
      title: 'Reduce animation',
      subtitle: 'Tone down transitions and turn off visual effects',
      category: SettingsCategory.appearance,
      synonyms: <String>[
        'reduce motion',
        'animations',
        'transitions',
        'accessibility',
      ],
    ),

    // Audio quality
    SettingsControlEntry(
      id: 'streaming_quality',
      title: 'Streaming quality',
      subtitle: 'Choose audio quality for playback',
      category: SettingsCategory.playback,
      synonyms: <String>['bitrate', 'audio quality', 'lossless', 'high', 'low'],
    ),
    SettingsControlEntry(
      id: 'sources_servers',
      title: 'Sources',
      subtitle: 'Where audio comes from and configured servers',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'sources',
        'servers',
        'endpoints',
        'youtube music',
        'navidrome',
        'opensubsonic',
        'personal library',
        'streaming',
        'quality',
      ],
    ),
    SettingsControlEntry(
      id: 'sources_data_saver',
      title: 'Data saver',
      subtitle: 'Use lower-bitrate audio and skip preloading',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'data saver',
        'low bitrate',
        'mobile data',
        'bandwidth',
        'preload',
      ],
    ),

    // Downloads
    SettingsControlEntry(
      id: 'downloads_quality',
      title: 'Download quality',
      subtitle: 'Audio quality for offline saved tracks',
      category: SettingsCategory.playback,
      synonyms: <String>[
        'download quality',
        'offline',
        'bitrate',
        'lossless',
      ],
    ),
    SettingsControlEntry(
      id: 'downloads_save_to_storage_device',
      title: 'Save to your storage device',
      subtitle: 'Save new downloads to public storage or keep them in SoulStream',
      category: SettingsCategory.downloads,
      synonyms: <String>[
        'download location',
        'public storage',
        'device storage',
        'app only',
        'export downloads',
        'local music',
      ],
    ),
    SettingsControlEntry(
      id: 'downloads_wifi_only',
      title: 'Download over Wi-Fi only',
      subtitle: 'Block downloads when connected on mobile data',
      category: SettingsCategory.downloads,
      synonyms: <String>[
        'wifi',
        'wi-fi',
        'mobile data',
        'cellular',
      ],
    ),
    SettingsControlEntry(
      id: 'downloads_liked_songs',
      title: 'Download liked songs',
      subtitle: 'Automatically save songs you like for offline listening',
      category: SettingsCategory.downloads,
      synonyms: <String>[
        'auto download',
        'liked songs',
        'favorites',
        'offline likes',
      ],
    ),

    // Storage
    SettingsControlEntry(
      id: 'storage_song_cache_limit',
      title: 'Song cache limit',
      subtitle: 'Keeps audio on disk for instant replay',
      category: SettingsCategory.storage,
      synonyms: <String>[
        'cache limit',
        'disk',
        'storage',
        'song cache',
      ],
    ),
    SettingsControlEntry(
      id: 'storage_clear_song_cache',
      title: 'Clear song cache',
      subtitle: 'Remove cached audio files to free storage',
      category: SettingsCategory.storage,
      synonyms: <String>[
        'clear cache',
        'delete cache',
        'free space',
        'audio cache',
      ],
    ),
    SettingsControlEntry(
      id: 'storage_clear_image_cache',
      title: 'Clear image cache',
      subtitle: 'Free memory used by cached album artwork',
      category: SettingsCategory.storage,
      synonyms: <String>[
        'image cache',
        'artwork cache',
        'thumbnails',
        'memory',
      ],
    ),

    // Feel & Haptics
    SettingsControlEntry(
      id: 'haptics_vibration_strength',
      title: 'Vibration strength',
      subtitle: 'Tap to preview and adjust haptic feel',
      category: SettingsCategory.haptics,
      synonyms: <String>[
        'vibration',
        'haptics',
        'strength',
        'intensity',
        'tactile',
      ],
    ),
    SettingsControlEntry(
      id: 'haptics_tab_tap',
      title: 'Tab tap vibration',
      subtitle: 'Subtle click when switching tabs',
      category: SettingsCategory.haptics,
      synonyms: <String>[
        'tab vibration',
        'navigation haptic',
        'tap',
      ],
    ),
    SettingsControlEntry(
      id: 'haptics_like_playback',
      title: 'Like & playback vibration',
      subtitle: 'Bounce & pulse on Like, Next & Previous',
      category: SettingsCategory.haptics,
      synonyms: <String>[
        'like vibration',
        'playback haptic',
        'next',
        'previous',
      ],
    ),
    SettingsControlEntry(
      id: 'haptics_120fps_animations',
      title: '120fps fluid animations',
      subtitle: 'High-refresh spring curves & gesture feel',
      category: SettingsCategory.haptics,
      synonyms: <String>[
        '120fps',
        '120hz',
        'high refresh',
        'fluid',
        'spring',
      ],
    ),

    // Recommendations
    SettingsControlEntry(
      id: 'recommendations_personalized',
      title: 'Personalized recommendations',
      subtitle: 'Use listening history and favorites on this device',
      category: SettingsCategory.recommendations,
      synonyms: <String>[
        'personalized',
        'recommendations',
        'listening history',
        'for you',
        'picks',
      ],
    ),

    // Miscellaneous
    SettingsControlEntry(
      id: 'analytics_privacy',
      title: 'Privacy & analytics',
      subtitle: 'Optional usage statistics & local consent',
      category: SettingsCategory.misc,
      synonyms: ['consent', 'analytics', 'privacy', 'usage statistics', 'reset local choice'],
    ),
    SettingsControlEntry(
      id: 'misc_hide_status_bar',
      title: 'Hide status bar in player',
      subtitle: 'Hide clock, battery and notification icons in full player',
      category: SettingsCategory.misc,
      synonyms: <String>[
        'status bar',
        'fullscreen',
        'immersive',
        'clock',
        'battery',
      ],
    ),
    SettingsControlEntry(
      id: 'misc_app_icon',
      title: 'App icon themes',
      subtitle: 'Choose SoulStream launcher icon',
      category: SettingsCategory.misc,
      synonyms: <String>[
        'app icon',
        'launcher icon',
        'theme icon',
      ],
    ),
    SettingsControlEntry(
      id: 'misc_app_updates',
      title: 'Check app updates',
      subtitle: 'Check for newer SoulStream releases',
      category: SettingsCategory.misc,
      synonyms: <String>[
        'update',
        'version',
        'release',
        'upgrade',
      ],
    ),
    SettingsControlEntry(
      id: 'about_soulstream',
      title: 'About SoulStream',
      subtitle: 'Developer, credits, links & app version',
      category: SettingsCategory.misc,
      synonyms: <String>[
        'developer',
        'creator',
        'Sunny Das',
        'GitHub',
        'report a bug',
        'privacy',
        'credits',
        'lyrics attribution',
        'lyrics providers',
      ],
    ),
  ];

  static SettingsControlEntry? byId(String id) {
    for (final entry in entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  static List<SettingsControlEntry> byCategory(SettingsCategory category) {
    return entries
        .where((entry) => entry.category == category)
        .toList(growable: false);
  }

  static List<SettingsControlEntry> search(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <SettingsControlEntry>[];

    final scored = <({SettingsControlEntry entry, int score})>[];
    for (final entry in entries) {
      final score = entry.matchScore(trimmed);
      if (score > 0) {
        scored.add((entry: entry, score: score));
      }
    }
    scored.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return a.entry.title.compareTo(b.entry.title);
    });
    return scored.map((item) => item.entry).toList(growable: false);
  }
}

class SettingsJumpController extends ChangeNotifier {
  SettingsJumpController._();
  static final SettingsJumpController instance = SettingsJumpController._();

  final Map<String, GlobalKey> _controlKeys = <String, GlobalKey>{};
  String? _highlightedControlId;
  Timer? _highlightTimer;

  String? get highlightedControlId => _highlightedControlId;

  bool isHighlighted(String controlId) => _highlightedControlId == controlId;

  GlobalKey keyFor(String controlId) {
    return _controlKeys.putIfAbsent(controlId, GlobalKey.new);
  }

  Future<bool> jumpToControl(
    String controlId, {
    Duration highlightDuration = const Duration(milliseconds: 1800),
  }) async {
    final key = _controlKeys[controlId];
    final context = key?.currentContext;
    if (context == null) return false;

    await Scrollable.ensureVisible(
      context,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      alignment: 0.25,
    );

    _highlightTimer?.cancel();
    _highlightedControlId = controlId;
    notifyListeners();

    _highlightTimer = Timer(highlightDuration, () {
      if (_highlightedControlId == controlId) {
        _highlightedControlId = null;
        notifyListeners();
      }
    });
    return true;
  }

  void clearHighlight() {
    _highlightTimer?.cancel();
    if (_highlightedControlId != null) {
      _highlightedControlId = null;
      notifyListeners();
    }
  }
}
