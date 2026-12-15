import 'dart:convert';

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
import '../services/local_audio_service.dart';
import '../services/lyrics_appearance.dart';
import '../services/playback_cache.dart';
import '../services/player_manager.dart';
import '../services/settings_registry.dart';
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
  String? _homeHighlightId;
  bool? _onWifi;

  static const Set<String> _homeEntryIds = {
    'spotify_account',
    'youtube_music_account',
    'direct_source_stream',
    'wifi_stream_quality',
    'mobile_stream_quality',
    'data_saver',
  };

  @override
  void initState() {
    super.initState();
    _refreshNetworkStatus();
  }

  Future<void> _refreshNetworkStatus() async {
    final onWifi = await DownloadService().isOnWifi();
    if (mounted && _onWifi != onWifi) {
      setState(() => _onWifi = onWifi);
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
                _HighlightableSetting(
                  settingId: 'spotify_account',
                  highlightId: _homeHighlightId,
                  child: const SpotifyAccountTile(),
                ),
                _HighlightableSetting(
                  settingId: 'youtube_music_account',
                  highlightId: _homeHighlightId,
                  child: ListTile(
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
                _HighlightableSetting(
                  settingId: 'wifi_stream_quality',
                  highlightId: _homeHighlightId,
                  child: _buildNetworkQualityTile(
                    icon: Icons.wifi_rounded,
                    title: 'On Wi-Fi',
                    quality: audioSources.wifiStreamQuality,
                    inUse: _onWifi == true,
                    onChanged: (quality) => audioSources.setNetworkStreamQuality(
                      quality,
                      forWifi: true,
                    ),
                  ),
                ),
                _HighlightableSetting(
                  settingId: 'mobile_stream_quality',
                  highlightId: _homeHighlightId,
                  child: _buildNetworkQualityTile(
                    icon: Icons.signal_cellular_alt_rounded,
                    title: 'On mobile data',
                    quality: audioSources.mobileStreamQuality,
                    inUse: _onWifi == false,
                    onChanged: (quality) => audioSources.setNetworkStreamQuality(
                      quality,
                      forWifi: false,
                    ),
                  ),
                ),
                _HighlightableSetting(
                  settingId: 'direct_source_stream',
                  highlightId: _homeHighlightId,
                  child: SwitchListTile(
                    secondary: const Icon(Icons.high_quality_outlined,
                        color: Colors.white),
                    title: const Text('Direct Source Stream',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: const Text(
                      'Stream directly from lossless audio sources when available',
                      style: TextStyle(color: Colors.white54),
                    ),
                    value: audioSources.directSourceStream,
                    onChanged: audioSources.setDirectSourceStream,
                  ),
                ),
                _HighlightableSetting(
                  settingId: 'data_saver',
                  highlightId: _homeHighlightId,
                  child: SwitchListTile(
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
                  icon: Icons.tune_rounded,
                  title: 'Content Preferences',
                  subtitle: 'Hide Home shelves & square video thumbnails',
                  onTap: () =>
                      _openPage(context, const _ContentPreferencesPage()),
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
                  icon: Icons.speed_rounded,
                  title: 'Performance',
                  subtitle: 'Low-resource mode, 120fps motion, weather & data saver',
                  onTap: () =>
                      _openPage(context, const _PerformanceSettingsPage()),
                ),
                _navTile(
                  icon: Icons.folder_open_rounded,
                  title: 'Local Music',
                  subtitle: 'Scan device music & hide or restore folders',
                  onTap: () =>
                      _openPage(context, const _LocalMusicSettingsPage()),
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
                  icon: Icons.backup_outlined,
                  title: 'Backup and Restore',
                  subtitle: 'Export or restore settings backup',
                  onTap: () => _openPage(context, const _BackupRestorePage()),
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
                ListTile(
                  leading:
                      const Icon(Icons.watch_outlined, color: Colors.white54),
                  title: const Text('Wear OS',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text(
                    'No watch · Companion app not installed',
                    style: TextStyle(color: Colors.white54),
                  ),
                  trailing: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'Read-only',
                      style: TextStyle(
                        color: Colors.white54,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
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

  Widget _buildNetworkQualityTile({
    required IconData icon,
    required String title,
    required AudioQuality quality,
    required bool inUse,
    required ValueChanged<AudioQuality> onChanged,
  }) {
    return ListTile(
      leading: Icon(icon, color: Colors.white),
      title: Row(
        children: [
          Flexible(
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (inUse) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFFF6B6B).withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: const Color(0xFFFF6B6B).withValues(alpha: 0.45),
                ),
              ),
              child: const Text(
                'IN USE',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ],
        ],
      ),
      subtitle: Text(
        quality.streamingLabel,
        style: const TextStyle(color: Colors.white54),
      ),
      trailing: DropdownButton<AudioQuality>(
        value: quality,
        dropdownColor: const Color(0xFF1A1A22),
        underline: const SizedBox.shrink(),
        items: [
          for (final option in AudioQuality.values)
            DropdownMenuItem(value: option, child: Text(option.label)),
        ],
        onChanged: (option) {
          if (option != null) onChanged(option);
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
    final matches = SettingsRegistry.search(q);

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
            for (final entry in matches)
              _buildSearchResultTile(context, entry),
          ]),
      ],
    );
  }

  Widget _buildSearchResultTile(BuildContext context, SettingEntry entry) {
    final reason = entry.unavailableReason;
    final isUnavailable = reason != null;

    return ListTile(
      leading: Icon(
        _iconForEntry(entry),
        color: isUnavailable ? Colors.white38 : Colors.white,
      ),
      title: Text(
        entry.title,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: isUnavailable ? Colors.white60 : Colors.white,
        ),
      ),
      subtitle: isUnavailable
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.subtitle,
                  style: const TextStyle(color: Colors.white54),
                ),
                const SizedBox(height: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    reason,
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            )
          : Text(
              entry.subtitle,
              style: const TextStyle(color: Colors.white54),
            ),
      trailing: Icon(
        isUnavailable
            ? Icons.info_outline_rounded
            : Icons.chevron_right_rounded,
        color: Colors.white54,
      ),
      onTap: () {
        if (isUnavailable) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(reason)));
          return;
        }
        _navigateToEntry(context, entry);
      },
    );
  }

  void _navigateToEntry(BuildContext context, SettingEntry entry) {
    if (entry.category == SettingsCategory.home ||
        _homeEntryIds.contains(entry.id)) {
      _searchController.clear();
      setState(() {
        _query = '';
        _homeHighlightId = entry.id;
      });
      return;
    }

    final Widget page = switch (entry.category) {
      SettingsCategory.home => const SizedBox.shrink(),
      SettingsCategory.sources =>
        _SourcesSettingsPage(highlightId: entry.id),
      SettingsCategory.downloads =>
        _DownloadsSettingsPage(highlightId: entry.id),
      SettingsCategory.playback =>
        _PlaybackSettingsPage(highlightId: entry.id),
      SettingsCategory.contentPreferences =>
        _ContentPreferencesPage(highlightId: entry.id),
      SettingsCategory.appearance =>
        _AppearanceSettingsPage(highlightId: entry.id),
      SettingsCategory.haptics =>
        _HapticsSettingsPage(highlightId: entry.id),
      SettingsCategory.performance =>
        _PerformanceSettingsPage(highlightId: entry.id),
      SettingsCategory.localMusic =>
        _LocalMusicSettingsPage(highlightId: entry.id),
      SettingsCategory.storage =>
        _StorageSettingsPage(highlightId: entry.id),
      SettingsCategory.backupRestore =>
        _BackupRestorePage(highlightId: entry.id),
      SettingsCategory.recommendations =>
        _RecommendationsSettingsPage(highlightId: entry.id),
      SettingsCategory.misc => _MiscSettingsPage(highlightId: entry.id),
      SettingsCategory.wearOs => const SizedBox.shrink(),
    };

    if (entry.category == SettingsCategory.wearOs) return;
    _openPage(context, page);
  }

  IconData _iconForEntry(SettingEntry entry) {
    return switch (entry.category) {
      SettingsCategory.home => Icons.settings_outlined,
      SettingsCategory.sources => Icons.extension_outlined,
      SettingsCategory.downloads => Icons.download_for_offline_outlined,
      SettingsCategory.playback => Icons.play_circle_outline_rounded,
      SettingsCategory.contentPreferences => Icons.tune_rounded,
      SettingsCategory.appearance => Icons.palette_outlined,
      SettingsCategory.haptics => Icons.vibration_rounded,
      SettingsCategory.performance => Icons.speed_rounded,
      SettingsCategory.localMusic => Icons.folder_open_rounded,
      SettingsCategory.storage => Icons.storage_rounded,
      SettingsCategory.backupRestore => Icons.backup_outlined,
      SettingsCategory.recommendations => Icons.recommend_outlined,
      SettingsCategory.misc => Icons.more_horiz_rounded,
      SettingsCategory.wearOs => Icons.watch_outlined,
    };
  }

  void _openPage(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }
}

class _HighlightableSetting extends StatefulWidget {
  final String settingId;
  final String? highlightId;
  final Widget child;

  const _HighlightableSetting({
    required this.settingId,
    required this.highlightId,
    required this.child,
  });

  @override
  State<_HighlightableSetting> createState() => _HighlightableSettingState();
}

class _HighlightableSettingState extends State<_HighlightableSetting> {
  bool _highlighted = false;

  @override
  void initState() {
    super.initState();
    _triggerHighlightIfNeeded();
  }

  @override
  void didUpdateWidget(covariant _HighlightableSetting oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlightId != oldWidget.highlightId) {
      _triggerHighlightIfNeeded();
    }
  }

  void _triggerHighlightIfNeeded() {
    if (widget.highlightId == null || widget.highlightId != widget.settingId) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 300),
        alignment: 0.3,
        curve: Curves.easeOutCubic,
      );
      setState(() => _highlighted = true);
      Future.delayed(const Duration(milliseconds: 1400), () {
        if (mounted) {
          setState(() => _highlighted = false);
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: _highlighted
            ? const Color(0xFFFF6B6B).withValues(alpha: 0.14)
            : Colors.transparent,
        border: _highlighted
            ? Border.all(
                color: Colors.white.withValues(alpha: 0.22),
                width: 1,
              )
            : null,
      ),
      child: widget.child,
    );
  }
}

class _SourcesSettingsPage extends StatelessWidget {
  final String? highlightId;

  const _SourcesSettingsPage({this.highlightId});

  @override
  Widget build(BuildContext context) {
    final audioSources = AudioSources.instance;
    return _SettingsSubPageScaffold(
      title: 'Sources',
      listenable: audioSources,
      children: [
        _settingsCard([
          for (final type in AudioEndpoint.values)
            _HighlightableSetting(
              settingId: 'audio_sources',
              highlightId: highlightId,
              child: ListTile(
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
  final String? highlightId;

  const _DownloadsSettingsPage({this.highlightId});

  @override
  Widget build(BuildContext context) {
    final downloads = DownloadService();
    return _SettingsSubPageScaffold(
      title: 'Downloads',
      listenable: downloads,
      children: [
        _settingsCard([
          _HighlightableSetting(
            settingId: 'download_quality',
            highlightId: highlightId,
            child: const AudioQualityTile(forDownloads: true),
          ),
          _HighlightableSetting(
            settingId: 'download_wifi_only',
            highlightId: highlightId,
            child: SwitchListTile(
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
          ),
          _HighlightableSetting(
            settingId: 'download_liked_songs',
            highlightId: highlightId,
            child: SwitchListTile(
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
          ),
        ]),
      ],
    );
  }
}

class _PlaybackSettingsPage extends StatefulWidget {
  final String? highlightId;

  const _PlaybackSettingsPage({this.highlightId});

  @override
  State<_PlaybackSettingsPage> createState() => _PlaybackSettingsPageState();
}

class _PlaybackSettingsPageState extends State<_PlaybackSettingsPage> {
  @override
  void initState() {
    super.initState();
    PlayerManager().syncNativeAudioEffects();
  }

  String? get highlightId => widget.highlightId;

  String _formatRouteType(String raw) {
    return switch (raw.toLowerCase()) {
      'bluetooth' => 'Bluetooth',
      'wired' => 'Wired',
      'usb' => 'USB',
      'speaker' => 'Speaker',
      _ => 'Speaker',
    };
  }

  String _formatFreqHz(int hz) {
    if (hz >= 1000) {
      final khz = hz / 1000.0;
      return '${khz.toStringAsFixed(hz % 1000 == 0 ? 0 : 1)} kHz';
    }
    return '$hz Hz';
  }

  @override
  Widget build(BuildContext context) {
    final player = PlayerManager();
    final prefs = AppPreferences.instance;
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

    return _SettingsSubPageScaffold(
      title: 'Playback',
      listenable: Listenable.merge([player, prefs]),
      children: [
        _settingsCard([
          _HighlightableSetting(
            settingId: 'playback_speed',
            highlightId: highlightId,
            child: Padding(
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
          ),
          _HighlightableSetting(
            settingId: 'crossfade',
            highlightId: highlightId,
            child: Padding(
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
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15)),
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
          ),
          _HighlightableSetting(
            settingId: 'skip_silence',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary:
                  const Icon(Icons.volume_off_outlined, color: Colors.white),
              title: const Text('Skip silence',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Trim quiet gaps between phrases',
                  style: TextStyle(color: Colors.white54)),
              value: player.skipSilence,
              onChanged: (_) => player.toggleSkipSilence(),
            ),
          ),
          _HighlightableSetting(
            settingId: 'fade_out_on_pause',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary:
                  const Icon(Icons.nights_stay_outlined, color: Colors.white),
              title: const Text('Fade out before pausing',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Smoothly lowers volume before pausing',
                  style: TextStyle(color: Colors.white54)),
              value: player.fadeOutOnPause,
              onChanged: player.setFadeOutOnPause,
            ),
          ),
          _HighlightableSetting(
            settingId: 'sleep_timer',
            highlightId: highlightId,
            child: ListTile(
              leading:
                  const Icon(Icons.bedtime_outlined, color: Colors.white),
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
              trailing: const Icon(Icons.chevron_right_rounded,
                  color: Colors.white54),
              onTap: () => _showSleepTimerSheet(context, player),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.speaker_group_outlined, color: Colors.white),
            title: const Text('Output route', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('${player.activeOutputDevice} · ${_formatRouteType(player.activeRouteType)}', style: const TextStyle(color: Colors.white54)),
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text('Read-only', style: TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w600)),
            ),
          ),
          _HighlightableSetting(
            settingId: 'loudness_normalization',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.graphic_eq_rounded, color: Colors.white),
              title: const Text('Loudness normalization', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                !player.loudnessSupported
                    ? 'Unavailable on this device/route'
                    : (!prefs.loudnessNormalization
                        ? 'Off'
                        : (prefs.disableLoudnessOnSpeaker && player.isPhoneSpeaker
                            ? 'Bypassed on phone speaker'
                            : 'Active')),
                style: const TextStyle(color: Colors.white54),
              ),
              value: prefs.loudnessNormalization,
              onChanged: prefs.setLoudnessNormalization,
            ),
          ),
          _HighlightableSetting(
            settingId: 'disable_loudness_on_speaker',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.speaker_phone_outlined, color: Colors.white),
              title: const Text('Disable on phone speaker', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Bypass loudness normalization on built-in speaker', style: TextStyle(color: Colors.white54)),
              value: prefs.disableLoudnessOnSpeaker,
              onChanged: prefs.setDisableLoudnessOnSpeaker,
            ),
          ),
          _HighlightableSetting(
            settingId: 'spatial_audio',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.surround_sound_outlined, color: Colors.white),
              title: const Text('Spatial audio', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                !player.spatialSupported
                    ? 'Unavailable on this device or output route'
                    : (prefs.spatialAudio ? 'Active' : 'Off'),
                style: const TextStyle(color: Colors.white54),
              ),
              value: prefs.spatialAudio,
              onChanged: prefs.setSpatialAudio,
            ),
          ),
          _HighlightableSetting(
            settingId: 'in_app_equalizer',
            highlightId: highlightId,
            child: ListTile(
              leading: const Icon(Icons.tune_rounded, color: Colors.white),
              title: const Text('In-app Equalizer', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                player.eqSupported && player.eqBandCount > 0
                    ? (prefs.eqEnabled ? 'Enabled · ${player.eqBandCount} bands' : 'Off · ${player.eqBandCount} bands')
                    : 'Open hardware EQ or system equalizer',
                style: const TextStyle(color: Colors.white54),
              ),
              trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
              onTap: () => _showInAppEqualizerSheet(context, player, prefs),
            ),
          ),
          _HighlightableSetting(
            settingId: 'system_equalizer',
            highlightId: highlightId,
            child: ListTile(
              leading:
                  const Icon(Icons.equalizer_rounded, color: Colors.white),
              title: const Text('Equalizer',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Open system equalizer & tone controls',
                  style: TextStyle(color: Colors.white54)),
              trailing: const Icon(Icons.chevron_right_rounded,
                  color: Colors.white54),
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
  void _showInAppEqualizerSheet(
      BuildContext context, PlayerManager playerManager, AppPreferences prefs) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF12121A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return ListenableBuilder(
          listenable: Listenable.merge([playerManager, prefs]),
          builder: (context, _) {
            final supported =
                playerManager.eqSupported && playerManager.eqBandCount > 0;
            final bandCount = playerManager.eqBandCount;
            final freqs = playerManager.eqCenterFreqsHz;
            final minMb = playerManager.eqMinLevelMb;
            final maxMb = playerManager.eqMaxLevelMb > minMb
                ? playerManager.eqMaxLevelMb
                : minMb + 1;
            final stored = prefs.eqBandLevelsMb;
            final levels = List<int>.generate(
              bandCount,
              (i) => (i < stored.length ? stored[i] : 0).clamp(minMb, maxMb),
            );

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'In-App Equalizer',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (supported)
                          TextButton(
                            onPressed: () {
                              prefs.setEqBandLevelsMb(
                                  List<int>.filled(bandCount, 0));
                            },
                            child: const Text('Reset flat'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (!supported) ...[
                      const Text(
                        'Hardware equalizer bands are not available right now. Start playback first, or your current device/output route does not expose a hardware equalizer.',
                        style: TextStyle(color: Colors.white70, fontSize: 13.5),
                      ),
                      const SizedBox(height: 16),
                    ] else ...[
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Enable In-App Equalizer',
                          style: TextStyle(
                              color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                        value: prefs.eqEnabled,
                        onChanged: prefs.setEqEnabled,
                      ),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 320),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (int i = 0; i < bandCount; i++) ...[
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      i < freqs.length
                                          ? _formatFreqHz(freqs[i])
                                          : 'Band ${i + 1}',
                                      style: const TextStyle(
                                          color: Colors.white70,
                                          fontWeight: FontWeight.w600),
                                    ),
                                    Text(
                                      '${(levels[i] / 1000.0).toStringAsFixed(1)} dB',
                                      style: const TextStyle(
                                          color: Colors.white54,
                                          fontSize: 12.5),
                                    ),
                                  ],
                                ),
                                Slider(
                                  value: levels[i].toDouble(),
                                  min: minMb.toDouble(),
                                  max: maxMb.toDouble(),
                                  activeColor: Colors.white,
                                  inactiveColor: Colors.white24,
                                  onChanged: prefs.eqEnabled
                                      ? (val) {
                                          final updated =
                                              List<int>.from(levels);
                                          updated[i] = val.round();
                                          prefs.setEqBandLevelsMb(updated);
                                        }
                                      : null,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.equalizer_rounded),
                        label: const Text('Open System Equalizer'),
                        onPressed: () async {
                          final ok = await playerManager.openSystemEqualizer();
                          if (context.mounted && !ok) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                    'No system equalizer app found on this device.'),
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _ContentPreferencesPage extends StatelessWidget {
  final String? highlightId;

  const _ContentPreferencesPage({this.highlightId});

  @override
  Widget build(BuildContext context) {
    final prefs = AppPreferences.instance;
    return _SettingsSubPageScaffold(
      title: 'Content Preferences',
      listenable: prefs,
      children: [
        _sectionHeader('HOME FEED'),
        _settingsCard([
          _HighlightableSetting(
            settingId: 'content_hide_recents',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary:
                  const Icon(Icons.history_toggle_off, color: Colors.white),
              title: const Text('Hide Recents',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Remove the Recently Played shelf from the Home screen',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.hideRecents,
              onChanged: prefs.setHideRecents,
            ),
          ),
          _HighlightableSetting(
            settingId: 'content_hide_videos_home',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary:
                  const Icon(Icons.ondemand_video_outlined, color: Colors.white),
              title: const Text('Hide videos from Home',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Hide video carousels from the Home feed',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.hideVideosFromHome,
              onChanged: prefs.setHideVideosFromHome,
            ),
          ),
          _HighlightableSetting(
            settingId: 'content_hide_top_picks',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary:
                  const Icon(Icons.star_outline_rounded, color: Colors.white),
              title: const Text('Hide Top Picks',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Remove Top Picks recommendations from the Home screen',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.hideTopPicks,
              onChanged: prefs.setHideTopPicks,
            ),
          ),
          _HighlightableSetting(
            settingId: 'content_hide_find_mood',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary:
                  const Icon(Icons.mood_outlined, color: Colors.white),
              title: const Text('Hide Find Your Mood',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Remove the mood and genre discovery chips from Home',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.hideFindYourMood,
              onChanged: prefs.setHideFindYourMood,
            ),
          ),
          _HighlightableSetting(
            settingId: 'content_square_video_thumbs',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary:
                  const Icon(Icons.crop_square_rounded, color: Colors.white),
              title: const Text('Square video thumbnails',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Crop widescreen video artwork into square album-style tiles',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.squareVideoThumbnails,
              onChanged: prefs.setSquareVideoThumbnails,
            ),
          ),
        ]),
      ],
    );
  }
}

class _AppearanceSettingsPage extends StatelessWidget {
  final String? highlightId;

  const _AppearanceSettingsPage({this.highlightId});

  @override
  Widget build(BuildContext context) {
    final atmosphere = WeatherAtmosphere.instance;
    final player = PlayerManager();
    final prefs = AppPreferences.instance;

    return _SettingsSubPageScaffold(
      title: 'Appearance',
      listenable: Listenable.merge([
        atmosphere,
        player,
        AppHaptics(),
        LyricsSourcesConfig.instance,
        prefs,
      ]),
      children: [
        _settingsCard([
          _HighlightableSetting(
            settingId: 'player_theme',
            highlightId: highlightId,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Player theme',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Choose default, legacy, or simple black player style',
                    style: TextStyle(color: Colors.white54, fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1D1D24),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                    ),
                    child: Row(
                      children: [
                        for (final option in const [
                          (label: 'Default', value: 'default'),
                          (label: 'Legacy', value: 'legacy'),
                          (label: 'Simple', value: 'simple'),
                        ])
                          Expanded(
                            child: GestureDetector(
                              onTap: () => prefs.setPlayerTheme(option.value),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(
                                  color: prefs.playerTheme == option.value
                                      ? Colors.white.withValues(alpha: 0.18)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  option.label,
                                  style: TextStyle(
                                    color: prefs.playerTheme == option.value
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
          ),
          _HighlightableSetting(
            settingId: 'fullscreen_cover_art',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.crop_free_rounded, color: Colors.white),
              title: const Text(
                'Full-screen cover art',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Expand album artwork edge-to-edge in the player',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.fullScreenCoverArt,
              onChanged: prefs.setFullScreenCoverArt,
            ),
          ),
          _HighlightableSetting(
            settingId: 'reduce_dynamic_blur',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.blur_off_outlined, color: Colors.white),
              title: const Text(
                'Reduce dynamic blur',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Replace dynamic backdrop blur with solid surfaces',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.reduceDynamicBlur,
              onChanged: prefs.setReduceDynamicBlur,
            ),
          ),
          _HighlightableSetting(
            settingId: 'disable_blend_effects',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.layers_clear_outlined, color: Colors.white),
              title: const Text(
                'Disable blend effects',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Turn off color blending overlays in the player UI',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.disableBlendEffects,
              onChanged: prefs.setDisableBlendEffects,
            ),
          ),
          _HighlightableSetting(
            settingId: 'lyrics_style',
            highlightId: highlightId,
            child: ValueListenableBuilder<LyricsStyle>(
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
          ),
          _HighlightableSetting(
            settingId: 'weather_preview',
            highlightId: highlightId,
            child: ListTile(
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
          ),
          _HighlightableSetting(
            settingId: 'weather_intensity',
            highlightId: highlightId,
            child: Padding(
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
          ),
          _HighlightableSetting(
            settingId: 'shimmer_blur',
            highlightId: highlightId,
            child: SwitchListTile(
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
          ),
          _HighlightableSetting(
            settingId: 'multi_wave',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.waves_rounded, color: Colors.white),
              title: const Text('Multi-wave progress bar',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                  'Samsung-inspired overlapping multi-wave player slider',
                  style: TextStyle(color: Colors.white54)),
              value: atmosphere.multiWaveSlider,
              onChanged: atmosphere.setMultiWaveSlider,
            ),
          ),
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
            _HighlightableSetting(
              settingId: 'beat_waves',
              highlightId: highlightId,
              child: SwitchListTile(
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
            ),
          _HighlightableSetting(
            settingId: 'playful_errors',
            highlightId: highlightId,
            child: SwitchListTile(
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
          ),
          _HighlightableSetting(
            settingId: 'reduce_animation',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.motion_photos_off_outlined,
                  color: Colors.white),
              title: const Text('Reduce animation',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                  'Tones down transitions and turns off visual effects',
                  style: TextStyle(color: Colors.white54)),
              value: !AppHaptics().fluidMotion,
              onChanged: (reduce) {
                AppHaptics().setFluidMotion(!reduce);
                if (reduce) atmosphere.setEffectIntensity(0.0);
              },
            ),
          ),
          _HighlightableSetting(
            settingId: 'show_total_duration',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary:
                  const Icon(Icons.schedule_outlined, color: Colors.white),
              title: const Text('Show total duration',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Display total track length instead of remaining time on scrubber',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.showTotalDuration,
              onChanged: prefs.setShowTotalDuration,
            ),
          ),
        ]),
        const SizedBox(height: 22),
        _sectionHeader('LYRICS'),
        _settingsCard([
          _HighlightableSetting(
            settingId: 'blur_unfocused_lyrics',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary:
                  const Icon(Icons.blur_on_outlined, color: Colors.white),
              title: const Text('Blur unfocused lyrics',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Softly blur inactive lyric lines to emphasize the current line',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.blurUnfocusedLyrics,
              onChanged: prefs.setBlurUnfocusedLyrics,
            ),
          ),
          _HighlightableSetting(
            settingId: 'lyrics_sources',
            highlightId: highlightId,
            child: ListTile(
              leading: const Icon(Icons.format_list_numbered_rounded,
                  color: Colors.white),
              title: const Text('Lyrics sources',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                () {
                  final enabled = LyricsSourcesConfig.instance.order
                      .where((p) => LyricsSourcesConfig.instance.isEnabled(p))
                      .map((p) => p.label)
                      .toList();
                  return enabled.isEmpty ? 'None enabled' : enabled.join(', ');
                }(),
                style: const TextStyle(color: Colors.white54),
              ),
              trailing:
                  const Icon(Icons.chevron_right_rounded, color: Colors.white54),
              onTap: () => _showLyricsSourcesSheet(context),
            ),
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
                      'Drag to reorder. First match wins unless syllable lyrics are prioritized.',
                      style: TextStyle(fontSize: 13, color: Colors.white54),
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: ReorderableListView.builder(
                        shrinkWrap: true,
                        buildDefaultDragHandles: false,
                        itemCount: config.order.length,
                        onReorder: config.reorder,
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
  final String? highlightId;

  const _HapticsSettingsPage({this.highlightId});

  @override
  Widget build(BuildContext context) {
    final haptics = AppHaptics();
    return _SettingsSubPageScaffold(
      title: 'Feel & Haptics',
      listenable: haptics,
      children: [
        _settingsCard([
          _HighlightableSetting(
            settingId: 'haptic_strength',
            highlightId: highlightId,
            child: Padding(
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
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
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
          ),
          _HighlightableSetting(
            settingId: 'tab_vibration',
            highlightId: highlightId,
            child: SwitchListTile(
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
          ),
          _HighlightableSetting(
            settingId: 'player_vibration',
            highlightId: highlightId,
            child: SwitchListTile(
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
          ),
          _HighlightableSetting(
            settingId: 'fluid_120fps',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.speed_rounded, color: Colors.white),
              title: const Text('120fps fluid animations',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                  'Silky high-refresh spring curves & gesture feel',
                  style: TextStyle(color: Colors.white54)),
              value: haptics.fluidMotion,
              onChanged: haptics.setFluidMotion,
            ),
          ),
        ]),
      ],
    );
  }
}

class _PerformanceSettingsPage extends StatelessWidget {
  final String? highlightId;

  const _PerformanceSettingsPage({this.highlightId});

  @override
  Widget build(BuildContext context) {
    final prefs = AppPreferences.instance;
    final haptics = AppHaptics();
    final atmosphere = WeatherAtmosphere.instance;
    final player = PlayerManager();

    return _SettingsSubPageScaffold(
      title: 'Performance',
      listenable: Listenable.merge([prefs, haptics, atmosphere, player]),
      children: [
        _settingsCard([
          _HighlightableSetting(
            settingId: 'performance_low_resource',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.battery_saver_rounded, color: Colors.white),
              title: const Text(
                'Low-resource mode',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Reduces dynamic blur, weather particles, and 120fps motion to save battery & RAM',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.lowResourceMode,
              onChanged: (enabled) async {
                await prefs.setLowResourceMode(enabled);
                if (enabled) {
                  haptics.setFluidMotion(false);
                  atmosphere.setEffectIntensity(0.0);
                }
              },
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.speed_rounded, color: Colors.white),
            title: const Text(
              '120fps fluid animations',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Silky high-refresh spring curves & gesture feel',
              style: TextStyle(color: Colors.white54),
            ),
            value: haptics.fluidMotion,
            onChanged: haptics.setFluidMotion,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Weather animation intensity',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1D1D24),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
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
                            onTap: () => atmosphere.setEffectIntensity(level.value),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: (atmosphere.effectIntensity - level.value).abs() < 0.05
                                    ? Colors.white.withValues(alpha: 0.18)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                level.label,
                                style: TextStyle(
                                  color: (atmosphere.effectIntensity - level.value).abs() < 0.05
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
            secondary: const Icon(Icons.data_saver_on_outlined, color: Colors.white),
            title: const Text(
              'Data saver',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Use lower-bitrate audio and skip preloading',
              style: TextStyle(color: Colors.white54),
            ),
            value: player.dataSaverMode,
            onChanged: (_) => player.toggleDataSaverMode(),
          ),
        ]),
      ],
    );
  }
}

class _LocalMusicSettingsPage extends StatefulWidget {
  final String? highlightId;

  const _LocalMusicSettingsPage({this.highlightId});

  @override
  State<_LocalMusicSettingsPage> createState() => _LocalMusicSettingsPageState();
}

class _LocalMusicSettingsPageState extends State<_LocalMusicSettingsPage> {
  final LocalAudioService _localAudio = LocalAudioService();
  bool _scanning = false;
  LocalAudioScanResult? _scanResult;
  Set<String> _excludedFolders = <String>{};

  @override
  void initState() {
    super.initState();
    _loadExcludedFolders();
  }

  Future<void> _loadExcludedFolders() async {
    final excluded = await _localAudio.getExcludedFolders();
    if (mounted) { setState(() => _excludedFolders = excluded); }
  }

  Future<void> _scanDeviceMusic() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    final result = await _localAudio.scanDeviceMusic();
    final excluded = await _localAudio.getExcludedFolders();
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _scanResult = result;
      _excludedFolders = excluded;
    });
  }

  Future<void> _toggleFolder(String folder, bool currentlyExcluded) async {
    if (currentlyExcluded) {
      await _localAudio.restoreFolder(folder);
    } else {
      await _localAudio.excludeFolder(folder);
    }
    await _loadExcludedFolders();
  }

  @override
  Widget build(BuildContext context) {
    final discovered = _scanResult?.folders ?? const <String, int>{};
    final allFolders = <String>{...discovered.keys, ..._excludedFolders}.toList()..sort();

    return _SettingsSubPageScaffold(
      title: 'Local Music',
      listenable: Listenable.merge(const []),
        children: [
        _settingsCard([
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _scanning ? null : _scanDeviceMusic,
                    icon: _scanning
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded),
                    label: Text(_scanning ? 'Scanning device music...' : 'Scan device music'),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  "Hiding a folder removes it from SoulStream's library only — files on your device are never deleted.",
                  style: TextStyle(color: Colors.white54, fontSize: 12.5),
                ),
              ],
            ),
          ),
          if (_scanResult?.permissionDenied == true)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Row(
                children: [
                  Icon(Icons.lock_outline_rounded, color: Colors.orangeAccent, size: 18),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Storage/audio permission denied. Grant audio permission in system settings to scan device music.',
                      style: TextStyle(color: Colors.orangeAccent, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
          _HighlightableSetting(
            settingId: 'local_music_folders',
            highlightId: widget.highlightId,
            child: allFolders.isEmpty
                ? const Padding(
                    padding: EdgeInsets.fromLTRB(16, 6, 16, 16),
                    child: Text(
                      'Tap "Scan device music" to discover audio folders on this device.',
                      style: TextStyle(color: Colors.white54, fontSize: 13),
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final folder in allFolders)
                        ListTile(
                          leading: Icon(
                            _excludedFolders.contains(folder)
                                ? Icons.folder_off_outlined
                                : Icons.folder_outlined,
                            color: _excludedFolders.contains(folder)
                                ? Colors.white38
                                : Colors.white,
                          ),
                          title: Text(
                            folder,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: _excludedFolders.contains(folder)
                                  ? Colors.white54
                                  : Colors.white,
                            ),
                          ),
                          subtitle: Text(
                            discovered.containsKey(folder)
                                ? '${discovered[folder]} ${discovered[folder] == 1 ? 'track' : 'tracks'}${_excludedFolders.contains(folder) ? ' · Hidden' : ''}'
                                : 'Hidden folder',
                            style: const TextStyle(color: Colors.white54),
                          ),
                          trailing: TextButton(
                            onPressed: () => _toggleFolder(
                              folder,
                              _excludedFolders.contains(folder),
                            ),
                            child: Text(
                              _excludedFolders.contains(folder) ? 'Restore' : 'Hide',
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ]),
      ],
    );
  }
}

class _StorageSettingsPage extends StatelessWidget {
  final String? highlightId;

  const _StorageSettingsPage({this.highlightId});

  @override
  Widget build(BuildContext context) {
    final cache = PlaybackCache.instance;
    final limitIndex = PlaybackCache.limitsMb
        .indexOf(cache.limitMb)
        .clamp(0, PlaybackCache.limitsMb.length - 1);

    return _SettingsSubPageScaffold(
      title: 'Storage',
      listenable: cache,
      children: [
        _settingsCard([
          if (PlaybackCache.supported) ...[
            _HighlightableSetting(
              settingId: 'song_cache_limit',
              highlightId: highlightId,
              child: Padding(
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
                      onChanged: (v) =>
                          cache.setLimitMb(PlaybackCache.limitsMb[v.round()]),
                    ),
                  ],
                ),
              ),
            ),
            _HighlightableSetting(
              settingId: 'clear_song_cache',
              highlightId: highlightId,
              child: ListTile(
                leading: const Icon(Icons.delete_outline_rounded,
                    color: Colors.white),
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
            ),
          ],
          _HighlightableSetting(
            settingId: 'clear_image_cache',
            highlightId: highlightId,
            child: ListTile(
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
          ),
        ]),
      ],
    );
  }
}

class _BackupRestorePage extends StatelessWidget {
  final String? highlightId;

  const _BackupRestorePage({this.highlightId});

  @override
  Widget build(BuildContext context) {
    return _SettingsSubPageScaffold(
      title: 'Backup and Restore',
      listenable: AppPreferences.instance,
      children: [
        _sectionHeader('SETTINGS BACKUP'),
        _settingsCard([
          _HighlightableSetting(
            settingId: 'backup_export',
            highlightId: highlightId,
            child: ListTile(
              leading:
                  const Icon(Icons.upload_file_outlined, color: Colors.white),
              title: const Text('Export settings backup',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Preview JSON backup and copy to clipboard (excludes tokens)',
                style: TextStyle(color: Colors.white54),
              ),
              trailing:
                  const Icon(Icons.chevron_right_rounded, color: Colors.white54),
              onTap: () => _showExportDialog(context),
            ),
          ),
          _HighlightableSetting(
            settingId: 'backup_import',
            highlightId: highlightId,
            child: ListTile(
              leading:
                  const Icon(Icons.download_outlined, color: Colors.white),
              title: const Text('Restore settings backup',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Paste backup JSON to validate and restore preferences',
                style: TextStyle(color: Colors.white54),
              ),
              trailing:
                  const Icon(Icons.chevron_right_rounded, color: Colors.white54),
              onTap: () => _showRestoreDialog(context),
            ),
          ),
        ]),
      ],
    );
  }

  Future<void> _showExportDialog(BuildContext context) async {
    final backup = AppPreferences.instance.exportBackup();
    final jsonText = const JsonEncoder.withIndent('  ').convert(backup);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141418),
        title: const Text(
          'Export settings backup',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Tokens, passwords, and account credentials are excluded from this backup.',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0D0D11),
                    borderRadius: BorderRadius.circular(12),
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      jsonText,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: const Text('Copy JSON'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: jsonText));
              if (!ctx.mounted) return;
              Navigator.of(ctx).pop();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Backup JSON copied to clipboard')),
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showRestoreDialog(BuildContext context) async {
    final controller = TextEditingController();
    Map<String, dynamic>? parsedBackup;
    List<String> previewKeys = const [];
    String? errorText;

    void parseInput(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) {
        parsedBackup = null;
        previewKeys = const [];
        errorText = null;
        return;
      }
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is! Map<String, dynamic>) {
          parsedBackup = null;
          previewKeys = const [];
          errorText = 'Backup must be a JSON object.';
          return;
        }
        if (decoded['schemaVersion'] != AppPreferences.backupSchemaVersion) {
          parsedBackup = null;
          previewKeys = const [];
          errorText =
              'Unsupported schemaVersion (expected ${AppPreferences.backupSchemaVersion}).';
          return;
        }
        final rawPrefs = decoded['preferences'];
        final Map<dynamic, dynamic> source =
            rawPrefs is Map ? rawPrefs : decoded;
        final keys = source.entries
            .where((e) => e.key != 'schemaVersion' && e.value is bool)
            .map((e) => '${e.key}: ${e.value}')
            .toList();
        if (keys.isEmpty) {
          parsedBackup = null;
          previewKeys = const [];
          errorText = 'No valid preference keys found in backup.';
          return;
        }
        parsedBackup = decoded;
        previewKeys = keys;
        errorText = null;
      } catch (_) {
        parsedBackup = null;
        previewKeys = const [];
        errorText = 'Invalid JSON syntax.';
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF141418),
          title: const Text(
            'Restore settings backup',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: controller,
                    maxLines: 6,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      color: Colors.white,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Paste SoulStream backup JSON here...',
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: const Color(0xFF0D0D11),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onChanged: (value) {
                      setDialogState(() => parseInput(value));
                    },
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorText!,
                      style: const TextStyle(
                          color: Color(0xFFFF6B6B), fontSize: 12.5),
                    ),
                  ],
                  if (previewKeys.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Ready to restore ${previewKeys.length} preference${previewKeys.length == 1 ? '' : 's'}:',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D0D11),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final item in previewKeys)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 1.5),
                              child: Text(
                                item,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11.5,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: parsedBackup == null
                  ? null
                  : () async {
                      final restored = await AppPreferences.instance
                          .importBackup(parsedBackup!);
                      if (!ctx.mounted) return;
                      Navigator.of(ctx).pop();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Restored $restored setting${restored == 1 ? '' : 's'} from backup',
                          ),
                        ),
                      );
                    },
              child: const Text('Restore'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
  }
}

class _RecommendationsSettingsPage extends StatelessWidget {
  final String? highlightId;

  const _RecommendationsSettingsPage({this.highlightId});

  @override
  Widget build(BuildContext context) {
    final player = PlayerManager();
    return _SettingsSubPageScaffold(
      title: 'Recommendations',
      listenable: player,
      children: [
        _settingsCard([
          _HighlightableSetting(
            settingId: 'personalized_recs',
            highlightId: highlightId,
            child: SwitchListTile(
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
          ),
          const ListeningContextSettings(),
          const LocalAdminTile(),
        ]),
      ],
    );
  }
}

class _MiscSettingsPage extends StatelessWidget {
  final String? highlightId;

  const _MiscSettingsPage({this.highlightId});

  @override
  Widget build(BuildContext context) {
    final prefs = AppPreferences.instance;
    return _SettingsSubPageScaffold(
      title: 'Miscellaneous',
      listenable: Listenable.merge([AppLogoService.currentLogo, prefs]),
      children: [
        _sectionHeader('PLAYER'),
        _settingsCard([
          _HighlightableSetting(
            settingId: 'play_next_on_swipe',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.swipe_right_rounded, color: Colors.white),
              title: const Text(
                'Play next on swipe',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Swipe tracks in lists to queue them next',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.playNextOnSwipe,
              onChanged: prefs.setPlayNextOnSwipe,
            ),
          ),
          _HighlightableSetting(
            settingId: 'stop_on_task_removed',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.power_settings_new_rounded, color: Colors.white),
              title: const Text(
                'Stop music on close from Recents',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Stop audio playback when SoulStream is swiped away from Recents',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.stopOnTaskRemoved,
              onChanged: prefs.setStopOnTaskRemoved,
            ),
          ),
          _HighlightableSetting(
            settingId: 'show_queue_history',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.history_rounded, color: Colors.white),
              title: const Text(
                'Show queue history',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Display recently played tracks above Now Playing in the queue sheet',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.showQueueHistory,
              onChanged: prefs.setShowQueueHistory,
            ),
          ),
          _HighlightableSetting(
            settingId: 'hide_status_bar',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary:
                  const Icon(Icons.fullscreen_rounded, color: Colors.white),
              title: const Text(
                'Hide status bar in player',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Hides clock, battery and notification icons in full player',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.hideStatusBarInPlayer,
              onChanged: prefs.setHideStatusBarInPlayer,
            ),
          ),
          _HighlightableSetting(
            settingId: 'no_repeat_session',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.repeat_one_on_outlined,
                  color: Colors.white),
              title: const Text(
                "Don't repeat songs in current session",
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Avoid replaying recently heard tracks in the current session',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.noRepeatInSession,
              onChanged: prefs.setNoRepeatInSession,
            ),
          ),
          _HighlightableSetting(
            settingId: 'hide_song_status',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.visibility_off_outlined,
                  color: Colors.white),
              title: const Text(
                'Hide song status',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Hide codec, bitrate, and source badges on the player screen',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.hideSongStatus,
              onChanged: prefs.setHideSongStatus,
            ),
          ),
          _HighlightableSetting(
            settingId: 'show_stats_for_nerds',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.analytics_outlined,
                  color: Colors.white),
              title: const Text(
                'Show stats for nerds',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Show detailed stream diagnostics, buffer, and codec telemetry',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.showStatsForNerds,
              onChanged: prefs.setShowStatsForNerds,
            ),
          ),
        ]),
        const SizedBox(height: 22),
        _sectionHeader('APP ICON'),
        _settingsCard([
          _HighlightableSetting(
            settingId: 'app_icon',
            highlightId: highlightId,
            child: const AppLogoPickerSection(),
          ),
        ]),
        if (AppUpdateTile.available) ...[
          const SizedBox(height: 22),
          _sectionHeader('UPDATES'),
          _settingsCard([
            _HighlightableSetting(
              settingId: 'app_updates',
              highlightId: highlightId,
              child: const AppUpdateTile(),
            ),
          ]),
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
