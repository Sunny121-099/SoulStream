import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/lyrics_appearance.dart';
import 'local_admin_screen.dart';
import 'spotify_account_stub.dart'
    if (dart.library.io) 'spotify_account_screen.dart'
    if (dart.library.js_interop) 'spotify_account_web.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/app_haptics.dart';
import '../services/audio_sources.dart';
import '../services/playback_cache.dart';
import '../services/player_manager.dart';
import '../services/weather_atmosphere.dart';
import '../services/youtube_music_auth.dart';
import '../widgets/app_update_tile.dart';
import '../widgets/audio_quality_tile.dart';
import '../widgets/listening_context_settings.dart';
import '../widgets/samsung_weather_canvas.dart';
import 'youtube_music_signin_screen.dart';
import '../services/app_logo_service.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final player = PlayerManager();
    final ytmAuth = YouTubeMusicAuth();
    final haptics = AppHaptics();
    final audioSources = AudioSources.instance;
    final cache = PlaybackCache.instance;
    final atmosphere = WeatherAtmosphere.instance;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text(
          'Account',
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
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 175),
          children: [
            _section(context, 'ACCOUNT & INTEGRATIONS', [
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
            _section(context, 'STREAMING', [
              const AudioQualityTile(),
              const AudioQualityTile(forDownloads: true),
              if (PlaybackCache.supported)
                PopupMenuButton<int>(
                  tooltip: 'Audio cache size',
                  initialValue: cache.limitMb,
                  onSelected: cache.setLimitMb,
                  itemBuilder: (_) => [
                    for (final size in PlaybackCache.limitsMb)
                      PopupMenuItem(value: size, child: Text(_cacheLabel(size))),
                  ],
                  child: ListTile(
                    leading: const Icon(Icons.storage_rounded, color: Colors.white),
                    title: const Text('Audio cache size'),
                    subtitle: const Text('Keep recently played tracks ready for replay'),
                    trailing: Text(_cacheLabel(cache.limitMb)),
                  ),
                ),
              SwitchListTile(
                secondary: const Icon(Icons.data_saver_on_outlined,
                    color: Colors.white),
                title: const Text('Data saver',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Use lower-bitrate audio and skip preloading',
                    style: TextStyle(color: Colors.white54)),
                value: player.dataSaverMode,
                onChanged: (_) => player.toggleDataSaverMode(),
              ),
            ]),
            _section(context, 'AUDIO SOURCES', [
              for (final type in AudioEndpoint.values)
                ListTile(
                  leading: const Icon(Icons.dns_outlined, color: Colors.white),
                  title: Text(type.label,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(audioSources.endpoint(type)?.host ??
                      'Add a server to enable this source',
                      style: const TextStyle(color: Colors.white54)),
                  trailing: const Icon(Icons.chevron_right_rounded,
                      color: Colors.white54),
                  onTap: () => _editAudioEndpoint(context, audioSources, type),
                ),
            ]),
            _section(context, 'PLAYBACK', [
              ValueListenableBuilder<LyricsStyle>(
                valueListenable: LyricsAppearance.instance,
                builder: (context, style, _) => ListTile(
                  title: const Text('Lyrics style'),
                  trailing: DropdownButton<LyricsStyle>(
                    value: style,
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
                leading: const Icon(Icons.tune_rounded, color: Colors.white),
                title: const Text('Playback tweaks',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Speed, crossfade, silence and equalizer',
                    style: TextStyle(color: Colors.white54)),
                trailing: const Icon(Icons.chevron_right_rounded,
                    color: Colors.white54),
                onTap: () => _showAudioTweaksSheet(context, player),
              ),
              ListTile(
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
            ]),
            _section(context, 'FEEL & HAPTICS', [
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
                              Text(
                                'Vibration strength',
                                style: TextStyle(
                                    fontWeight: FontWeight.w600, fontSize: 15),
                              ),
                              Text(
                                'Tap to preview and adjust haptic feel',
                                style: TextStyle(
                                    color: Colors.white54, fontSize: 12.5),
                              ),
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
                secondary:
                    const Icon(Icons.favorite_border_rounded, color: Colors.white),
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
            _section(context, 'RECOMMENDATIONS', [
              SwitchListTile(
                secondary:
                    const Icon(Icons.recommend_outlined, color: Colors.white),
                title: const Text('Personalized recommendations',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text(
                  'Use listening history and favorites on this device to pick artists. Artist names are used in YouTube Music searches.',
                  style: TextStyle(color: Colors.white54),
                ),
                value: player.personalizedRecommendations,
                onChanged: player.setPersonalizedRecommendations,
              ),
              const ListeningContextSettings(),
              const LocalAdminTile(),
            ]),
            _section(context, 'APP ICON', [const AppLogoPickerSection()]),
              _section(context, 'APPEARANCE & WEATHER', [
              ListTile(
                leading: const Icon(Icons.wb_twilight_rounded, color: Colors.white),
                title: const Text('Weather & sky preview',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(
                  '${atmosphere.statusBarSummary()} (${atmosphere.preset.label})',
                  style: const TextStyle(color: Colors.white54),
                ),
                trailing: const Icon(Icons.chevron_right_rounded,
                    color: Colors.white54),
                onTap: () => showWeatherPreviewSheet(context),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Weather animation intensity',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 15)),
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
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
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
                secondary:
                    const Icon(Icons.waves_rounded, color: Colors.white),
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
                  secondary: const Icon(Icons.graphic_eq_rounded),
                  title: const Text('Beat-reactive waves'),
                  subtitle: const Text(
                    'Use this app’s playback signal. Android calls this permission Microphone.',
                  ),
                  value: player.beatWaves,
                  onChanged: (value) async {
                    final enabled = await player.setBeatWaves(value);
                    if (!enabled && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('Android permission is needed for beat-reactive waves.'),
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
            ]),
            if (AppUpdateTile.available)
              _section(context, 'APP', [const AppUpdateTile()]),
          ],
        ),
      ),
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
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.of(context).pop(true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true) await sources.setEndpoint(type, AudioSources.parseEndpoint(input));
  }

  String _cacheLabel(int mb) {
    if (mb == 0) return 'Off';
    if (mb >= 1024) return '${mb ~/ 1024} GB';
    return '$mb MB';
  }

  Widget _section(BuildContext context, String title, List<Widget> controls) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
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
          ),
          Material(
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
                    const Divider(
                        height: 1, indent: 56, color: Colors.white10),
                  controls[index],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showAudioTweaksSheet(
      BuildContext context, PlayerManager playerManager) {
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    const crossfades = [0, 2, 4, 6, 8];

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF12121A),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) {
        return ListenableBuilder(
          listenable: playerManager,
          builder: (sheetCtx, _) {
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Audio Controls & Tweaks',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Playback Speed',
                      style: TextStyle(color: Colors.grey[400], fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: speeds.map((speed) {
                        final selected =
                            (playerManager.playbackSpeed - speed).abs() < 0.01;
                        return ChoiceChip(
                          label: Text('${speed}x'),
                          selected: selected,
                          selectedColor: playerManager.artworkColors.primary,
                          backgroundColor: Colors.grey[900],
                          labelStyle: TextStyle(
                            color: selected ? Colors.black : Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                          onSelected: (_) =>
                              playerManager.setPlaybackSpeed(speed),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Crossfade Transition',
                      style: TextStyle(color: Colors.grey[400], fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: crossfades.map((sec) {
                        final selected = playerManager.crossfadeSeconds == sec;
                        return ChoiceChip(
                          label: Text(sec == 0 ? 'Off' : '${sec}s'),
                          selected: selected,
                          selectedColor: playerManager.artworkColors.primary,
                          backgroundColor: Colors.grey[900],
                          labelStyle: TextStyle(
                            color: selected ? Colors.black : Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                          onSelected: (_) =>
                              playerManager.setCrossfadeSeconds(sec),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Skip Silence',
                        style: TextStyle(color: Colors.white),
                      ),
                      subtitle: Text(
                        'Trims quiet gaps between phrases',
                        style: TextStyle(color: Colors.grey[400], fontSize: 12),
                      ),
                      value: playerManager.skipSilence,
                      onChanged: (_) => playerManager.toggleSkipSilence(),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final ok = await playerManager.openSystemEqualizer();
                          if (context.mounted && !ok) {
                            Navigator.pop(sheetCtx);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'No system equalizer app found on this device.',
                                ),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.equalizer),
                        label: const Text('Open System Equalizer'),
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
                title: const Text(
                  'Stop after this track',
                  style: TextStyle(color: Colors.white),
                ),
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
