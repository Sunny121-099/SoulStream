import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../widgets/glass_overlays.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/app_haptics.dart';
import '../services/app_logo_service.dart';
import '../services/app_preferences.dart';
import '../services/soul_color_mode.dart';
import '../services/lyrics_service.dart';
import '../services/audio_sources.dart';
import '../services/navidrome_audio_source.dart';
import '../services/download_service.dart';
import '../services/lyrics_appearance.dart';
import '../services/playback_cache.dart';
import '../services/playback_engine_config.dart';
import '../services/player_manager.dart';
import '../services/settings_registry.dart';
import '../services/weather_atmosphere.dart';
import '../services/youtube_music_auth.dart';
import '../services/youtube_history_sync.dart';
import '../services/listener_identity.dart';
import '../services/listening_context.dart';
import '../widgets/app_update_tile.dart';
import '../widgets/analytics_consent_card.dart';
import '../widgets/audio_quality_tile.dart';
import '../widgets/listening_context_settings.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/samsung_weather_canvas.dart';
import '../widgets/soulmate_entry.dart';
import 'local_admin_screen.dart';
import 'about_soulstream_screen.dart';
import 'audio_converter_screen.dart';
import 'hidden_recommendations_screen.dart';
import 'soul_ai_activity_screen.dart';
import 'spotify_account_stub.dart'
    if (dart.library.io) 'spotify_account_screen.dart'
    if (dart.library.js_interop) 'spotify_account_web.dart';
import 'youtube_music_signin_screen.dart';

class SettingsFooter extends StatelessWidget {
  const SettingsFooter({super.key, required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;
    final text = 'Crafted for $name by Sunny';
    const style = TextStyle(color: Colors.white60, fontSize: 12);
    const heart = Text('♡', style: TextStyle(color: Colors.white70, fontSize: 15));
    return Semantics(
      label: '$text ♡',
      excludeSemantics: true,
      child: Center(
        child: Wrap(
          spacing: 4,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(text, style: style, textAlign: TextAlign.center),
            if (reduce)
              heart
            else
              TweenAnimationBuilder<double>(
                key: ValueKey(name),
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 650),
                builder: (_, t, child) {
                  final phase = t < .4 ? t / .4 : (1 - t) / .6;
                  return Transform.scale(
                    scale: 1 + .18 * Curves.easeInOut.transform(phase.clamp(0.0, 1.0)),
                    child: child,
                  );
                },
                child: heart,
              ),
          ],
        ),
      ),
    );
  }
}

/// Resolve from the same account source as Soulmate, including a cold-start
/// native Spotify connection. Never show the room-only alias or device model.
class ConnectedSettingsFooter extends StatefulWidget {
  const ConnectedSettingsFooter({super.key});

  @override
  State<ConnectedSettingsFooter> createState() => _ConnectedSettingsFooterState();
}

class _ConnectedSettingsFooterState extends State<ConnectedSettingsFooter> {
  String _name = 'you';
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _name = ListenerIdentity.immediateName ?? 'you';
    ListenerIdentity.changes.addListener(_refresh);
    _refresh();
  }

  void _refresh() {
    final generation = ++_generation;
    // Immediately remove an obsolete account label; a late response from
    // that session cannot replace the next account's label.
    final immediate = ListenerIdentity.immediateName ?? 'you';
    if (mounted && immediate != _name) setState(() => _name = immediate);
    unawaited(_resolve(generation));
  }

  Future<void> _resolve(int generation) async {
    final identity = await ListenerIdentity.current();
    if (!mounted || generation != _generation) return;
    final name = identity.name ?? 'you';
    if (name != _name) setState(() => _name = name);
  }

  @override
  void dispose() {
    _generation++;
    ListenerIdentity.changes.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SettingsFooter(name: _name);
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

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
      backgroundColor: SoulPalette.tab(context),
      appBar: AppBar(
        backgroundColor: SoulPalette.page(context),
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
              _sectionHeader('ACCOUNTS'),
              _settingsCard([
                _navTile(
                  icon: Icons.account_circle_outlined,
                  title: 'Account',
                  subtitle: 'Spotify & YouTube Music',
                  onTap: () => _openPage(context, const _AccountSettingsPage()),
                ),
                if (SoulmateConfigScope.maybeControllerOf(context) != null)
                  const SoulmateEntry(),
              ]),
              const SizedBox(height: 22),
              _sectionHeader('MUSIC'),
              _settingsCard([
                _navTile(
                  icon: Icons.download_for_offline_outlined,
                  title: 'Downloads',
                  subtitle: 'Quality, Wi-Fi only & auto-download likes',
                  onTap: () =>
                      _openPage(context, const _DownloadsSettingsPage()),
                ),
                                  _navTile(
                  icon: Icons.swap_horiz_rounded,
                  title: 'Audio Converter',
                  subtitle: 'Convert audio files (ALAC, FLAC, WAV, MP3, AAC, Opus)',
                  onTap: () => _openPage(context, const AudioConverterScreen()),
                ),
                _navTile(
                  icon: Icons.play_circle_outline_rounded,
                  title: 'Playback',
                  subtitle: 'Output, DAC, bit-perfect, loudness, automix & EQ',
                  onTap: () =>
                      _openPage(context, const _PlaybackSettingsPage()),
                ),
                _navTile(
                  icon: Icons.tune_rounded,
                  title: 'Content Preferences',
                  subtitle: 'Music-only tracks, Home shelves & video thumbnails',
                  onTap: () =>
                      _openPage(context, const _ContentPreferencesPage()),
                ),
              ]),
              const SizedBox(height: 22),
              _sectionHeader('APP EXPERIENCE'),
              _settingsCard([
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
                  subtitle: 'Vibration strength and playback feedback',
                  onTap: () =>
                      _openPage(context, const _HapticsSettingsPage()),
                ),
              ]),
              const SizedBox(height: 22),
              _sectionHeader('MANAGE APP'),
              _settingsCard([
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
                  icon: Icons.privacy_tip_outlined,
                  title: 'Privacy & analytics',
                  subtitle: 'Optional usage statistics & local consent',
                  onTap: () => _openPage(context, const AnalyticsPrivacyScreen()),
                ),
                _navTile(
                  icon: Icons.more_horiz_rounded,
                  title: 'Miscellaneous',
                  subtitle: 'App icon themes & app updates',
                  onTap: () => _openPage(context, const _MiscSettingsPage()),
                ),
              ]),
              const SizedBox(height: 28),
              const SoulStreamAboutFooter(),
              const SizedBox(height: 6),
              const ConnectedSettingsFooter(),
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
    final matches = SettingsRegistry.search(q);
    final showSoulmate = SoulmateConfigScope.maybeControllerOf(context) != null &&
        SoulmateEntry.matchesQuery(q);
    final showAccount = <String>['account','accounts','spotify','youtube music','youtube','sign in','sign out','login'].any((word) => word.contains(q));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 175),
      children: [
        _buildSearchBar(),
        const SizedBox(height: 18),
        if (matches.isEmpty && !showSoulmate && !showAccount)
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
            if (showAccount) _navTile(icon: Icons.account_circle_outlined, title: 'Account',
                subtitle: 'Spotify & YouTube Music', onTap: () => _openPage(context, const _AccountSettingsPage())),
            if (showSoulmate) const SoulmateEntry(),
          for (final entry in matches)
              _navTile(
                icon: _iconForCategory(entry.category),
                title: entry.title,
                subtitle: entry.subtitle,
                onTap: () => _openCategoryForEntry(context, entry),
              ),
          ]),
      ],
    );
  }

  IconData _iconForCategory(SettingsCategory category) {
    switch (category) {
      case SettingsCategory.playback:
        return Icons.play_circle_outline_rounded;
      case SettingsCategory.contentPreferences:
        return Icons.tune_rounded;
      case SettingsCategory.appearance:
        return Icons.palette_outlined;
      case SettingsCategory.sources:
        return Icons.extension_outlined;
      case SettingsCategory.downloads:
        return Icons.download_for_offline_outlined;
      case SettingsCategory.storage:
        return Icons.storage_rounded;
      case SettingsCategory.haptics:
        return Icons.vibration_rounded;
      case SettingsCategory.recommendations:
        return Icons.recommend_outlined;
      case SettingsCategory.misc:
        return Icons.more_horiz_rounded;
    }
  }

  void _openCategoryForEntry(BuildContext context, SettingsControlEntry entry) {
    if (entry.id == 'analytics_privacy') {
      _openPage(context, const AnalyticsPrivacyScreen());
      return;
    }
    if (entry.id == 'about_soulstream') {
      _openPage(context, const AboutSoulStreamScreen());
      return;
    }
    switch (entry.category) {
      case SettingsCategory.playback:
        _openPage(context, _PlaybackSettingsPage(highlightId: entry.id));
      case SettingsCategory.contentPreferences:
        _openPage(context, _ContentPreferencesPage(highlightId: entry.id));
      case SettingsCategory.appearance:
        _openPage(context, const _AppearanceSettingsPage());
      case SettingsCategory.sources:
        _openPage(context, const _SourcesSettingsPage());
      case SettingsCategory.downloads:
        _openPage(context, const _DownloadsSettingsPage());
      case SettingsCategory.storage:
        _openPage(context, const _StorageSettingsPage());
      case SettingsCategory.haptics:
        _openPage(context, const _HapticsSettingsPage());
      case SettingsCategory.recommendations:
        _openPage(context, const _RecommendationsSettingsPage());
      case SettingsCategory.misc:
        _openPage(context, const _MiscSettingsPage());
    }
  }

  void _openPage(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }
}

class _AccountSettingsPage extends StatelessWidget {
  const _AccountSettingsPage();
  @override
  Widget build(BuildContext context) {
    final ytmAuth = YouTubeMusicAuth();
    return _SettingsSubPageScaffold(
      title: 'Account',
      listenable: Listenable.merge([ytmAuth, PlayerManager()]),
      childrenBuilder: (context) => [_settingsCard([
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
                if (ytmAuth.isSignedIn) ...[
                  SwitchListTile(
                    key: const Key('ytm_liked_songs_consent'),
                    title: const Text('Sync YouTube Music liked songs'),
                    subtitle: const Text('Show account likes alongside device favorites. Turning this off removes only the account view.'),
                    value: ytmAuth.likedSongsImportEnabled,
                    onChanged: (enabled) async {
                      try {
                        await ytmAuth.setLikedSongsImportEnabled(enabled);
                        if (enabled) await PlayerManager().syncYouTubeLikes();
                      } catch (_) {
                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Could not save liked songs permission.')));
                      }
                    },
                  ),
                  if (ytmAuth.likedSongsImportEnabled) ListTile(
                    title: const Text('Liked songs sync details'),
                    subtitle: Text(PlayerManager().youtubeLikesDiagnostics ??
                        (PlayerManager().isSyncingYouTubeLikes ? 'Reading account likes…' : 'Waiting for sync')),
                    trailing: IconButton(
                      tooltip: 'Refresh account liked songs',
                      onPressed: PlayerManager().isSyncingYouTubeLikes ? null : PlayerManager().syncYouTubeLikes,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ),
                ],
      ])],
    );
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
      childrenBuilder: (context) => [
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
          if (audioSources.supportsPersonalLossless)
            ListTile(
              leading: const Icon(Icons.library_music_outlined, color: Colors.white),
              title: const Text('Navidrome / OpenSubsonic',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                audioSources.navidrome.connected
                    ? '${audioSources.navidrome.server!.host} · session connected'
                    : 'Optional personal FLAC library · HTTPS only',
                style: const TextStyle(color: Colors.white54),
              ),
              trailing: const Icon(Icons.chevron_right_rounded,
                  color: Colors.white54),
              onTap: () => _editNavidrome(context, audioSources.navidrome),
            ),
        ]),
      ],
    );
  }

  Future<void> _editNavidrome(
      BuildContext context, NavidromeAudioSource source) async {
    final form = GlobalKey<FormState>();
    var address = source.server?.toString() ?? '';
    var apiKey = '';
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => SoulGlassAlertDialog(
        title: const Text('Navidrome / OpenSubsonic'),
        content: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Connect a library you own or are authorized to access. '
                  'In Lossless mode YouTube remains first; original FLAC from '
                  'this library is an optional fallback. The connection and '
                  'API key are kept only until you disconnect or restart the app. '
                  'Create a revocable API key in Navidrome’s Players & API keys.',
                ),
                TextFormField(
                  initialValue: address,
                  decoration: const InputDecoration(
                    labelText: 'HTTPS server base URL',
                    hintText: 'https://music.example.com',
                  ),
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (value) => address = value,
                  validator: (value) =>
                      NavidromeAudioSource.parseServer(value ?? '') == null
                          ? 'Enter your HTTPS server base URL.'
                          : null,
                ),
                TextFormField(
                  decoration: const InputDecoration(
                    labelText: 'Revocable API key (not password)',
                  ),
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  onChanged: (value) => apiKey = value,
                  validator: (value) =>
                      NavidromeAudioSource.validApiKey(value?.trim() ?? '')
                          ? null
                          : 'Enter a valid API key.',
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (source.connected)
            TextButton(
              onPressed: () {
                source.disconnect();
                Navigator.of(dialogContext).pop(false);
              },
              child: const Text('Disconnect'),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.of(dialogContext).pop(true);
              }
            },
            child: const Text('Connect'),
          ),
        ],
      ),
    );
    if (saved == true) {
      final connected = await source.connect(address, apiKey);
      apiKey = '';
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(connected
              ? 'Personal library connected for this session.'
              : 'Could not connect. Check HTTPS and the API key.'),
        ));
      }
    }
    apiKey = '';
  }

  Future<void> _editAudioEndpoint(
      BuildContext context, AudioSources sources, AudioEndpoint type) async {
    final form = GlobalKey<FormState>();
    var input = sources.endpoint(type)?.toString() ?? '';
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => SoulGlassAlertDialog(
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
      listenable: Listenable.merge([downloads, PlayerManager(), AppPreferences.instance]),
      childrenBuilder: (context) => [
        _settingsCard([
          const AudioQualityTile(forDownloads: true),
          SwitchListTile(
            secondary: const Icon(Icons.sd_storage_rounded, color: Colors.white),
            title: const Text('Save to your storage device',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text(
              'On: new downloads appear in Downloads/SoulStream on Android 10+ when available. '
              'Off: keep new downloads in SoulStream only. Existing downloads stay where they are.',
              style: TextStyle(color: Colors.white54),
            ),
            value: downloads.saveToStorageDevice,
            onChanged: downloads.storageChoiceSaving
                ? null
                : (v) => _runToggleAction(
                    context, () => downloads.setSaveToStorageDevice(v)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.wifi_rounded, color: Colors.white),
            title: const Text('Download over Wi-Fi only',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text(
              'Block downloads when connected on mobile data',
              style: TextStyle(color: Colors.white54),
            ),
            value: downloads.wifiOnly,
            onChanged: (v) => _runToggleAction(context, () => downloads.setWifiOnly(v)),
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

class _HighlightableSetting extends StatefulWidget {
  final String settingId;
  final String? highlightId;
  final Widget child;

  const _HighlightableSetting({
    required this.settingId,
    this.highlightId,
    required this.child,
  });

  @override
  State<_HighlightableSetting> createState() => _HighlightableSettingState();
}

class _HighlightableSettingState extends State<_HighlightableSetting> {
  bool _highlighted = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _maybeHighlight();
  }

  @override
  void didUpdateWidget(covariant _HighlightableSetting oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlightId != oldWidget.highlightId) {
      _maybeHighlight();
    }
  }

  void _maybeHighlight() {
    if (widget.highlightId == null || widget.highlightId != widget.settingId) {
      return;
    }
    _timer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 300),
        alignment: 0.3,
      );
      setState(() => _highlighted = true);
      _timer = Timer(const Duration(milliseconds: 1400), () {
        if (mounted) {
          setState(() => _highlighted = false);
        }
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
      color: _highlighted
          ? Colors.white.withValues(alpha: 0.12)
          : Colors.transparent,
      child: widget.child,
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
      childrenBuilder: (context) => [
        _settingsCard([
          _HighlightableSetting(
            settingId: 'content_prefer_music_only',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.music_note_rounded, color: Colors.white),
              title: const Text('Prefer music-only version',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Swap queued music videos for matching official audio tracks',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.preferMusicOnlyVersion,
              onChanged: (v) => _runToggleAction(context, () => prefs.setPreferMusicOnlyVersion(v), readError: () => prefs.saveError),
            ),
          ),
          _HighlightableSetting(
            settingId: 'content_prefer_original_recordings',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.album_outlined, color: Colors.white),
              title: const Text('Prefer original recordings',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Prefer originals in recommendations and AutoPlay; labeled covers, remixes and edits remain available in Search.',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.preferOriginalRecordings,
              onChanged: (v) => _runToggleAction(context,
                  () => prefs.setPreferOriginalRecordings(v), readError: () => prefs.saveError),
            ),
          ),
          _HighlightableSetting(
            settingId: 'content_hide_recents',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.history_rounded, color: Colors.white),
              title: const Text('Hide Recents',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Hide the recently played shelf from Home',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.hideRecents,
              onChanged: (v) => _runToggleAction(context, () => prefs.setHideRecents(v), readError: () => prefs.saveError),
            ),
          ),
          _HighlightableSetting(
            settingId: 'content_hide_videos_from_home',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.videocam_off_outlined, color: Colors.white),
              title: const Text('Hide videos from Home',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Remove music video shelves from the Home feed',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.hideVideosFromHome,
              onChanged: (v) => _runToggleAction(context, () => prefs.setHideVideosFromHome(v), readError: () => prefs.saveError),
            ),
          ),
          _HighlightableSetting(
            settingId: 'content_hide_top_picks',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.star_border_rounded, color: Colors.white),
              title: const Text('Hide Top Picks for You',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Hide the Top Picks shelf from Home',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.hideTopPicks,
              onChanged: (v) => _runToggleAction(context, () => prefs.setHideTopPicks(v), readError: () => prefs.saveError),
            ),
          ),
          _HighlightableSetting(
            settingId: 'content_hide_find_your_mood',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.mood_rounded, color: Colors.white),
              title: const Text('Hide Find Your Mood',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Hide mood discovery chips and shelves from Home',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.hideFindYourMood,
              onChanged: (v) => _runToggleAction(context, () => prefs.setHideFindYourMood(v), readError: () => prefs.saveError),
            ),
          ),
          _HighlightableSetting(
            settingId: 'content_square_video_thumbnails',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.crop_square_rounded, color: Colors.white),
              title: const Text('Square video thumbnails',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Crop widescreen video artwork into 1:1 square cards',
                style: TextStyle(color: Colors.white54),
              ),
              value: prefs.squareVideoThumbnails,
              onChanged: (v) => _runToggleAction(context, () => prefs.setSquareVideoThumbnails(v), readError: () => prefs.saveError),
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
    unawaited(PlayerManager().syncPlaybackEngine());
  }

  String _freqLabel(int hz) => hz >= 1000 ? '${hz ~/ 1000 == hz / 1000 ? (hz ~/ 1000) : (hz / 1000).toStringAsFixed(1)}k' : '$hz';

  String _automixModeTitle(AutomixPerformanceMode mode) {
    switch (mode) {
      case AutomixPerformanceMode.batterySaver:
        return 'Battery Saver';
      case AutomixPerformanceMode.balanced:
        return 'Balanced';
      case AutomixPerformanceMode.highPerformance:
        return 'High Performance';
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = PlayerManager();
    final prefs = AppPreferences.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([player, prefs, DownloadService()]),
      builder: (context, _) => _playback(context, player, prefs),
    );
  }

  Widget _playback(BuildContext context, PlayerManager player, AppPreferences prefs) {
    final effective = player.effectivePlaybackState;
    final route = player.audioRoute;
    final highlightId = widget.highlightId;
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

    final selectedPrecisionLabel =
        prefs.outputPrecision == 'float32' ? '32-bit float' : '16-bit PCM';
    final verifiedOutputLabel = route.verifiedEncoding != null
        ? '${route.verifiedEncoding}${route.verifiedSampleRateHz != null ? ' · ${route.verifiedSampleRateHz} Hz' : ''}'
        : 'Unverified by hardware route';
    final bitPerfectLabel = switch (effective.bitPerfectState) {
      BitPerfectState.active => 'Active',
      BitPerfectState.off => 'Off',
      BitPerfectState.unavailable => 'Unavailable',
    };
    final spatialLabel = switch (effective.spatialAudioState) {
      SpatialAudioState.active => 'Active',
      SpatialAudioState.off => 'Off',
      SpatialAudioState.unavailable => 'Unavailable',
    };
    final atmosLabel = switch (effective.dolbyAtmosState) {
      DolbyAtmosState.active => 'Active',
      DolbyAtmosState.off => 'Off',
      DolbyAtmosState.unavailable => 'Unavailable',
    };
    final activeAutomixMode = AutomixPerformanceMode.values.firstWhere(
      (m) => m.name == prefs.automixPerformance,
      orElse: () => AutomixPerformanceMode.balanced,
    );

    return _SettingsSubPageScaffold(
      title: 'Playback',
      childrenBuilder: (context) => [
        if (player.applyingSettings) const LinearProgressIndicator(minHeight: 2),
        if (prefs.saveError ?? player.settingsError case final String message)
          Padding(padding: const EdgeInsets.all(10),
            child: Text(message, style: const TextStyle(color: Colors.amberAccent))),
              _sectionHeader('AUDIO QUALITY'),
              _settingsCard([
                _HighlightableSetting(settingId: 'sources_servers', highlightId: highlightId, child: ListTile(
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
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const _SourcesSettingsPage())),
                )),
                _HighlightableSetting(settingId: 'streaming_quality', highlightId: highlightId,
                  child: const AudioQualityTile()),
                _HighlightableSetting(settingId: 'downloads_quality', highlightId: highlightId,
                  child: const AudioQualityTile(forDownloads: true)),
                _HighlightableSetting(settingId: 'sources_data_saver', highlightId: highlightId, child: SwitchListTile(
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
                )),
              ]),
              const SizedBox(height: 22),
        _sectionHeader('AUDIO OUTPUT & HARDWARE'),
        _settingsCard([
          _HighlightableSetting(
            settingId: 'playback_output_precision',
            highlightId: highlightId,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Output precision',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Active route: ${route.deviceName} (${route.routeType.name})',
                    style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment<String>(
                        value: 'pcm16',
                        label: Text('16-bit PCM'),
                      ),
                      ButtonSegment<String>(
                        value: 'float32',
                        label: Text('32-bit float'),
                      ),
                    ],
                    selected: <String>{prefs.outputPrecision},
                    onSelectionChanged: (selection) async {
                      if (selection.isEmpty) return;
                      await prefs.setOutputPrecision(selection.first);
                    },
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Selected: $selectedPrecisionLabel\n'
                'Actual verified output: $verifiedOutputLabel${effective.outputPrecisionReason != null ? '\n${effective.outputPrecisionReason}' : ''}\n'
                '${player.precisionStatus}',
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          _HighlightableSetting(
            settingId: 'playback_prefer_usb_dac',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.usb_rounded, color: Colors.white),
              title: const Text('Prefer USB DAC',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                player.usbStatus ?? 'Current route · ${route.deviceName} (${route.routeType.name})',
                style: const TextStyle(color: Colors.white54),
              ),
              value: prefs.preferUsbDac,
              onChanged: (v) async {
                await prefs.setPreferUsbDac(v);
              },
            ),
          ),
          _HighlightableSetting(
            settingId: 'playback_bit_perfect',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.high_quality_outlined, color: Colors.white),
              title: const Text('Bit-perfect output',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                '$bitPerfectLabel${effective.bitPerfectReason != null ? ' · ${effective.bitPerfectReason}' : ''}',
                style: const TextStyle(color: Colors.white54),
              ),
              value: prefs.bitPerfectOutput,
              onChanged: (v) async {
                await prefs.setBitPerfectOutput(v);
              },
            ),
          ),
        ]),
        const SizedBox(height: 18),
        _sectionHeader('PROCESSING & TRANSITIONS'),
        _settingsCard([
          _HighlightableSetting(
            settingId: 'playback_loudness_normalization',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.graphic_eq_rounded, color: Colors.white),
              title: const Text('Loudness normalization',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                effective.loudnessActive
                    ? 'Active · measured track gain'
                    : (effective.loudnessReason ?? 'Off'),
                style: const TextStyle(color: Colors.white54),
              ),
              value: prefs.loudnessNormalization,
              onChanged: (v) async {
                await prefs.setLoudnessNormalization(v);
              },
            ),
          ),
          _HighlightableSetting(
            settingId: 'playback_disable_loudness_on_speaker',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.speaker_phone_rounded, color: Colors.white),
              title: const Text('Disable on phone speaker',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                route.isPhoneSpeaker && prefs.disableLoudnessOnSpeaker
                    ? 'Bypassed on built-in phone speaker'
                    : 'Keep built-in speaker output unattenuated',
                style: const TextStyle(color: Colors.white54),
              ),
              value: prefs.disableLoudnessOnSpeaker,
              onChanged: (v) async {
                await prefs.setDisableLoudnessOnSpeaker(v);
              },
            ),
          ),
          _HighlightableSetting(
            settingId: 'playback_crossfade',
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
                    onChanged: (v) {
                      player.setCrossfadeSeconds(v.round());
                    },
                  ),
                  if (effective.crossfadeReason != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        effective.crossfadeReason!,
                        style: const TextStyle(color: Colors.amberAccent, fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
          ),
          _HighlightableSetting(
            settingId: 'playback_automix',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.auto_awesome_rounded, color: Colors.white),
              title: const Text('Automix [Beta]',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                effective.automixReason ??
                    'Off · beat-matched transitions',
                style: const TextStyle(color: Colors.white54),
              ),
              value: prefs.automixEnabled,
              onChanged: (v) async {
                await prefs.setAutomixEnabled(v);
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.model_training_rounded, color: Colors.white),
            title: const Text('Automix model',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              'Unavailable · ${player.automixModelInfo.blockerReason}',
              style: const TextStyle(color: Colors.white54),
            ),
          ),
          _HighlightableSetting(
            settingId: 'playback_automix_performance',
            highlightId: highlightId,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Automix performance',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Saved for a compatible model · ${activeAutomixMode.maxWorkers} worker${activeAutomixMode.maxWorkers == 1 ? '' : 's'} · ${activeAutomixMode.lookAheadSeconds}s look-ahead · ${activeAutomixMode.allowMetered ? 'Metered allowed' : 'Wi-Fi only'}',
                    style: const TextStyle(color: Colors.white54, fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final mode in AutomixPerformanceMode.values)
                        ChoiceChip(
                          label: Text(_automixModeTitle(mode)),
                          selected: prefs.automixPerformance == mode.name,
                          selectedColor: Colors.white,
                          backgroundColor: const Color(0xFF1D1D24),
                          labelStyle: TextStyle(
                            color: prefs.automixPerformance == mode.name
                                ? Colors.black
                                : Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                          onSelected: (_) async {
                            await prefs.setAutomixPerformance(mode.name);
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          _HighlightableSetting(
            settingId: 'playback_skip_silence',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.volume_off_outlined, color: Colors.white),
              title: const Text('Skip silence',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                effective.skipSilenceReason ?? 'Trim quiet gaps between phrases',
                style: const TextStyle(color: Colors.white54),
              ),
              value: player.skipSilence,
              onChanged: (_) {
                player.toggleSkipSilence();
              },
            ),
          ),
          _HighlightableSetting(
            settingId: 'playback_fade_out_on_pause',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.nights_stay_outlined, color: Colors.white),
              title: const Text('Fade out before pausing',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                effective.fadesReason ??
                    '30s sleep-timer fade; manual Pause stays immediate',
                style: const TextStyle(color: Colors.white54),
              ),
              value: player.fadeOutOnPause,
              onChanged: (v) {
                player.setFadeOutOnPause(v);
              },
            ),
          ),
        ]),
        const SizedBox(height: 18),
        _sectionHeader('SPATIAL, EQ & TIMING'),
        _settingsCard([
          _HighlightableSetting(
            settingId: 'playback_spatial_audio',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.surround_sound_outlined, color: Colors.white),
              title: const Text('Spatial audio',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                'Android Spatializer: $spatialLabel${effective.spatialAudioReason != null ? ' · ${effective.spatialAudioReason}' : ''}',
                style: const TextStyle(color: Colors.white54),
              ),
              value: prefs.spatialAudio,
              onChanged: (v) async {
                await prefs.setSpatialAudio(v);
              },
            ),
          ),
          _HighlightableSetting(
            settingId: 'playback_dolby_atmos',
            highlightId: highlightId,
            child: SwitchListTile(
              secondary: const Icon(Icons.spatial_audio_rounded, color: Colors.white),
              title: const Text('Dolby Atmos',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                '$atmosLabel${effective.dolbyAtmosReason != null ? ' · ${effective.dolbyAtmosReason}' : ''}',
                style: const TextStyle(color: Colors.white54),
              ),
              value: prefs.dolbyAtmos,
              onChanged: (v) async {
                await prefs.setDolbyAtmos(v);
              },
            ),
          ),
          _HighlightableSetting(
            settingId: 'playback_equalizer',
            highlightId: highlightId,
            child: ListTile(
              leading: const Icon(Icons.equalizer_rounded, color: Colors.white),
              title: const Text('Equalizer',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                effective.eqActive
                    ? 'Active · ${prefs.eqPreset} (7-band EQ & tone)'
                    : (effective.eqReason ?? 'Off · 7-band EQ, tone & balance'),
                style: const TextStyle(color: Colors.white54),
              ),
              trailing:
                  const Icon(Icons.chevron_right_rounded, color: Colors.white54),
              onTap: () => _showEqualizerSheet(context, player),
            ),
          ),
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
            settingId: 'playback_sleep_timer',
            highlightId: highlightId,
            child: ListTile(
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
          ),
        ]),
      ],
    );
  }

  void _showEqualizerSheet(BuildContext context, PlayerManager player) {
    final prefs = AppPreferences.instance;
    showSoulGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF12121A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.82,
          minChildSize: 0.5,
          maxChildSize: 0.94,
          builder: (_, scrollController) {
            return ListenableBuilder(
              listenable: Listenable.merge([player, prefs]),
              builder: (context, _) {
                final effective = player.effectivePlaybackState;
                final bands = List<double>.from(prefs.eqBandsDb);
                return SafeArea(
                  child: ListView(
                    controller: scrollController,
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            '7-Band Equalizer',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              await prefs.setEqPreset('Flat');
                              await prefs.setEqBandsDb(
                                  SevenBandEqConfig.presets['Flat']!);
                              await prefs.setEqBassDb(0.0);
                              await prefs.setEqTrebleDb(0.0);
                              await prefs.setEqBalance(0.0);
                            },
                            child: const Text('Reset'),
                          ),
                        ],
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Enable Equalizer',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          effective.eqReason ??
                              (effective.eqActive ? 'Active' : 'Off'),
                          style: TextStyle(
                            color: effective.eqReason != null
                                ? Colors.amberAccent
                                : Colors.white54,
                          ),
                        ),
                        value: prefs.eqEnabled,
                        onChanged: (v) async {
                          await prefs.setEqEnabled(v);
                        },
                      ),
                      const SizedBox(height: 8),
                      const Text('Presets',
                          style: TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final entry in SevenBandEqConfig.presets.entries)
                            ChoiceChip(
                              label: Text(entry.key),
                              selected: prefs.eqPreset == entry.key,
                              selectedColor: Colors.white,
                              backgroundColor: const Color(0xFF1D1D24),
                              labelStyle: TextStyle(
                                color: prefs.eqPreset == entry.key
                                    ? Colors.black
                                    : Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                              onSelected: (_) async {
                                await prefs.setEqEnabled(true);
                                await prefs.setEqPreset(entry.key);
                                await prefs.setEqBandsDb(entry.value);
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Text('Frequency Bands',
                          style: TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      for (var i = 0;
                          i < SevenBandEqConfig.centerFrequenciesHz.length;
                          i++)
                        Row(
                          children: [
                            SizedBox(
                              width: 48,
                              child: Text(
                                '${_freqLabel(SevenBandEqConfig.centerFrequenciesHz[i])} Hz',
                                style: const TextStyle(
                                    color: Colors.white70, fontSize: 12),
                              ),
                            ),
                            Expanded(
                              child: Slider(
                                value: bands[i].clamp(-12.0, 12.0),
                                min: -12.0,
                                max: 12.0,
                                divisions: 48,
                                activeColor: Colors.white,
                                inactiveColor: Colors.white24,
                                onChanged: (v) async {
                                  final updated = List<double>.from(bands);
                                  updated[i] = v;
                                  await prefs.setEqEnabled(true);
                                  await prefs.setEqPreset('Custom');
                                  await prefs.setEqBandsDb(updated);
                                },
                              ),
                            ),
                            SizedBox(
                              width: 52,
                              child: Text(
                                '${bands[i] >= 0 ? '+' : ''}${bands[i].toStringAsFixed(1)} dB',
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                    color: Colors.white54, fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: 12),
                      const Text('Tone & Balance',
                          style: TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600)),
                      Row(
                        children: [
                          const SizedBox(
                            width: 64,
                            child: Text('Bass',
                                style: TextStyle(color: Colors.white70)),
                          ),
                          Expanded(
                            child: Slider(
                              value: prefs.eqBassDb.clamp(-12.0, 12.0),
                              min: -12.0,
                              max: 12.0,
                              divisions: 48,
                              activeColor: Colors.white,
                              inactiveColor: Colors.white24,
                              onChanged: (v) async {
                                await prefs.setEqEnabled(true);
                                await prefs.setEqBassDb(v);
                              },
                            ),
                          ),
                          SizedBox(
                            width: 52,
                            child: Text(
                              '${prefs.eqBassDb >= 0 ? '+' : ''}${prefs.eqBassDb.toStringAsFixed(1)} dB',
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          const SizedBox(
                            width: 64,
                            child: Text('Treble',
                                style: TextStyle(color: Colors.white70)),
                          ),
                          Expanded(
                            child: Slider(
                              value: prefs.eqTrebleDb.clamp(-12.0, 12.0),
                              min: -12.0,
                              max: 12.0,
                              divisions: 48,
                              activeColor: Colors.white,
                              inactiveColor: Colors.white24,
                              onChanged: (v) async {
                                await prefs.setEqEnabled(true);
                                await prefs.setEqTrebleDb(v);
                              },
                            ),
                          ),
                          SizedBox(
                            width: 52,
                            child: Text(
                              '${prefs.eqTrebleDb >= 0 ? '+' : ''}${prefs.eqTrebleDb.toStringAsFixed(1)} dB',
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          const SizedBox(
                            width: 64,
                            child: Text('L/R',
                                style: TextStyle(color: Colors.white70)),
                          ),
                          Expanded(
                            child: Slider(
                              value: prefs.eqBalance.clamp(-1.0, 1.0),
                              min: -1.0,
                              max: 1.0,
                              divisions: 20,
                              activeColor: Colors.white,
                              inactiveColor: Colors.white24,
                              onChanged: (v) async {
                                await prefs.setEqEnabled(true);
                                await prefs.setEqBalance(v);
                              },
                            ),
                          ),
                          SizedBox(
                            width: 52,
                            child: Text(
                              prefs.eqBalance == 0
                                  ? 'Center'
                                  : prefs.eqBalance < 0
                                      ? 'L ${(-prefs.eqBalance * 100).round()}%'
                                      : 'R ${(prefs.eqBalance * 100).round()}%',
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Clipping protection: Combined band and tone boost is automatically headroom-clamped at +12.0 dB.',
                        style: TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _showSleepTimerSheet(BuildContext context, PlayerManager playerManager) {
    showSoulGlassSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF12121A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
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
                  Navigator.pop(sheetContext);
                },
              ),
              ListTile(
                leading: const Icon(Icons.timer, color: Colors.white70),
                title: const Text('30 minutes',
                    style: TextStyle(color: Colors.white)),
                onTap: () {
                  playerManager.setSleepTimer(const Duration(minutes: 30));
                  Navigator.pop(sheetContext);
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
                  Navigator.pop(sheetContext);
                },
              ),
              ListTile(
                leading: const Icon(Icons.close, color: Colors.redAccent),
                title: const Text('Turn off timer',
                    style: TextStyle(color: Colors.redAccent)),
                onTap: () {
                  playerManager.cancelSleepTimer();
                  Navigator.pop(sheetContext);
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

    final prefs = AppPreferences.instance;
    return _SettingsSubPageScaffold(
      title: 'Appearance',
      listenable: Listenable.merge([
        atmosphere, atmosphere.clockFormat, player, AppHaptics(),
        LyricsSourcesConfig.instance, prefs,
      ]),
      childrenBuilder: (context) => [
        _settingsCard([const SoulColorModeTile()]),
        const SizedBox(height: 14),
        _settingsCard([
          SwitchListTile(
            secondary: const Icon(Icons.layers_outlined, color: Colors.white),
            title: const Text('Liquid Glass'),
            subtitle: const Text('Add an Apple-inspired glass finish to the mini-player and navigation.'),
            value: prefs.liquidGlass,
            onChanged: (value) => _runToggleAction(
              context, () => prefs.setLiquidGlass(value),
              readError: () => prefs.saveError,
            ),
          ),
          if (prefs.liquidGlass) ...[
            SwitchListTile(
              secondary: const Icon(Icons.speed_rounded, color: Colors.white),
              title: const Text('Better performance for glass'),
              subtitle: const Text('Use no live blur, or a lighter taper with Progressive blur.'),
              value: prefs.glassPerformance,
              onChanged: (value) => _runToggleAction(
                context, () => prefs.setGlassPerformance(value),
                readError: () => prefs.saveError,
              ),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.gradient_rounded, color: Colors.white),
              title: const Text('Progressive blur'),
              subtitle: const Text('Keep the glass edge clear and gradually blur toward the center.'),
              value: prefs.glassProgressiveBlur,
              onChanged: (value) => _runToggleAction(
                context, () => prefs.setGlassProgressiveBlur(value),
                readError: () => prefs.saveError,
              ),
            ),
          ],
          SwitchListTile(
            secondary: const Icon(Icons.crop_free_rounded, color: Colors.white),
            title: const Text('Full-screen cover art'),
            subtitle: const Text('Fill the player edge to edge instead of showing a square cover.'),
            value: prefs.fullScreenCoverArt,
            onChanged: (value) => _runToggleAction(
              context, () => prefs.setFullScreenCoverArt(value),
              readError: () => prefs.saveError,
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.collections_outlined, color: Colors.white),
            title: const Text('Full-screen album & playlist artwork'),
            subtitle: const Text('Show edge-to-edge cover art on album and playlist pages.'),
            value: prefs.fullScreenPageArtwork,
            onChanged: (value) => _runToggleAction(
              context, () => prefs.setFullScreenPageArtwork(value),
              readError: () => prefs.saveError,
            ),
          ),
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
          SwitchListTile(
            secondary: const Icon(Icons.schedule_rounded, color: Colors.white),
            title: const Text('24-hour weather clock'),
            subtitle: Text(atmosphere.use24HourClock
                ? '24-hour time (21:05)'
                : '12-hour time (9:05 PM)'),
            value: atmosphere.use24HourClock,
            onChanged: atmosphere.setUse24HourClock,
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
                if (value && !enabled && context.mounted) {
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
  showSoulGlassSheet<void>(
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
      childrenBuilder: (context) => [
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

    return _SettingsSubPageScaffold(
      title: 'Storage',
      listenable: cache,
      childrenBuilder: (context) => [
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
                    value: PlaybackCache.limitsMb.indexOf(cache.limitMb).clamp(0, PlaybackCache.limitsMb.length - 1).toDouble(),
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
    final youtube = YouTubeMusicAuth();
    return _SettingsSubPageScaffold(
      title: 'Recommendations',
      listenable: Listenable.merge([player, AppPreferences.instance, youtube]),
      childrenBuilder: (context) => [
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
            onChanged: (v) => _runToggleAction(context, () => player.setPersonalizedRecommendations(v), readError: () => player.settingsError),
          ),
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
            SwitchListTile(
              secondary: const Icon(Icons.history_outlined, color: Colors.white),
              title: const Text('Sync listening history to YouTube Music'),
              subtitle: Text(youtube.isSignedIn
                  ? 'Send future YouTube Music tracks you listen to for at least 30 seconds. Uses unofficial sync and may stop working.'
                  : 'Sign in to YouTube Music to enable sync.'),
              value: youtube.historySyncEnabled,
              onChanged: youtube.isSignedIn
                  ? (value) => _runToggleAction(
                        context, () => youtube.setHistorySyncEnabled(value))
                  : null,
            ),
          if (youtube.historySyncEnabled)
            ValueListenableBuilder<HistorySyncReport?>(
              valueListenable: YouTubeHistorySync.latest,
              builder: (context, report, _) {
                final current = report != null &&
                        report.session == youtube.sessionRevision &&
                        report.consent == youtube.historyConsentRevision
                    ? report : null;
                final message = current?.phase.label ??
                    'Waiting for 30 seconds of a YouTube Music listen.';
                final code = current?.statusCode;
                return ListTile(
                  leading: const Icon(Icons.sync_rounded),
                  title: const Text('Last history sync'),
                  subtitle: Text(code == null ? message : '$message (HTTP $code)'),
                );
              },
            ),
          ListTile(
            leading: const Icon(Icons.monitor_heart_outlined, color: Colors.white),
            title: const Text('Soul AI activity'),
            subtitle: const Text('Searches, response times and errors for this session'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => SoulAiActivityScreen(listening: ListeningContext.instance),
            )),
          ),
          ListTile(
            leading: const Icon(Icons.thumb_down_alt_outlined),
            title: const Text('Hidden recommendations'),
            subtitle: const Text('Manage recordings hidden on this device'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const HiddenRecommendationsScreen(),
            )),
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
      childrenBuilder: (context) => [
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
            onChanged: (v) => _runToggleAction(context, () => AppPreferences.instance.setHideStatusBarInPlayer(v), readError: () => AppPreferences.instance.saveError),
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
  final Listenable? listenable;
  final List<Widget> Function(BuildContext) childrenBuilder;

  const _SettingsSubPageScaffold({
    required this.title,
    this.listenable,
    required this.childrenBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SoulPalette.page(context),
      appBar: AppBar(
        backgroundColor: SoulPalette.page(context),
        title: Text(
          title,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: Colors.white,
              ),
        ),
      ),
      // Build all Playback targets so search can reveal even the final row.
      body: listenable == null ? SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 175),
        child: Theme(
          data: _settingsSwitchTheme(context),
          child: Builder(builder: (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: childrenBuilder(context),
          )),
        ),
      ) : ListenableBuilder(
        listenable: listenable!,
        builder: (context, _) => Theme(
          data: _settingsSwitchTheme(context),
          child: Builder(builder: (context) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 175),
            children: childrenBuilder(context),
          )),
        ),
      ),
    );
  }
}
Future<void> _runToggleAction(BuildContext context, FutureOr<void> Function() action, {String? Function()? readError}) async { try { await action(); final errorMessage = readError?.call(); if (errorMessage != null && context.mounted) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorMessage))); } } catch (error) { if (!context.mounted) return; ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error'))); } }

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

ThemeData _settingsSwitchTheme(BuildContext context) {
  final inherited = Theme.of(context);
  bool enabledSelected(Set<WidgetState> states) =>
      !states.contains(WidgetState.disabled) &&
      states.contains(WidgetState.selected);
  return inherited.copyWith(
    switchTheme: inherited.switchTheme.copyWith(
      thumbColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled)
              ? const Color(0xFF9A9BA4)
              : const Color(0xFFFFFFFF)),
      trackColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled)
              ? const Color(0xFF393940)
              : enabledSelected(states)
                  ? SoulPalette.tone(context, const Color(0xFF246AF5), const Color(0xFF5751BC))
                  : const Color(0xFF55565F)),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      trackOutlineWidth: const WidgetStatePropertyAll(0),
    ),
  );
}

Widget _settingsCard(List<Widget> controls) {
  return ListenableBuilder(
    listenable: AppPreferences.instance,
    child: Column(
      children: [
        for (var index = 0; index < controls.length; index++) ...[
          if (index > 0)
            const Divider(height: 1, indent: 56, color: Colors.white10),
          controls[index],
        ],
      ],
    ),
    builder: (context, child) {
      final glass = LiquidGlassTreatment.of(context);
      const radius = BorderRadius.all(Radius.circular(24));
      if (glass == LiquidGlassTreatment.glass) {
        return ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(gradient: LiquidGlassTreatment.cardTint),
                ),
              ),
              Material(color: Colors.transparent, child: child),
              const Positioned.fill(child: LiquidGlassRim(radius: 24)),
            ],
          ),
        );
      }
      return Material(
        color: SoulPalette.tone(context, const Color(0xFF141418), SoulPalette.surface),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: Colors.white.withValues(alpha:
              glass == LiquidGlassTreatment.opaque ? 0.22 : 0.08)),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
    },
  );
}

Widget _navTile({
  required IconData icon,
  required String title,
  required String subtitle,
  required VoidCallback onTap,
}) {
  return ListTile(
    minVerticalPadding: 12,
    leading: CircleAvatar(
      radius: 17,
      backgroundColor: switch (icon) {
        Icons.download_for_offline_outlined => const Color(0xFF225BC6),
        Icons.play_circle_outline_rounded => const Color(0xFF6B42C6),
        Icons.tune_rounded => const Color(0xFF08737E),
        Icons.palette_outlined => const Color(0xFFAC386D),
        Icons.vibration_rounded => const Color(0xFF9B4832),
        Icons.storage_rounded => const Color(0xFF237957),
        Icons.recommend_outlined => const Color(0xFF9A5C12),
        _ => const Color(0xFF4D5976),
      },
      child: Icon(icon, size: 19, color: Colors.white),
    ),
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
