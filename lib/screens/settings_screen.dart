import 'package:flutter/material.dart';

import '../services/player_manager.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final player = PlayerManager();
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: player,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            _section(context, 'Streaming', [
              const ListTile(
                leading: Icon(Icons.high_quality_outlined),
                title: Text('Audio quality'),
                subtitle: Text('Best available from the source'),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.data_saver_on_outlined),
                title: const Text('Data saver'),
                subtitle: const Text('Prefer cached audio when available'),
                value: player.dataSaverMode,
                onChanged: (_) => player.toggleDataSaverMode(),
              ),
            ]),
            _section(context, 'Playback', [
              ListTile(
                leading: const Icon(Icons.tune_rounded),
                title: const Text('Playback tweaks'),
                subtitle: const Text('Speed, crossfade, silence and equalizer'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _showAudioTweaksSheet(context, player),
              ),
              ListTile(
                leading: const Icon(Icons.bedtime_outlined),
                title: const Text('Sleep timer'),
                subtitle: Text(player.stopAfterTrack
                    ? 'Stop after this track'
                    : player.sleepRemaining == null
                        ? 'Off'
                        : '${(player.sleepRemaining!.inSeconds + 59) ~/ 60} min remaining'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _showSleepTimerSheet(context, player),
              ),
            ]),
            _section(context, 'Recommendations', [
              SwitchListTile(
                secondary: const Icon(Icons.recommend_outlined),
                title: const Text('Personalized recommendations'),
                subtitle: const Text(
                  'Use listening history and favorites on this device to pick artists. Artist names are used in YouTube Music searches.',
                ),
                value: player.personalizedRecommendations,
                onChanged: player.setPersonalizedRecommendations,
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _section(BuildContext context, String title, List<Widget> controls) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 8),
            child: Text(
              title,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
          Material(
            color: colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var index = 0; index < controls.length; index++) ...[
                  if (index > 0) const Divider(height: 1, indent: 56),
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
