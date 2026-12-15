enum SettingsCategory {
  home,
  sources,
  downloads,
  playback,
  contentPreferences,
  appearance,
  haptics,
  storage,
  backupRestore,
  recommendations,
  misc,
  wearOs, performance, localMusic,
}

class SettingEntry {
  const SettingEntry({
    required this.id,
    required this.title,
    required this.subtitle,
    this.synonyms = const [],
    required this.category,
    this.unavailableReason,
  });

  final String id;
  final String title;
  final String subtitle;
  final List<String> synonyms;
  final SettingsCategory category;
  final String? unavailableReason;
}

class SettingsRegistry {
  static const List<SettingEntry> entries = [
    SettingEntry(
      id: 'spotify_account',
      title: 'Spotify Account',
      subtitle: 'Connect and manage your Spotify profile and playlists',
      synonyms: ['spotify', 'account', 'login', 'profile', 'playlists'],
      category: SettingsCategory.sources,
    ),
    SettingEntry(
      id: 'youtube_music_account',
      title: 'YouTube Music Account',
      subtitle: 'Sync your YouTube Music library, likes, and recommendations',
      synonyms: ['youtube', 'yt music', 'ytm', 'google', 'account', 'sync'],
      category: SettingsCategory.sources,
    ),
    SettingEntry(
      id: 'audio_sources',
      title: 'Audio Sources',
      subtitle: 'Configure SpotiFLAC add-on and TIDAL HiFi API endpoints',
      synonyms: ['spotiflac', 'tidal', 'hifi', 'endpoint', 'provider', 'flac'],
      category: SettingsCategory.sources,
    ),
    SettingEntry(
      id: 'direct_source_stream',
      title: 'Direct Source Stream',
      subtitle: 'Stream directly from lossless audio sources when available',
      synonyms: ['direct', 'lossless', 'flac', 'stream', 'source', 'tidal', 'qobuz'],
      category: SettingsCategory.sources,
    ),
    SettingEntry(
      id: 'wifi_stream_quality',
      title: 'Wi-Fi Streaming Quality',
      subtitle: 'Choose audio bitrate and lossless tier when on Wi-Fi',
      synonyms: ['wifi', 'stream', 'quality', 'bitrate', 'lossless', 'high', 'low'],
      category: SettingsCategory.sources,
    ),
    SettingEntry(
      id: 'mobile_stream_quality',
      title: 'Mobile Data Streaming Quality',
      subtitle: 'Choose audio bitrate when streaming over cellular data',
      synonyms: ['mobile', 'cellular', '4g', '5g', 'data', 'stream', 'quality'],
      category: SettingsCategory.sources,
    ),
    SettingEntry(
      id: 'data_saver',
      title: 'Data Saver',
      subtitle: 'Reduce cellular data usage with lower streaming bitrates',
      synonyms: ['data', 'saver', 'cellular', 'bandwidth', 'low quality'],
      category: SettingsCategory.sources,
    ),
    SettingEntry(
      id: 'download_quality',
      title: 'Download Quality',
      subtitle: 'Select audio quality for offline downloaded tracks',
      synonyms: ['download', 'offline', 'quality', 'bitrate', 'storage'],
      category: SettingsCategory.downloads,
    ),
    SettingEntry(
      id: 'download_wifi_only',
      title: 'Download on Wi-Fi Only',
      subtitle: 'Pause offline downloads when connected to mobile data',
      synonyms: ['download', 'wifi', 'only', 'cellular', 'offline'],
      category: SettingsCategory.downloads,
    ),
    SettingEntry(
      id: 'download_liked_songs',
      title: 'Auto-Download Liked Songs',
      subtitle: 'Automatically save liked songs for offline listening',
      synonyms: ['liked', 'favorites', 'auto download', 'offline', 'hearts'],
      category: SettingsCategory.downloads,
    ),
    SettingEntry(
      id: 'playback_speed',
      title: 'Playback Speed',
      subtitle: 'Adjust audio playback tempo from 0.5x to 2.0x',
      synonyms: ['speed', 'tempo', 'rate', 'fast', 'slow', 'podcast'],
      category: SettingsCategory.playback,
    ),
    SettingEntry(
      id: 'crossfade',
      title: 'Crossfade',
      subtitle: 'Smoothly blend transitions between consecutive tracks',
      synonyms: ['crossfade', 'gapless', 'transition', 'fade', 'mix'],
      category: SettingsCategory.playback,
    ),
    SettingEntry(
      id: 'skip_silence',
      title: 'Skip Silence',
      subtitle: 'Automatically trim silent gaps at the start and end of tracks',
      synonyms: ['silence', 'trim', 'gap', 'skip', 'dead air'],
      category: SettingsCategory.playback,
    ),
    SettingEntry(
      id: 'fade_out_on_pause',
      title: 'Fade Out on Pause',
      subtitle: 'Gently lower volume instead of stopping abruptly when paused',
      synonyms: ['fade', 'pause', 'volume', 'smooth'],
      category: SettingsCategory.playback,
    ),
    SettingEntry(
      id: 'sleep_timer',
      title: 'Sleep Timer',
      subtitle: 'Automatically stop playback after a set duration or track end',
      synonyms: ['sleep', 'timer', 'bedtime', 'stop', 'countdown'],
      category: SettingsCategory.playback,
    ),
    SettingEntry(
      id: 'system_equalizer',
      title: 'System Equalizer',
      subtitle: 'Open device audio equalizer and sound effects panel',
      synonyms: ['eq', 'equalizer', 'bass', 'treble', 'sound', 'audio'],
      category: SettingsCategory.playback,
    ),
    SettingEntry(
      id: 'usb_dac_bit_perfect',
      title: 'USB DAC Bit-Perfect Mode',
      subtitle: 'Bypass Android audio resampling for external USB DACs',
      synonyms: ['usb', 'dac', 'bit perfect', 'hi-res', 'audiophile', 'exclusive'],
      category: SettingsCategory.playback,
      unavailableReason: 'Requires native Android AudioTrack/USB DAC driver support',
    ),
    SettingEntry(
      id: 'dolby_atmos',
      title: 'Dolby Atmos',
      subtitle: 'Spatial audio rendering for supported headphones and speakers',
      synonyms: ['dolby', 'atmos', 'spatial', 'surround', '3d audio'],
      category: SettingsCategory.playback,
      unavailableReason: 'Requires Atmos-licensed audio stream & decoder',
    ),
    SettingEntry(
      id: 'automix_beta',
      title: 'Automix (Beta)',
      subtitle: 'Beat-matched seamless DJ transitions between queued songs',
      synonyms: ['automix', 'dj', 'beatmatch', 'transition', 'beta'],
      category: SettingsCategory.playback,
      unavailableReason: 'Requires on-device Automix analysis model',
    ),
    SettingEntry(
      id: 'content_hide_recents',
      title: 'Hide Recently Played',
      subtitle: 'Remove the Recently Played shelf from the Home screen',
      synonyms: ['home', 'recents', 'history', 'hide', 'shelf'],
      category: SettingsCategory.contentPreferences,
    ),
    SettingEntry(
      id: 'content_hide_videos_home',
      title: 'Hide Music Videos on Home',
      subtitle: 'Hide video carousels from the Home feed',
      synonyms: ['videos', 'home', 'hide', 'feed', 'carousels'],
      category: SettingsCategory.contentPreferences,
    ),
    SettingEntry(
      id: 'content_hide_top_picks',
      title: 'Hide Top Picks',
      subtitle: 'Remove Top Picks recommendations from the Home screen',
      synonyms: ['top picks', 'home', 'hide', 'recommendations'],
      category: SettingsCategory.contentPreferences,
    ),
    SettingEntry(
      id: 'content_hide_find_mood',
      title: 'Hide Find Your Mood',
      subtitle: 'Remove the mood and genre discovery chips from Home',
      synonyms: ['mood', 'genre', 'chips', 'home', 'hide'],
      category: SettingsCategory.contentPreferences,
    ),
    SettingEntry(
      id: 'content_square_video_thumbs',
      title: 'Square Video Thumbnails',
      subtitle: 'Crop widescreen video artwork into square album-style tiles',
      synonyms: ['square', 'thumbnails', 'video', 'artwork', 'cover'],
      category: SettingsCategory.contentPreferences,
    ),
    SettingEntry(
      id: 'lyrics_style',
      title: 'Lyrics Style',
      subtitle: 'Customize synced lyrics font, alignment, and highlight style',
      synonyms: ['lyrics', 'font', 'style', 'karaoke', 'synced'],
      category: SettingsCategory.appearance,
    ),
    SettingEntry(
      id: 'weather_preview',
      title: 'Weather Backdrop Preview',
      subtitle: 'Preview dynamic weather particle effects in the player',
      synonyms: ['weather', 'rain', 'snow', 'backdrop', 'preview'],
      category: SettingsCategory.appearance,
    ),
    SettingEntry(
      id: 'weather_intensity',
      title: 'Weather Effect Intensity',
      subtitle: 'Adjust particle density and opacity for weather effects',
      synonyms: ['weather', 'intensity', 'particles', 'opacity'],
      category: SettingsCategory.appearance,
    ),
    SettingEntry(
      id: 'shimmer_blur',
      title: 'Shimmer & Frosted Blur',
      subtitle: 'Enable frosted glass blur and shimmer highlights across UI cards',
      synonyms: ['shimmer', 'blur', 'glass', 'frosted', 'oled'],
      category: SettingsCategory.appearance,
    ),
    SettingEntry(
      id: 'multi_wave',
      title: 'Multi-Wave Visualizer',
      subtitle: 'Display layered animated waves behind the now-playing artwork',
      synonyms: ['wave', 'visualizer', 'animation', 'player'],
      category: SettingsCategory.appearance,
    ),
    SettingEntry(
      id: 'beat_waves',
      title: 'Beat-Reactive Waves',
      subtitle: 'Pulse background waves in sync with audio beat energy',
      synonyms: ['beat', 'waves', 'reactive', 'visualizer', 'pulse'],
      category: SettingsCategory.appearance,
    ),
    SettingEntry(
      id: 'playful_errors',
      title: 'Playful Error Messages',
      subtitle: 'Show lighthearted copy when network or playback errors occur',
      synonyms: ['errors', 'playful', 'humor', 'messages'],
      category: SettingsCategory.appearance,
    ),
    SettingEntry(
      id: 'reduce_animation',
      title: 'Reduce Animations',
      subtitle: 'Minimize motion, transitions, and decorative particle effects',
      synonyms: ['reduce', 'motion', 'animation', 'accessibility', 'performance'],
      category: SettingsCategory.appearance,
    ),
    SettingEntry(
      id: 'show_total_duration',
      title: 'Show Total Duration',
      subtitle: 'Display total track length instead of remaining time on scrubber',
      synonyms: ['duration', 'time', 'remaining', 'scrubber', 'seekbar'],
      category: SettingsCategory.appearance,
    ),
    SettingEntry(
      id: 'blur_unfocused_lyrics',
      title: 'Blur Unfocused Lyrics',
      subtitle: 'Softly blur inactive lyric lines to emphasize the current line',
      synonyms: ['blur', 'lyrics', 'unfocused', 'lines', 'focus'],
      category: SettingsCategory.appearance,
    ),
    SettingEntry(
      id: 'lyrics_sources',
      title: 'Lyrics Sources',
      subtitle: 'Enable and prioritize LRCLIB, Musixmatch, and embedded lyrics',
      synonyms: ['lyrics', 'lrclib', 'musixmatch', 'providers', 'sources'],
      category: SettingsCategory.appearance,
    ),
    SettingEntry(
      id: 'haptic_strength',
      title: 'Haptic Feedback Strength',
      subtitle: 'Adjust overall vibration intensity for tactile UI interactions',
      synonyms: ['haptic', 'vibration', 'strength', 'tactile', 'feedback'],
      category: SettingsCategory.haptics,
    ),
    SettingEntry(
      id: 'tab_vibration',
      title: 'Tab Navigation Vibration',
      subtitle: 'Trigger subtle haptic feedback when switching navigation tabs',
      synonyms: ['tab', 'vibration', 'haptic', 'navigation'],
      category: SettingsCategory.haptics,
    ),
    SettingEntry(
      id: 'player_vibration',
      title: 'Player Control Vibration',
      subtitle: 'Vibrate on play, pause, skip, and scrubber interactions',
      synonyms: ['player', 'vibration', 'haptic', 'controls', 'scrubber'],
      category: SettingsCategory.haptics,
    ),
    SettingEntry(
      id: 'fluid_120fps',
      title: '120fps Fluid Motion',
      subtitle: 'Prefer high-refresh-rate animations on supported displays',
      synonyms: ['120fps', '120hz', 'refresh rate', 'fluid', 'smooth', 'fps'],
      category: SettingsCategory.haptics,
    ),
    SettingEntry(
      id: 'song_cache_limit',
      title: 'Song Cache Size Limit',
      subtitle: 'Set maximum disk space reserved for cached audio streams',
      synonyms: ['cache', 'limit', 'storage', 'disk', 'songs', 'size'],
      category: SettingsCategory.storage,
    ),
    SettingEntry(
      id: 'clear_song_cache',
      title: 'Clear Song Cache',
      subtitle: 'Delete temporary cached audio files to free up storage',
      synonyms: ['clear', 'song', 'cache', 'delete', 'free space', 'storage'],
      category: SettingsCategory.storage,
    ),
    SettingEntry(
      id: 'clear_image_cache',
      title: 'Clear Image Cache',
      subtitle: 'Remove cached album artwork and artist thumbnails',
      synonyms: ['clear', 'image', 'artwork', 'cache', 'thumbnails', 'storage'],
      category: SettingsCategory.storage,
    ),
    SettingEntry(
      id: 'backup_export',
      title: 'Export Backup',
      subtitle: 'Save playlists, preferences, and listening history to a file',
      synonyms: ['backup', 'export', 'save', 'json', 'restore'],
      category: SettingsCategory.backupRestore,
    ),
    SettingEntry(
      id: 'backup_import',
      title: 'Import Backup',
      subtitle: 'Restore playlists, preferences, and history from a backup file',
      synonyms: ['backup', 'import', 'restore', 'load', 'json'],
      category: SettingsCategory.backupRestore,
    ),
    SettingEntry(
      id: 'personalized_recs',
      title: 'Personalized Recommendations',
      subtitle: 'Tailor mixes and home shelves using your listening history',
      synonyms: ['recommendations', 'personalized', 'for you', 'mixes', 'history'],
      category: SettingsCategory.recommendations,
    ),
    SettingEntry(
      id: 'hide_status_bar',
      title: 'Hide System Status Bar',
      subtitle: 'Use immersive edge-to-edge layout in the full-screen player',
      synonyms: ['status bar', 'fullscreen', 'immersive', 'hide'],
      category: SettingsCategory.misc,
    ),
    SettingEntry(
      id: 'no_repeat_session',
      title: 'No-Repeat Queue Session',
      subtitle: 'Avoid replaying recently heard tracks in the current session',
      synonyms: ['no repeat', 'shuffle', 'queue', 'session', 'duplicates'],
      category: SettingsCategory.misc,
    ),
    SettingEntry(
      id: 'hide_song_status',
      title: 'Hide Song Status Badge',
      subtitle: 'Hide codec, bitrate, and source badges on the player screen',
      synonyms: ['badge', 'codec', 'bitrate', 'status', 'hide', 'flac'],
      category: SettingsCategory.misc,
    ),
    SettingEntry(
      id: 'show_stats_for_nerds',
      title: 'Stats for Nerds',
      subtitle: 'Show detailed stream diagnostics, buffer, and codec telemetry',
      synonyms: ['stats', 'nerds', 'diagnostics', 'telemetry', 'debug', 'codec'],
      category: SettingsCategory.misc,
    ),
    SettingEntry(
      id: 'app_icon',
      title: 'App Icon',
      subtitle: 'Choose a custom launcher icon style for SoulStream',
      synonyms: ['icon', 'launcher', 'logo', 'theme'],
      category: SettingsCategory.misc,
    ),
    SettingEntry(
      id: 'app_updates',
      title: 'App Updates',
      subtitle: 'Check for new SoulStream releases and changelogs',
      synonyms: ['update', 'version', 'release', 'changelog', 'upgrade'],
      category: SettingsCategory.misc,
    ),
    SettingEntry(
      id: 'wear_os',
      title: 'Wear OS Companion',
      subtitle: 'Control playback and sync offline tracks to your smartwatch',
      synonyms: ['wear os', 'watch', 'smartwatch', 'companion', 'android wear'],
      category: SettingsCategory.wearOs,
      unavailableReason: 'No Wear OS companion app installed',
    ),
    SettingEntry(
      id: 'listen_together',
      title: 'Listen Together',
      subtitle: 'Host or join real-time synchronized listening sessions',
      synonyms: ['listen together', 'jam', 'party', 'sync', 'friends', 'session'],
      category: SettingsCategory.playback,
      unavailableReason: 'Requires real-time sync backend',
    ),
  SettingEntry(id: 'loudness_normalization', title: 'Loudness Normalization', subtitle: 'Normalize playback volume across tracks', synonyms: ['loudness', 'normalization', 'volume', 'gain', 'replaygain'], category: SettingsCategory.playback), SettingEntry(id: 'disable_loudness_on_speaker', title: 'Disable Loudness on Speaker', subtitle: 'Turn off loudness normalization when using device speakers', synonyms: ['speaker', 'loudness', 'normalization', 'disable'], category: SettingsCategory.playback), SettingEntry(id: 'spatial_audio', title: 'Spatial Audio', subtitle: 'Enable spatial soundstage processing for headphones', synonyms: ['spatial', 'audio', '3d', 'surround'], category: SettingsCategory.playback), SettingEntry(id: 'in_app_equalizer', title: 'In-App Equalizer', subtitle: 'Customize multi-band audio frequencies inside SoulStream', synonyms: ['equalizer', 'eq', 'bands', 'bass', 'treble', 'in-app'], category: SettingsCategory.playback), SettingEntry(id: 'performance_low_resource', title: 'Low Resource Mode', subtitle: 'Reduce background work, blur, and visual effects for better performance', synonyms: ['performance', 'low resource', 'battery', 'ram', 'lite'], category: SettingsCategory.performance), SettingEntry(id: 'local_music_folders', title: 'Local Music Folders', subtitle: 'Manage excluded device folders for local music scanning', synonyms: ['local music', 'folders', 'exclude', 'device', 'storage'], category: SettingsCategory.localMusic), SettingEntry(id: 'player_theme', title: 'Player Theme', subtitle: 'Switch between default, legacy, and simple black player styles', synonyms: ['player theme', 'theme', 'simple', 'legacy', 'oled', 'black'], category: SettingsCategory.appearance), SettingEntry(id: 'fullscreen_cover_art', title: 'Full-Screen Cover Art', subtitle: 'Expand album artwork edge-to-edge in the player', synonyms: ['fullscreen', 'full screen', 'cover art', 'artwork', 'sleeve'], category: SettingsCategory.appearance), SettingEntry(id: 'reduce_dynamic_blur', title: 'Reduce Dynamic Blur', subtitle: 'Replace dynamic backdrop blur with solid surfaces', synonyms: ['reduce', 'dynamic', 'blur', 'backdrop', 'performance'], category: SettingsCategory.appearance), SettingEntry(id: 'disable_blend_effects', title: 'Disable Blend Effects', subtitle: 'Turn off color blending overlays in the player UI', synonyms: ['disable', 'blend', 'effects', 'color', 'overlay'], category: SettingsCategory.appearance), SettingEntry(id: 'play_next_on_swipe', title: 'Play Next on Swipe', subtitle: 'Swipe tracks in lists to queue them next', synonyms: ['swipe', 'play next', 'queue', 'gesture'], category: SettingsCategory.misc), SettingEntry(id: 'stop_on_task_removed', title: 'Stop on Task Removed', subtitle: 'Stop audio playback when SoulStream is swiped away from recents', synonyms: ['stop', 'task', 'removed', 'recents', 'kill', 'close'], category: SettingsCategory.misc), SettingEntry(id: 'show_queue_history', title: 'Show Queue History', subtitle: 'Display recently played tracks above Now Playing in the queue sheet', synonyms: ['queue history', 'history', 'recently played', 'queue'], category: SettingsCategory.misc), ];

  static List<SettingEntry> search(String rawQuery) {
    final tokens = rawQuery
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return entries;
    return entries.where((entry) {
      final haystack = [
        entry.title,
        entry.subtitle,
        ...entry.synonyms,
        if (entry.unavailableReason != null) entry.unavailableReason!,
      ].join(' ').toLowerCase();
      return tokens.every(haystack.contains);
    }).toList();
  }
}
