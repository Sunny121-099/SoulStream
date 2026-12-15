import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/app_haptics.dart';
import '../services/app_logo_service.dart';
import '../services/app_preferences.dart';
import '../services/lyrics_service.dart';
import '../services/audio_sources.dart';
import '../services/download_service.dart';
import '../services/lyrics_appearance.dart';
import '../services/playback_cache.dart';
import '../services/player_manager.dart';
import '../services/weather_atmosphere.dart';
import '../services/youtube_music_auth.dart';
import '../widgets/app_update_tile.dart';
import '../widgets/audio_quality_tile.dart';
import '../widgets/listening_context_settings.dart';
import '../widgets/samsung_weather_canvas.dart';
import 'local_admin_screen.dart';
import 'spotify_account_stub.dart'
    if (dart.library.io) 'spotify_account_screen.dart'
    if (dart.library.js_interop) 'spotify_account_web.dart';
import 'youtube_music_signin_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  static const _downloadLink = 'https://github.com/Sunny121-099/SoulStream/releases/latest';
  static const _shareChannel = MethodChannel('com.soulstream.app/local_audio');

  Future<void> _shareSoulStream() async {
    try {
      await _shareChannel.invokeMethod<void>('shareApp', {
        'text': 'Download SoulStream: $_downloadLink',
      });
      return;
    } on MissingPluginException {
      // Use the clipboard on platforms without the native share sheet.
    } on PlatformException {
      // Keep the same link available if the chooser cannot open.
    }
    try {
      await Clipboard.setData(const ClipboardData(text: _downloadLink));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('SoulStream download link copied')),
      );
    } on PlatformException {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('SoulStream download link'),
          content: const SelectableText(_downloadLink),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Done')),
          ],
        ),
      );
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = PlayerManager();
    final ytmAuth = YouTubeMusicAuth();
    final haptics = AppHaptics();
    final audioSources = AudioSources.instance;
    final cache = PlaybackCache.instance;
    final atmosphere = WeatherAtmosphere.instance;

    final q = _query.trim().toLowerCase();

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text(
          'Settings',
          style: Theme.of(context).textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
                color: Colors.white,
              ),
        ),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          player,
          ytmAuth,
          haptics,
          audioSources,
          cache,
          atmosphere,
        ]),
        builder: (context, _) {
          if (q.isNotEmpty) {
            return _buildSearchResults(context, q);
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 175),
            children: [
              _buildSearchBar(),
              const SizedBox(height: 18),
              _settingsCard([
                const SpotifyAccountTile(),
                ListTile(
                  leading: const Icon(Icons.account_circle_outlined,
                      color: Colors.white),
                  title: const Text('YouTube Music',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    ytmAuth.isSignedIn
                        ? (ytmAuth.accountName.isNotEmpty
                            ? 'Signed in as ${ytmAuth.accountName}'
                            : 'Signed in')
                        : 'Not signed in — tap to sign in',
                    style: const TextStyle(color: Colors.white54),
                  ),
                  trailing: ytmAuth.isSignedIn
                      ? TextButton(
                          onPressed: () async {
                            await ytmAuth.signOut();
                            await WebViewCookieManager().clearCookies();
                          },
                          child: const Text('Sign out'),
                        )
                      : const Icon(Icons.chevron_right_rounded,
                          color: Colors.white54),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<bool>(
                      builder: (_) => const YouTubeMusicSignInScreen(),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 22),
              _sectionHeader('AUDIO QUALITY'),
              _settingsCard([
                ListTile(
                  leading: const Icon(Icons.extension_outlined,
                      color: Colors.white),
                  title: const Text('Sources',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text(
                    'Where audio comes from and configured servers',
                    style: TextStyle(color: Colors.white54),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded,
                      color: Colors.white54),
                  onTap: () => _openPage(context, const _SourcesSettingsPage()),
                ),
                const AudioQualityTile(),
                const AudioQualityTile(forDownloads: true),
                SwitchListTile(
                  secondary: const Icon(Icons.data_saver_on_outlined,
                      color: Colors.white),
                  title: const Text('Data saver',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text(
                    'Use lower-bitrate audio and skip preloading',
                    style: TextStyle(color: Colors.white54),
                  ),
                  value: player.dataSaverMode,
                  onChanged: (_) => player.toggleDataSaverMode(),
                ),
              ]),
              const SizedBox(height: 22),
              _settingsCard([
                _navTile(
                  icon: Icons.download_for_offline_outlined,
                  title: 'Downloads',
                  subtitle: 'Quality, Wi-Fi only & auto-download likes',
                  onTap: () =>
                      _openPage(context, const _DownloadsSettingsPage()),
                ),
                _navTile(
                  icon: Icons.play_circle_outline_rounded,
                  title: 'Playback',
                  subtitle: 'Speed, crossfade, silence, sleep timer & EQ',
                  onTap: () =>
                      _openPage(context, const _PlaybackSettingsPage()),
                ),
                _navTile(
                  icon: Icons.palette_outlined,
                  title: 'Appearance',
                  subtitle: 'Weather sky, waves, shimmer & lyrics style',
                  onTap: () =>
                      _openPage(context, const _AppearanceSettingsPage()),
                ),
                _navTile(
                  icon: Icons.vibration_rounded,
                  title: 'Feel & Haptics',
                  subtitle: 'Vibration strength & 120fps fluid motion',
                  onTap: () =>
                      _openPage(context, const _HapticsSettingsPage()),
                ),
                _navTile(
                  icon: Icons.storage_rounded,
                  title: 'Storage',
                  subtitle: PlaybackCache.supported
                      ? 'Cache limit: ${_cacheLabel(cache.limitMb)} · ${_formatBytes(cache.usedBytes)} used'
                      : 'Manage image cache',
                  onTap: () =>
                      _openPage(context, const _StorageSettingsPage()),
                ),
                _navTile(
                  icon: Icons.recommend_outlined,
                  title: 'Recommendations',
                  subtitle: 'Personalized picks, listening context & admin',
                  onTap: () =>
                      _openPage(context, const _RecommendationsSettingsPage()),
                ),
                _navTile(
                  icon: Icons.more_horiz_rounded,
                  title: 'Miscellaneous',
                  subtitle: 'App icon themes & app updates',
                  onTap: () => _openPage(context, const _MiscSettingsPage()),
                ),
              ]),
              const SizedBox(height: 22),
              _settingsCard([
                ListTile(
                  leading: const Icon(Icons.share_outlined, color: Colors.white),
                  title: const Text('Share SoulStream',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('Send the official download link',
                      style: TextStyle(color: Colors.white54)),
                  onTap: _shareSoulStream,
                ),
              ]),
              const SizedBox(height: 28),
              const Center(
                child: Text(
                  'SoulStream · Crafted for seamless listening',
                  style: TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF16161B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: TextField(
        controller: _searchController,
        onChanged: (v) => setState(() => _query = v),
        style: const TextStyle(color: Colors.white, fontSize: 15),
        decoration: InputDecoration(
          hintText: 'Search settings',
          hintStyle: const TextStyle(color: Colors.white38),
          prefixIcon: const Icon(Icons.search_rounded, color: Colors.white54),
          suffixIcon: _query.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white54),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _query = '');
                  },
                )
              : null,
          border: InputBorder.none,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        ),
      ),
    );
  }

  Widget _buildSearchResults(BuildContext context, String q) {
    final entries = <({
      String title,
      String subtitle,
      String keywords,
      IconData icon,
      VoidCallback onTap,
    })>[
      (
        title: 'Lyrics sources',
        subtitle: 'Reorder lyrics providers & prioritize syllable lyrics',
        keywords: 'lyrics sources lyricsplus lrclib syllable reorder provider',
        icon: Icons.subtitles_outlined,
        onTap: () => _openPage(context, const _AppearanceSettingsPage()),
      ),
      (
        title: 'Hide status bar in player',
        subtitle: 'Hides clock, battery and notification icons in full player',
        keywords: 'hide status bar player fullscreen immersive clock battery',
        icon: Icons.fullscreen_rounded,
        onTap: () => _openPage(context, const _MiscSettingsPage()),
      ),
      (
        title: 'Downloads',
        subtitle: 'Download quality, Wi-Fi only & auto-download liked songs',
        keywords: 'downloads offline wifi liked songs quality',
        icon: Icons.download_for_offline_outlined,
        onTap: () => _openPage(context, const _DownloadsSettingsPage()),
      ),
      (
        title: 'Sources',
        subtitle: 'Audio servers & endpoints',
        keywords: 'sources server audio endpoint stream',
        icon: Icons.extension_outlined,
        onTap: () => _openPage(context, const _SourcesSettingsPage()),
      ),
      (
        title: 'Playback',
        subtitle: 'Speed, crossfade, skip silence, sleep timer, equalizer',
        keywords: 'playback speed crossfade silence equalizer eq sleep timer',
        icon: Icons.play_circle_outline_rounded,
        onTap: () => _openPage(context, const _PlaybackSettingsPage()),
      ),
      (
        title: 'Appearance',
        subtitle: 'Lyrics style, weather sky, waves, shimmer, error messages',
        keywords: 'appearance lyrics weather sky shimmer blur wave beat theme',
        icon: Icons.palette_outlined,
        onTap: () => _openPage(context, const _AppearanceSettingsPage()),
      ),
      (
        title: 'Feel & Haptics',
        subtitle: 'Vibration strength, tab & player haptics, 120fps animations',
        keywords: 'haptics vibration feel 120fps motion animations',
        icon: Icons.vibration_rounded,
        onTap: () => _openPage(context, const _HapticsSettingsPage()),
      ),
      (
        title: 'Storage',
        subtitle: 'Song cache limit, clear song cache, clear image cache',
        keywords: 'storage cache limit clear image song disk mb gb',
        icon: Icons.storage_rounded,
        onTap: () => _openPage(context, const _StorageSettingsPage()),
      ),
      (
        title: 'Recommendations',
        subtitle: 'Personalized recommendations & listening context',
        keywords: 'recommendations personalized context history admin',
        icon: Icons.recommend_outlined,
        onTap: () => _openPage(context, const _RecommendationsSettingsPage()),
      ),
      (
        title: 'Share SoulStream',
        subtitle: 'Send the official download link',
        keywords: 'share app soulstream invite download apk link',
        icon: Icons.share_outlined,
        onTap: _shareSoulStream,
      ),
      (
        title: 'App Icon & Miscellaneous',
        subtitle: 'Choose SoulStream launcher icon & check app updates',
        keywords: 'app icon logo coral amber mint update miscellaneous',
        icon: Icons.apps_rounded,
        onTap: () => _openPage(context, const _MiscSettingsPage()),
      ),
    ];

    final matches = entries.where((e) {
      return e.title.toLowerCase().contains(q) ||
          e.subtitle.toLowerCase().contains(q) ||
          e.keywords.contains(q);
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 175),
      children: [
        _buildSearchBar(),
        const SizedBox(height: 18),
        if (matches.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: Text(
                'No matching settings',
                style: TextStyle(color: Colors.white54, fontSize: 15),
              ),
            ),
          )
        else
          _settingsCard([
            for (final item in matches)
              _navTile(
                icon: item.icon,
                title: item.title,
                subtitle: item.subtitle,
                onTap: item.onTap,
              ),
          ]),
      ],
    );
  }

  void _openPage(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }
}

class _SourcesSettingsPage extends StatelessWidget {
  const _SourcesSettingsPage();

  @override
  Widget build(BuildContext context) {
    final audioSources = AudioSources.instance;
    return _SettingsSubPageScaffold(
      title: 'Sources',
      listenable: audioSources,
      children: [
        _settingsCard([
          for (final type in AudioEndpoint.values)
            ListTile(
              leading: const Icon(Icons.dns_outlined, color: Colors.white),
              title: Text(type.label,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                audioSources.endpoint(type)?.host ??
                    'Add a server to enable this source',
                style: const TextStyle(color: Colors.white54),
              ),
              trailing: const Icon(Icons.chevron_right_rounded,
                  color: Colors.white54),
              onTap: () => _editAudioEndpoint(context, audioSources, type),
            ),
        ]),
      ],
    );
  }

  Future<void> _editAudioEndpoint(
      BuildContext context, AudioSources sources, AudioEndpoint type) async {
    final form = GlobalKey<FormState>();
    var input = sources.endpoint(type)?.toString() ?? '';
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(type.label),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: input,
            decoration: const InputDecoration(
              labelText: 'Server URL',
              helperText: 'Leave blank to disable this source.',
            ),
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (value) => input = value,
            validator: (value) {
              final address = value?.trim() ?? '';
              if (address.isEmpty || AudioSources.parseEndpoint(address) != null) {
                return null;
              }
              return 'Enter an HTTPS URL or localhost address.';
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.of(context).pop(true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true) {
      await sources.setEndpoint(type, AudioSources.parseEndpoint(input));
    }
  }
}

class _DownloadsSettingsPage extends StatelessWidget {
  const _DownloadsSettingsPage();

  @override
  Widget build(BuildContext context) {
    final downloads = DownloadService();
    return _SettingsSubPageScaffold(
      title: 'Downloads',
      listenable: downloads,
      children: [
        _settingsCard([
          const AudioQualityTile(forDownloads: true),
          SwitchListTile(
            secondary: const Icon(Icons.wifi_rounded, color: Colors.white),
            title: const Text('Download over Wi-Fi only',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text(
              'Block downloads when connected on mobile data',
              style: TextStyle(color: Colors.white54),
            ),
            value: downloads.wifiOnly,
            onChanged: downloads.setWifiOnly,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.favorite_outline_rounded,
                color: Colors.white),
            title: const Text('Download liked songs',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text(
              'Automatically save songs you like for offline listening',
              style: TextStyle(color: Colors.white54),
            ),
            value: downloads.downloadLiked,
            onChanged: (enabled) async {
              await downloads.setDownloadLiked(enabled);
              if (enabled) {
                for (final song in PlayerManager().favorites) {
                  if (downloads.canSaveTrack(song) &&
                      !downloads.isDownloaded(song) &&
                      !downloads.isDownloading(song)) {
                    downloads.downloadSong(song);
                  }
                }
              }
            },
          ),
        ]),
      ],
    );
  }
}

class _PlaybackSettingsPage extends StatelessWidget {
  const _PlaybackSettingsPage();

  @override
  Widget build(BuildContext context) {
    final player = PlayerManager();
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

    return _SettingsSubPageScaffold(
      title: 'Playback',
      listenable: player,
      children: [
        _settingsCard([
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Playback speed',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 15)),
                    Text('${player.playbackSpeed}x',
                        style: const TextStyle(color: Colors.white54)),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final speed in speeds)
                      ChoiceChip(
                        label: Text('${speed}x'),
                        selected:
                            (player.playbackSpeed - speed).abs() < 0.01,
                        selectedColor: Colors.white,
                        backgroundColor: const Color(0xFF1D1D24),
                        labelStyle: TextStyle(
                          color: (player.playbackSpeed - speed).abs() < 0.01
                              ? Colors.black
                              : Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) => player.setPlaybackSpeed(speed),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.waves_rounded, color: Colors.white),
                        SizedBox(width: 14),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Crossfade',
                                style: TextStyle(
                                    fontWeight: FontWeight.w600, fontSize: 15)),
                            Text('Blends one track into the next',
                                style: TextStyle(
                                    color: Colors.white54, fontSize: 12.5)),
                          ],
                        ),
                      ],
                    ),
                    Text(
                      player.crossfadeSeconds == 0
                          ? 'Off'
                          : '${player.crossfadeSeconds}s',
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
                Slider(
                  value: player.crossfadeSeconds.toDouble().clamp(0, 8),
                  min: 0,
                  max: 8,
                  divisions: 4,
                  activeColor: Colors.white,
                  inactiveColor: Colors.white24,
                  onChanged: (v) => player.setCrossfadeSeconds(v.round()),
                ),
              ],
            ),
          ),
          SwitchListTile(
            secondary:
                const Icon(Icons.volume_off_outlined, color: Colors.white),
            title: const Text('Skip silence',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Trim quiet gaps between phrases',
                style: TextStyle(color: Colors.white54)),
            value: player.skipSilence,
            onChanged: (_) => player.toggleSkipSilence(),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.nights_stay_outlined, color: Colors.white),
            title: const Text('Fade out before pausing',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Smoothly lowers volume before pausing',
                style: TextStyle(color: Colors.white54)),
            value: player.fadeOutOnPause,
            onChanged: player.setFadeOutOnPause,
          ),
          ListTile(
            leading: const Icon(Icons.bedtime_outlined, color: Colors.white),
            title: const Text('Sleep timer',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              player.stopAfterTrack
                  ? 'Stop after this track'
                  : player.sleepRemaining == null
                      ? 'Off'
                      : '${(player.sleepRemaining!.inSeconds + 59) ~/ 60} min remaining',
              style: const TextStyle(color: Colors.white54),
            ),
            trailing:
                const Icon(Icons.chevron_right_rounded, color: Colors.white54),
            onTap: () => _showSleepTimerSheet(context, player),
          ),
          ListTile(
            leading: const Icon(Icons.equalizer_rounded, color: Colors.white),
            title: const Text('Equalizer',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Open system equalizer & tone controls',
                style: TextStyle(color: Colors.white54)),
            trailing:
                const Icon(Icons.chevron_right_rounded, color: Colors.white54),
            onTap: () async {
              final ok = await player.openSystemEqualizer();
              if (context.mounted && !ok) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content:
                        Text('No system equalizer app found on this device.'),
                  ),
                );
              }
            },
          ),
        ]),
      ],
    );
  }

  void _showSleepTimerSheet(BuildContext context, PlayerManager playerManager) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF12121A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Sleep Timer',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.timer_10, color: Colors.white70),
                title: const Text('15 minutes',
                    style: TextStyle(color: Colors.white)),
                onTap: () {
                  playerManager.setSleepTimer(const Duration(minutes: 15));
                  Navigator.pop(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.timer, color: Colors.white70),
                title: const Text('30 minutes',
                    style: TextStyle(color: Colors.white)),
                onTap: () {
                  playerManager.setSleepTimer(const Duration(minutes: 30));
                  Navigator.pop(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.skip_next, color: Colors.white70),
                title: const Text('Stop after this track',
                    style: TextStyle(color: Colors.white)),
                trailing: playerManager.stopAfterTrack
                    ? Icon(Icons.check,
                        color: playerManager.artworkColors.primary)
                    : null,
                onTap: () {
                  playerManager.toggleStopAfterTrack();
                  Navigator.pop(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.close, color: Colors.redAccent),
                title: const Text('Turn off timer',
                    style: TextStyle(color: Colors.redAccent)),
                onTap: () {
                  playerManager.cancelSleepTimer();
                  Navigator.pop(context);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AppearanceSettingsPage extends StatelessWidget {
  const _AppearanceSettingsPage();

  @override
  Widget build(BuildContext context) {
    final atmosphere = WeatherAtmosphere.instance;
    final player = PlayerManager();

    return _SettingsSubPageScaffold(
      title: 'Appearance',
      listenable: Listenable.merge([atmosphere, player, AppHaptics(), LyricsSourcesConfig.instance]),
      children: [
        _settingsCard([
          ValueListenableBuilder<LyricsStyle>(
            valueListenable: LyricsAppearance.instance,
            builder: (context, style, _) => ListTile(
              leading: const Icon(Icons.lyrics_outlined, color: Colors.white),
              title: const Text('Lyrics style',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              trailing: DropdownButton<LyricsStyle>(
                value: style,
                dropdownColor: const Color(0xFF1A1A22),
                underline: const SizedBox.shrink(),
                items: [
                  for (final option in LyricsStyle.values)
                    DropdownMenuItem(value: option, child: Text(option.label)),
                ],
                onChanged: (option) {
                  if (option != null) LyricsAppearance.instance.setStyle(option);
                },
              ),
            ),
          ),
          ListTile(
            leading:
                const Icon(Icons.wb_twilight_rounded, color: Colors.white),
            title: const Text('Weather & sky preview',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              '${atmosphere.statusBarSummary()} (${atmosphere.preset.label})',
              style: const TextStyle(color: Colors.white54),
            ),
            trailing:
                const Icon(Icons.chevron_right_rounded, color: Colors.white54),
            onTap: () => showWeatherPreviewSheet(context),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Weather animation intensity',
                    style:
                        TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1D1D24),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  child: Row(
                    children: [
                      for (final level in const [
                        (label: 'Off', value: 0.0),
                        (label: 'Subtle', value: 0.35),
                        (label: 'Medium', value: 0.65),
                        (label: 'Full', value: 1.0),
                      ])
                        Expanded(
                          child: GestureDetector(
                            onTap: () =>
                                atmosphere.setEffectIntensity(level.value),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: (atmosphere.effectIntensity -
                                                level.value)
                                            .abs() <
                                        0.05
                                    ? Colors.white.withValues(alpha: 0.18)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                level.label,
                                style: TextStyle(
                                  color: (atmosphere.effectIntensity -
                                                  level.value)
                                              .abs() <
                                          0.05
                                      ? Colors.white
                                      : Colors.white54,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SwitchListTile(
            secondary:
                const Icon(Icons.auto_fix_high_outlined, color: Colors.white),
            title: const Text('Shimmer & blur previews',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text(
                'Shimmering skeleton screens and progressive photo reveal',
                style: TextStyle(color: Colors.white54)),
            value: atmosphere.shimmerEnabled,
            onChanged: atmosphere.setShimmerEnabled,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.waves_rounded, color: Colors.white),
            title: const Text('Multi-wave progress bar',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text(
                'Samsung-inspired overlapping multi-wave player slider',
                style: TextStyle(color: Colors.white54)),
            value: atmosphere.multiWaveSlider,
            onChanged: atmosphere.setMultiWaveSlider,
          ),
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
            SwitchListTile(
              secondary:
                  const Icon(Icons.graphic_eq_rounded, color: Colors.white),
              title: const Text('Beat-reactive waves',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Use this app’s playback signal. Android calls this permission Microphone.',
                style: TextStyle(color: Colors.white54),
              ),
              value: player.beatWaves,
              onChanged: (value) async {
                final enabled = await player.setBeatWaves(value);
                if (!enabled && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text(
                        'Android permission is needed for beat-reactive waves.'),
                  ));
                }
              },
            ),
          SwitchListTile(
            secondary: const Icon(Icons.sentiment_satisfied_alt_outlined,
                color: Colors.white),
            title: const Text('Playful error messages',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text(
                'Rotating witty lines when streams or network hiccup',
                style: TextStyle(color: Colors.white54)),
            value: atmosphere.funnyErrors,
            onChanged: atmosphere.setFunnyErrors,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.motion_photos_off_outlined, color: Colors.white),
            title: const Text('Reduce animation', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Tones down transitions and turns off visual effects', style: TextStyle(color: Colors.white54)),
            value: !AppHaptics().fluidMotion,
            onChanged: (reduce) {
              AppHaptics().setFluidMotion(!reduce);
              if (reduce) atmosphere.setEffectIntensity(0.0);
            },
          ),
        ]),
        const SizedBox(height: 22),
        _sectionHeader('LYRICS'),
        _settingsCard([
          ListTile(
            leading: const Icon(Icons.format_list_numbered_rounded, color: Colors.white),
            title: const Text('Lyrics sources', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              () {
                final enabled = LyricsSourcesConfig.instance.order
                    .where((p) => LyricsSourcesConfig.instance.isEnabled(p))
                    .map((p) => p.label)
                    .toList();
                return enabled.isEmpty ? 'None enabled' : '${enabled.length} enabled · ${enabled.first} first';
              }(),
              style: const TextStyle(color: Colors.white54),
            ),
            trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
            onTap: () => _showLyricsSourcesSheet(context),
          ),
        ]),
      ],
    );
  }
}

void _showLyricsSourcesSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF141418),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: ListenableBuilder(
          listenable: LyricsSourcesConfig.instance,
          builder: (ctx, _) {
            final config = LyricsSourcesConfig.instance;
            return ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.85,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Lyrics sources',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Drag to reorder. Enabled sources receive song details or a video ID. Word timing takes priority when enabled.',
                      style: TextStyle(fontSize: 13, color: Colors.white54),
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: ReorderableListView.builder(
                        shrinkWrap: true,
                        buildDefaultDragHandles: false,
                        itemCount: config.order.length,
                        onReorderItem: (oldIndex, newIndex) => config.reorder(
                          oldIndex, newIndex > oldIndex ? newIndex + 1 : newIndex,
                        ),
                        itemBuilder: (ctx, index) {
                          final p = config.order[index];
                          final enabled = config.isEnabled(p);
                          return ListTile(
                            key: ValueKey(p),
                            contentPadding: EdgeInsets.zero,
                            leading: ReorderableDragStartListener(
                              index: index,
                              child: const Icon(
                                Icons.drag_handle_rounded,
                                color: Colors.white54,
                              ),
                            ),
                            title: Text(
                              p.label,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                            subtitle: Text(
                              p.subtitle,
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 12,
                              ),
                            ),
                            trailing: Checkbox(
                              value: enabled,
                              onChanged: (_) => config.toggle(p),
                            ),
                          );
                        },
                      ),
                    ),
                    const Divider(color: Colors.white12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Prioritize syllable lyrics',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      value: config.prioritizeSyllable,
                      onChanged: config.setPrioritizeSyllable,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: config.resetToDefault,
                          child: const Text('Reset to default'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Done'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    },
  );
}

class _HapticsSettingsPage extends StatelessWidget {
  const _HapticsSettingsPage();

  @override
  Widget build(BuildContext context) {
    final haptics = AppHaptics();
    return _SettingsSubPageScaffold(
      title: 'Feel & Haptics',
      listenable: haptics,
      children: [
        _settingsCard([
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.vibration_rounded, color: Colors.white),
                    SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Vibration strength',
                              style: TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 15)),
                          Text('Tap to preview and adjust haptic feel',
                              style: TextStyle(
                                  color: Colors.white54, fontSize: 12.5)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1D1D24),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  child: Row(
                    children: [
                      for (final option in HapticStrength.values)
                        Expanded(
                          child: GestureDetector(
                            onTap: () => haptics.setStrength(option),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: haptics.strength == option
                                    ? Colors.white.withValues(alpha: 0.18)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                option.label,
                                style: TextStyle(
                                  color: haptics.strength == option
                                      ? Colors.white
                                      : Colors.white54,
                                  fontSize: 12.5,
                                  fontWeight: haptics.strength == option
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SwitchListTile(
            secondary:
                const Icon(Icons.touch_app_outlined, color: Colors.white),
            title: const Text('Tab tap vibration',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Subtle click when switching tabs',
                style: TextStyle(color: Colors.white54)),
            value: haptics.tabVibration,
            onChanged: haptics.strength == HapticStrength.off
                ? null
                : haptics.setTabVibration,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.favorite_border_rounded,
                color: Colors.white),
            title: const Text('Like & playback vibration',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text(
                'Sweet bounce & pulse on Like, Next & Previous',
                style: TextStyle(color: Colors.white54)),
            value: haptics.playerVibration,
            onChanged: haptics.strength == HapticStrength.off
                ? null
                : haptics.setPlayerVibration,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.speed_rounded, color: Colors.white),
            title: const Text('120fps fluid animations',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text(
                'Silky high-refresh spring curves & gesture feel',
                style: TextStyle(color: Colors.white54)),
            value: haptics.fluidMotion,
            onChanged: haptics.setFluidMotion,
          ),
        ]),
      ],
    );
  }
}

class _StorageSettingsPage extends StatelessWidget {
  const _StorageSettingsPage();

  @override
  Widget build(BuildContext context) {
    final cache = PlaybackCache.instance;
    final limitIndex =
        PlaybackCache.limitsMb.indexOf(cache.limitMb).clamp(0, PlaybackCache.limitsMb.length - 1);

    return _SettingsSubPageScaffold(
      title: 'Storage',
      listenable: cache,
      children: [
        _settingsCard([
          if (PlaybackCache.supported) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.storage_rounded, color: Colors.white),
                          SizedBox(width: 14),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Song cache limit',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15)),
                              Text('Keeps audio on disk for instant replay',
                                  style: TextStyle(
                                      color: Colors.white54, fontSize: 12.5)),
                            ],
                          ),
                        ],
                      ),
                      Text(
                        _cacheLabel(cache.limitMb),
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ],
                  ),
                  Slider(
                    value: limitIndex.toDouble(),
                    min: 0,
                    max: (PlaybackCache.limitsMb.length - 1).toDouble(),
                    divisions: PlaybackCache.limitsMb.length - 1,
                    activeColor: Colors.white,
                    inactiveColor: Colors.white24,
                    onChanged: (v) => cache
                        .setLimitMb(PlaybackCache.limitsMb[v.round()]),
                  ),
                ],
              ),
            ),
            ListTile(
              leading:
                  const Icon(Icons.delete_outline_rounded, color: Colors.white),
              title: const Text('Clear song cache',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                '${cache.cachedCount} cached tracks · ${_formatBytes(cache.usedBytes)} used',
                style: const TextStyle(color: Colors.white54),
              ),
              trailing: const Icon(Icons.chevron_right_rounded,
                  color: Colors.white54),
              onTap: () async {
                final freed = await cache.clearAll();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      freed > 0
                          ? 'Cleared ${_formatBytes(freed)} of cached songs'
                          : 'Song cache is already empty',
                    ),
                  ),
                );
              },
            ),
          ],
          ListTile(
            leading:
                const Icon(Icons.delete_outline_rounded, color: Colors.white),
            title: const Text('Clear image cache',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Frees memory used by album artwork',
                style: TextStyle(color: Colors.white54)),
            trailing:
                const Icon(Icons.chevron_right_rounded, color: Colors.white54),
            onTap: () {
              PaintingBinding.instance.imageCache.clear();
              PaintingBinding.instance.imageCache.clearLiveImages();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Image cache cleared')),
              );
            },
          ),
        ]),
      ],
    );
  }
}

class _RecommendationsSettingsPage extends StatelessWidget {
  const _RecommendationsSettingsPage();

  @override
  Widget build(BuildContext context) {
    final player = PlayerManager();
    return _SettingsSubPageScaffold(
      title: 'Recommendations',
      listenable: player,
      children: [
        _settingsCard([
          SwitchListTile(
            secondary:
                const Icon(Icons.recommend_outlined, color: Colors.white),
            title: const Text('Personalized recommendations',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text(
              'Use listening history and favorites on this device to pick artists.',
              style: TextStyle(color: Colors.white54),
            ),
            value: player.personalizedRecommendations,
            onChanged: player.setPersonalizedRecommendations,
          ),
          const ListeningContextSettings(),
          const LocalAdminTile(),
        ]),
      ],
    );
  }
}

class _MiscSettingsPage extends StatelessWidget {
  const _MiscSettingsPage();

  @override
  Widget build(BuildContext context) {
    return _SettingsSubPageScaffold(
      title: 'Miscellaneous',
      listenable: Listenable.merge([AppLogoService.currentLogo, AppPreferences.instance]),
      children: [
        _sectionHeader('PLAYER'),
        _settingsCard([
          SwitchListTile(
            secondary: const Icon(Icons.fullscreen_rounded, color: Colors.white),
            title: const Text(
              'Hide status bar in player',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Hides clock, battery and notification icons in full player',
              style: TextStyle(color: Colors.white54),
            ),
            value: AppPreferences.instance.hideStatusBarInPlayer,
            onChanged: AppPreferences.instance.setHideStatusBarInPlayer,
          ),
        ]),
        const SizedBox(height: 22),
        _sectionHeader('APP ICON'),
        _settingsCard([
          const AppLogoPickerSection(),
        ]),
        if (AppUpdateTile.available) ...[
          const SizedBox(height: 22),
          _sectionHeader('UPDATES'),
          _settingsCard([const AppUpdateTile()]),
        ],
      ],
    );
  }
}

class _SettingsSubPageScaffold extends StatelessWidget {
  final String title;
  final Listenable listenable;
  final List<Widget> children;

  const _SettingsSubPageScaffold({
    required this.title,
    required this.listenable,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text(
          title,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: Colors.white,
              ),
        ),
      ),
      body: ListenableBuilder(
        listenable: listenable,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 175),
          children: children,
        ),
      ),
    );
  }
}

Widget _sectionHeader(String title) {
  return Padding(
    padding: const EdgeInsets.only(left: 8, bottom: 8),
    child: Text(
      title,
      style: const TextStyle(
        color: Colors.white54,
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.0,
      ),
    ),
  );
}

Widget _settingsCard(List<Widget> controls) {
  return Material(
    color: const Color(0xFF141418),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (var index = 0; index < controls.length; index++) ...[
          if (index > 0)
            const Divider(height: 1, indent: 56, color: Colors.white10),
          controls[index],
        ],
      ],
    ),
  );
}

Widget _navTile({
  required IconData icon,
  required String title,
  required String subtitle,
  required VoidCallback onTap,
}) {
  return ListTile(
    leading: Icon(icon, color: Colors.white),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Text(subtitle, style: const TextStyle(color: Colors.white54)),
    trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
    onTap: onTap,
  );
}

String _cacheLabel(int mb) {
  if (mb == 0) return 'Off';
  if (mb >= 1024) return '${mb ~/ 1024} GB';
  return '$mb MB';
}

String _formatBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  final mb = bytes / (1024 * 1024);
  if (mb < 1) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(2)} GB';
  return '${mb.toStringAsFixed(1)} MB';
}
