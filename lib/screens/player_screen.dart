import 'dart:ui';
import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/download_service.dart';
import '../services/lyrics_service.dart';
import '../services/player_manager.dart';
import '../widgets/song_tile.dart';
import '../widgets/timed_lyric_text.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  final ScrollController _lyricsScrollController = ScrollController();
  bool _showLyrics = false;
  int _lastScrolledLine = -1;

  @override
  void dispose() {
    _lyricsScrollController.dispose();
    super.dispose();
  }

  String _formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final minutes = twoDigits(duration.inMinutes.remainder(60));
    final seconds = twoDigits(duration.inSeconds.remainder(60));
    return '$minutes:$seconds';
  }

  void _syncLyricsScroll(int activeIndex) {
    if (activeIndex < 0 || activeIndex == _lastScrolledLine) return;
    _lastScrolledLine = activeIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_lyricsScrollController.hasClients) return;
      final target = (activeIndex * 46.0 - 90.0).clamp(
        0.0,
        _lyricsScrollController.position.maxScrollExtent,
      );
      _lyricsScrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _showAudioTweaksSheet(BuildContext context, PlayerManager playerManager) {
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
              child: Padding(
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
                          onSelected: (_) => playerManager.setPlaybackSpeed(speed),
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
                          onSelected: (_) => playerManager.setCrossfadeSeconds(sec),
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
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Data Saver Mode',
                        style: TextStyle(color: Colors.white),
                      ),
                      subtitle: Text(
                        'Prefer cached & offline-first playback on metered data',
                        style: TextStyle(color: Colors.grey[400], fontSize: 12),
                      ),
                      value: playerManager.dataSaverMode,
                      onChanged: (_) => playerManager.toggleDataSaverMode(),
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
                title: const Text('15 minutes', style: TextStyle(color: Colors.white)),
                onTap: () {
                  playerManager.setSleepTimer(const Duration(minutes: 15));
                  Navigator.pop(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.timer, color: Colors.white70),
                title: const Text('30 minutes', style: TextStyle(color: Colors.white)),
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
                    ? Icon(Icons.check, color: playerManager.artworkColors.primary)
                    : null,
                onTap: () {
                  playerManager.toggleStopAfterTrack();
                  Navigator.pop(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.close, color: Colors.redAccent),
                title: const Text('Turn off timer', style: TextStyle(color: Colors.redAccent)),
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

  void _showQueueSheet(BuildContext context, PlayerManager playerManager) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF12121A),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (_, scrollController) {
            return ListenableBuilder(
              listenable: playerManager,
              builder: (context, _) {
                final queue = playerManager.queue;
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Up Next (${queue.length})',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, color: Colors.white70),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ),
                    const Divider(color: Colors.white12, height: 1),
                    Expanded(
                      child: queue.isEmpty
                          ? const Center(
                              child: Text(
                                'Queue is empty',
                                style: TextStyle(color: Colors.grey),
                              ),
                            )
                          : ReorderableListView.builder(
                              scrollController: scrollController,
                              itemCount: queue.length,
                              // ignore: deprecated_member_use
                              onReorder: playerManager.reorderQueue,
                              itemBuilder: (context, index) {
                                final item = queue[index];
                                final isCurrent = index == playerManager.currentIndex;
                                return ListTile(
                                  key: ValueKey('${item.id}_$index'),
                                  leading: ArtworkThumb(song: item, size: 42),
                                  title: Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: isCurrent
                                          ? playerManager.artworkColors.primary
                                          : Colors.white,
                                      fontWeight: isCurrent
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                    ),
                                  ),
                                  subtitle: Text(
                                    item.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.grey[400],
                                      fontSize: 12,
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(
                                          Icons.close,
                                          color: Colors.white54,
                                          size: 18,
                                        ),
                                        onPressed: () =>
                                            playerManager.removeFromQueue(index),
                                      ),
                                      const Icon(
                                        Icons.drag_handle,
                                        color: Colors.white38,
                                      ),
                                    ],
                                  ),
                                  onTap: () => playerManager.playSong(item, queue: queue),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  void _showStatsSheet(BuildContext context, PlayerManager playerManager, Song song) {
    final isOffline = DownloadService().isDownloaded(song);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF12121A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Stats for Nerds',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 14),
                _StatRow('Source', isOffline ? 'Downloaded Offline' : song.displaySource),
                _StatRow('Track ID', song.id.isEmpty ? 'N/A' : song.id),
                _StatRow(
                  'Duration',
                  song.isLiveRadio ? 'Live Stream' : _formatDuration(playerManager.duration),
                ),
                _StatRow('Playback Speed', '${playerManager.playbackSpeed}x'),
                _StatRow(
                  'Crossfade',
                  playerManager.crossfadeSeconds == 0
                      ? 'Off'
                      : '${playerManager.crossfadeSeconds}s',
                ),
                _StatRow('Skip Silence', playerManager.skipSilence ? 'On' : 'Off'),
                _StatRow(
                  'Lyrics',
                  playerManager.lyrics.isSynced
                      ? (playerManager.lyrics.syncedLines.any((line) => line.words.isNotEmpty)
                          ? 'Word-synced'
                          : 'Line-synced')
                      : (playerManager.lyrics.isEmpty ? 'Unavailable' : 'Plain'),
                ),
                _StatRow(
                  'Transport',
                  song.isAsset
                      ? 'Local Asset WAV'
                      : (isOffline
                          ? 'Offline Cached MP3'
                          : (song.isLiveRadio
                              ? 'Live Radio Stream'
                              : (song.isLocalDevice ? 'MediaStore Local' : 'HTTPS Stream'))),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final playerManager = PlayerManager();

    return ListenableBuilder(
      listenable: Listenable.merge([playerManager, DownloadService()]),
      builder: (context, _) {
        final song = playerManager.currentSong;
        final colors = playerManager.artworkColors;

        return Scaffold(
          backgroundColor: const Color(0xFF06060A),
          body: AnimatedContainer(
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  colors.primary.withValues(alpha: 0.55),
                  colors.secondary.withValues(alpha: 0.35),
                  const Color(0xFF06060A),
                ],
                stops: const [0.0, 0.45, 1.0],
              ),
            ),
            child: SafeArea(
              child: song == null
                  ? const Center(
                      child: Text(
                        'No song playing',
                        style: TextStyle(color: Colors.white70),
                      ),
                    )
                  : _buildPlayerBody(context, playerManager, song, colors.primary),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPlayerBody(
    BuildContext context,
    PlayerManager playerManager,
    Song song,
    Color accent,
  ) {
    final isPlaying = playerManager.isPlaying;
    final isFav = playerManager.isFavorite(song);
    final position = playerManager.position;
    final duration = playerManager.duration;
    final downloadService = DownloadService();
    final canDownload =
        !song.isAsset && !song.isLiveRadio && !song.isYouTube && !song.isLocalDevice;
    final isDownloaded = downloadService.isDownloaded(song);
    final isDownloading = downloadService.isDownloading(song);

    final double maxSliderValue =
        duration.inMilliseconds > 0 ? duration.inMilliseconds.toDouble() : 1.0;
    final double currentSliderValue =
        position.inMilliseconds.toDouble().clamp(0.0, maxSliderValue);

    final loopMode = playerManager.loopMode;
    final IconData loopIcon = loopMode == LoopModeOption.one
        ? Icons.repeat_one_rounded
        : Icons.repeat_rounded;
    final Color loopColor = loopMode == LoopModeOption.off
        ? Colors.white.withValues(alpha: 0.6)
        : accent;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22.0, vertical: 10.0),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.keyboard_arrow_down, color: Colors.white, size: 30),
                onPressed: () => Navigator.of(context).pop(),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                ),
                child: Text(
                  isDownloaded ? 'Offline Cached' : song.displaySource,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (canDownload)
                    IconButton(
                      icon: isDownloading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(
                              isDownloaded
                                  ? Icons.download_done_rounded
                                  : Icons.download_rounded,
                              color: isDownloaded ? Colors.greenAccent : Colors.white70,
                            ),
                      tooltip: isDownloaded ? 'Downloaded Offline' : 'Download Offline',
                      onPressed: isDownloading
                          ? null
                          : () async {
                              if (isDownloaded) {
                                await downloadService.removeDownload(song);
                              } else {
                                await downloadService.downloadSong(song);
                              }
                            },
                    ),
                  IconButton(
                    icon: const Icon(Icons.info_outline, color: Colors.white70),
                    tooltip: 'Stats for Nerds',
                    onPressed: () => _showStatsSheet(context, playerManager, song),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 12),

          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: _showLyrics
                  ? _buildLyricsView(playerManager)
                  : Center(
                      key: const ValueKey('artwork'),
                      child: AnimatedScale(
                        scale: isPlaying ? 1.0 : 0.93,
                        duration: const Duration(milliseconds: 450),
                        curve: Curves.easeOutCubic,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 500),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            boxShadow: [
                              BoxShadow(
                                color: accent.withValues(alpha: isPlaying ? 0.55 : 0.25),
                                blurRadius: isPlaying ? 44 : 22,
                                spreadRadius: isPlaying ? 6 : 2,
                                offset: const Offset(0, 12),
                              ),
                            ],
                          ),
                          child: ArtworkThumb(
                            song: song,
                            size: 280,
                            borderRadius: 24,
                            iconSize: 96,
                          ),
                        ),
                      ),
                    ),
            ),
          ),

          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(
                  isFav ? Icons.favorite : Icons.favorite_border,
                  color: isFav ? Colors.redAccent : Colors.white,
                  size: 28,
                ),
                onPressed: () => playerManager.toggleFavorite(song),
              ),
            ],
          ),

          if (song.isLiveRadio)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Colors.redAccent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'LIVE RADIO STREAM',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.1,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              ),
              child: Slider(
                value: currentSliderValue,
                min: 0.0,
                max: maxSliderValue,
                activeColor: Colors.white,
                inactiveColor: Colors.white.withValues(alpha: 0.24),
                onChanged: (value) {
                  playerManager.seek(Duration(milliseconds: value.toInt()));
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _formatDuration(position),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    _formatDuration(duration),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 6),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                icon: Icon(
                  Icons.shuffle_rounded,
                  color: playerManager.isShuffling
                      ? accent
                      : Colors.white.withValues(alpha: 0.6),
                  size: 26,
                ),
                onPressed: playerManager.toggleShuffle,
              ),
              IconButton(
                icon: const Icon(Icons.skip_previous_rounded, color: Colors.white, size: 42),
                onPressed: playerManager.playPrevious,
              ),
              Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: IconButton(
                  icon: Icon(
                    isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: Colors.black,
                    size: 44,
                  ),
                  onPressed: playerManager.togglePlayPause,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.skip_next_rounded, color: Colors.white, size: 42),
                onPressed: playerManager.playNext,
              ),
              IconButton(
                icon: Icon(loopIcon, color: loopColor, size: 26),
                tooltip: 'Loop: ${loopMode.name}',
                onPressed: playerManager.cycleLoopMode,
              ),
            ],
          ),

          const SizedBox(height: 14),

          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _UtilityButton(
                      icon: Icons.lyrics_outlined,
                      label: 'Lyrics',
                      active: _showLyrics,
                      accent: accent,
                      onTap: () => setState(() => _showLyrics = !_showLyrics),
                    ),
                    _UtilityButton(
                      icon: Icons.tune_rounded,
                      label: 'Tweaks',
                      active: (playerManager.playbackSpeed - 1.0).abs() > 0.01 ||
                          playerManager.skipSilence ||
                          playerManager.crossfadeSeconds > 0,
                      accent: accent,
                      onTap: () => _showAudioTweaksSheet(context, playerManager),
                    ),
                    _UtilityButton(
                      icon: Icons.bedtime_outlined,
                      label: playerManager.sleepRemaining != null
                          ? '${playerManager.sleepRemaining!.inMinutes}m'
                          : (playerManager.stopAfterTrack ? 'Track' : 'Sleep'),
                      active: playerManager.sleepRemaining != null ||
                          playerManager.stopAfterTrack,
                      accent: accent,
                      onTap: () => _showSleepTimerSheet(context, playerManager),
                    ),
                    _UtilityButton(
                      icon: Icons.queue_music,
                      label: 'Queue',
                      active: false,
                      accent: accent,
                      onTap: () => _showQueueSheet(context, playerManager),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLyricsView(PlayerManager playerManager) {
    if (playerManager.isLoadingLyrics) {
      return const Center(
        key: ValueKey('lyrics_loading'),
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    final lyrics = playerManager.lyrics;
    if (lyrics.isEmpty) {
      return Center(
        key: const ValueKey('lyrics_empty'),
        child: Text(
          'No lyrics available for this track.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 15),
        ),
      );
    }

    if (lyrics.isSynced) {
      final activeIndex = LyricsService.activeLineIndex(
        lyrics.syncedLines,
        playerManager.position,
      );
      _syncLyricsScroll(activeIndex);
      return ClipRRect(
        key: const ValueKey('lyrics_synced'),
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: ListView.builder(
              controller: _lyricsScrollController,
              itemCount: lyrics.syncedLines.length,
              itemBuilder: (context, index) {
                final line = lyrics.syncedLines[index];
                final isActive = index == activeIndex;
                return GestureDetector(
                  onTap: () => playerManager.seek(line.timestamp),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 220),
                      style: TextStyle(
                        color: isActive
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.42),
                        fontSize: isActive ? 21 : 17,
                        fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
                        height: 1.35,
                      ),
                      child: isActive
                          ? TimedLyricText(line: line, position: playerManager.position)
                          : Text(line.text),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      key: const ValueKey('lyrics_plain'),
      padding: const EdgeInsets.all(16),
      child: Text(
        lyrics.plainLyrics,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.85),
          fontSize: 16,
          height: 1.6,
        ),
      ),
    );
  }
}

class _UtilityButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  const _UtilityButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? accent : Colors.white.withValues(alpha: 0.85);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: active ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  final String label;
  final String value;

  const _StatRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: Colors.grey[400], fontSize: 13)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
