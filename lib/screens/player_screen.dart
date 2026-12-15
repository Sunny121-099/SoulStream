import 'dart:ui';
import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/app_haptics.dart';
import '../services/app_preferences.dart';
import '../services/audio_sources.dart';
import '../services/download_service.dart';
import '../services/lyrics_appearance.dart';
import '../services/lyrics_service.dart';
import '../services/player_manager.dart';
import '../widgets/design_effects.dart';
import '../widgets/song_tile.dart';
import '../widgets/sweet_buttons.dart';
import '../widgets/track_download_button.dart';
import '../widgets/track_slider.dart';
import '../widgets/timed_lyric_text.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    this.embedded = false,
    this.lyricsNotifier,
    this.onCollapse,
    this.onLyricsModeChanged,
    this.onHeaderDragStart,
    this.onHeaderDragUpdate,
    this.onHeaderDragEnd,
  });

  final bool embedded;
  final ValueNotifier<bool>? lyricsNotifier;
  final VoidCallback? onCollapse;
  final ValueChanged<bool>? onLyricsModeChanged;
  final GestureDragStartCallback? onHeaderDragStart;
  final GestureDragUpdateCallback? onHeaderDragUpdate;
  final GestureDragEndCallback? onHeaderDragEnd;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with SingleTickerProviderStateMixin {
  final ScrollController _lyricsScrollController = ScrollController();
  final _activeLyricKey = GlobalKey();
  late final AnimationController _snapBackController;
  Animation<double>? _snapAnimation;
  bool _showLyrics = false;
  int _lastScrolledLine = -1;
  double _dragOffset = 0.0;

  @override
  void initState() {
    super.initState();
    _showLyrics = widget.lyricsNotifier?.value ?? false;
    widget.lyricsNotifier?.addListener(_onExternalLyricsChanged);
    AppPreferences.instance.addListener(_onAppPreferencesChanged);
    _snapBackController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() {
        if (_snapAnimation != null && mounted) {
          setState(() => _dragOffset = _snapAnimation!.value);
        }
      });
  }

  @override
  void didUpdateWidget(covariant PlayerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lyricsNotifier != widget.lyricsNotifier) {
      oldWidget.lyricsNotifier?.removeListener(_onExternalLyricsChanged);
      widget.lyricsNotifier?.addListener(_onExternalLyricsChanged);
      _showLyrics = widget.lyricsNotifier?.value ?? _showLyrics;
    }
  }

  void _onExternalLyricsChanged() {
    final next = widget.lyricsNotifier?.value;
    if (next != null && next != _showLyrics && mounted) {
      setState(() => _showLyrics = next);
    }
  }

  void _onAppPreferencesChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.lyricsNotifier?.removeListener(_onExternalLyricsChanged);
    AppPreferences.instance.removeListener(_onAppPreferencesChanged);
    _snapBackController.dispose();
    _lyricsScrollController.dispose();
    super.dispose();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (_snapBackController.isAnimating) {
      _snapBackController.stop();
    }
    final next = _dragOffset + details.delta.dy;
    if (next != _dragOffset) {
      setState(() => _dragOffset = next.clamp(0.0, 520.0));
    }
  }

  void _handleDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (_dragOffset > 110 || velocity > 650) {
      AppHaptics().tabTap();
      Navigator.of(context).pop();
      return;
    }
    _snapAnimation = Tween<double>(begin: _dragOffset, end: 0.0).animate(
      CurvedAnimation(
        parent: _snapBackController,
        curve: Curves.easeOutExpo,
      ),
    );
    _snapBackController.forward(from: 0);
  }

  String _formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final minutes = twoDigits(duration.inMinutes.remainder(60));
    final seconds = twoDigits(duration.inSeconds.remainder(60));
    return '$minutes:$seconds';
  }

  void _syncLyricsScroll(int activeIndex, LyricsStyle style) {
    if (activeIndex < 0 || activeIndex == _lastScrolledLine) return;
    _lastScrolledLine = activeIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_lyricsScrollController.hasClients) return;
      final activeLine = _activeLyricKey.currentContext;
      if (activeLine != null) {
        Scrollable.ensureVisible(activeLine,
            duration: const Duration(milliseconds: 350), alignment: 0.32);
        return;
      }
      final lineHeight = switch (style) {
        LyricsStyle.flow => 56.0,
        LyricsStyle.focus => 42.0,
        LyricsStyle.classic => 46.0,
      };
      final target = (activeIndex * lineHeight - 90.0).clamp(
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

  void _showQueueSheet(BuildContext context, PlayerManager playerManager) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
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
                          Expanded(
                            child: Text(
                              '${playerManager.queueTitle} · ${queue.length}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, color: Colors.white70),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ),
                    const Divider(color: Colors.white12, height: 1), if (AppPreferences.instance.showQueueHistory && playerManager.recentQueueHistory.isNotEmpty) ...[const Padding(padding: EdgeInsets.fromLTRB(20, 10, 20, 6), child: Align(alignment: Alignment.centerLeft, child: Text('Recently played', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.4)))), SizedBox(height: 68, child: ListView.separated(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), itemCount: playerManager.recentQueueHistory.length > 25 ? 25 : playerManager.recentQueueHistory.length, separatorBuilder: (_, __) => const SizedBox(width: 8), itemBuilder: (context, index) { final item = playerManager.recentQueueHistory[index]; return InkWell(borderRadius: BorderRadius.circular(10), onTap: () => playerManager.playSong(item), child: Container(width: 170, padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(10)), child: Row(children: [ArtworkThumb(song: item, size: 42, borderRadius: 6), const SizedBox(width: 8), Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)), Text(item.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.grey[400], fontSize: 11))]))]))); })), const Padding(padding: EdgeInsets.fromLTRB(20, 8, 20, 4), child: Align(alignment: Alignment.centerLeft, child: Text('Now Playing', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.4))))],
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
                              proxyDecorator: (child, index, animation) => Material(
                                type: MaterialType.transparency,
                                child: child,
                              ),
                              itemBuilder: (context, index) {
                                final item = queue[index];
                                final isCurrent = index == playerManager.currentIndex;
                                return Dismissible(
                                  key: ValueKey('${item.id}_$index'),
                                  direction: DismissDirection.endToStart,
                                  background: Container(
                                    alignment: Alignment.centerRight,
                                    padding: const EdgeInsets.only(right: 20),
                                    color: Colors.red.withValues(alpha: 0.7),
                                    child: const Icon(Icons.delete_outline, color: Colors.white),
                                  ),
                                  onDismissed: (_) => playerManager.removeFromQueue(index),
                                  child: ListTile(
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
                                    trailing: const Icon(
                                      Icons.drag_handle_rounded,
                                      color: Colors.white38,
                                    ),
                                    onTap: () => playerManager.playQueueItem(index),
                                  ),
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

  Future<void> _showQualitySheet(PlayerManager player) async {
    final sources = AudioSources.instance;
    final quality = await showModalBottomSheet<AudioQuality>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (context) => ListenableBuilder(
        listenable: sources,
        builder: (context, _) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Streaming quality',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (player.dataSaverMode)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                  child: Text('Data saver currently prefers low bitrate.'),
                ),
              for (final quality in [
                AudioQuality.low,
                AudioQuality.high,
              ])
                ListTile(
                  title: Text(quality.streamingLabel),
                  trailing: quality == sources.streamQuality
                      ? const Icon(Icons.check_rounded)
                      : null,
                  selected: quality == sources.streamQuality,
                  onTap: () => Navigator.pop(context, quality),
                ),
              SwitchListTile(
                title: const Text('Lossless'),
                subtitle: Text(
                  player.streamCodec == null
                      ? 'Use lossless audio when available'
                      : 'Current stream: ${player.streamCodec}',
                ),
                value: sources.streamQuality == AudioQuality.lossless,
                onChanged: (enabled) => Navigator.pop(
                  context, enabled ? AudioQuality.lossless : AudioQuality.high,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (quality != null) await player.changeStreamingQuality(quality);
  }

  void _showTrackInfo(
    BuildContext context,
    PlayerManager playerManager,
    Song song,
  ) {
    final isOffline = DownloadService().isDownloaded(song);
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFF12121A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.8,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Music information',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: ProgressiveArtworkImage(
                          url: song.imageUrl,
                          width: 64,
                          height: 64,
                          seed: song.title,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          song.title,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _StatRow(
                    'Artists',
                    song.artist.isEmpty ? 'Unavailable' : song.artist,
                  ),
                  _StatRow(
                    'Album',
                    song.album.isEmpty ? 'Unavailable' : song.album,
                  ),
                  _StatRow(
                    'Duration',
                    song.isLiveRadio
                        ? 'Live stream'
                        : _formatDuration(
                            playerManager.duration == Duration.zero
                                ? song.duration
                                : playerManager.duration,
                          ),
                  ),
                  const Divider(height: 24),
                  _StatRow(
                    'Source',
                    isOffline
                        ? 'Offline · ${playerManager.streamSource ?? song.displaySource}'
                        : playerManager.streamSource ?? song.displaySource,
                  ),
                  _StatRow('Codec', playerManager.streamCodec ?? 'Unavailable'),
                  _StatRow(
                    'Bitrate',
                    playerManager.streamBitrate == null
                        ? 'Unavailable'
                        : '${(playerManager.streamBitrate! / 1000).round()} kbps',
                  ),
                  if (playerManager.streamBitDepth case final depth?)
                    _StatRow('Bit depth', '$depth-bit'),
                  if (playerManager.streamSampleRate case final rate?)
                    _StatRow('Sample rate', '${rate / 1000} kHz'),
                  if (song.youtubeVideoId.isNotEmpty)
                    _StatRow('Track ID', song.youtubeVideoId),
                  _StatRow('Playback Speed', '${playerManager.playbackSpeed}x'),
                  _StatRow(
                    'Crossfade',
                    playerManager.crossfadeSeconds == 0
                        ? 'Off'
                        : '${playerManager.crossfadeSeconds}s',
                  ),
                  _StatRow(
                    'Skip Silence',
                    playerManager.skipSilence ? 'On' : 'Off',
                  ),
                  _StatRow(
                    'Lyrics',
                    playerManager.lyrics.isSynced
                        ? (playerManager.lyrics.syncedLines.any(
                                (line) => line.words.isNotEmpty,
                              )
                              ? 'Word-synced'
                              : 'Line-synced')
                        : (playerManager.lyrics.isEmpty
                              ? 'Unavailable'
                              : 'Plain'),
                  ),
                  _StatRow(
                    'Transport',
                    song.isAsset
                        ? 'Local Asset WAV'
                        : (isOffline
                              ? 'Offline audio'
                              : (song.isLiveRadio
                                    ? 'Live Radio Stream'
                                    : (song.isLocalDevice
                                          ? 'MediaStore Local'
                                          : 'HTTPS Stream'))),
                  ),
                ],
              ),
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
      listenable: Listenable.merge([
        playerManager,
        DownloadService(),
        LyricsAppearance.instance,
      ]),
      builder: (context, _) {
        final song = playerManager.currentSong;
        final colors = playerManager.artworkColors;
        if (widget.embedded) {
          if (song == null) return const SizedBox.shrink();
          return Material(
            type: MaterialType.transparency,
            child: _buildPlayerBody(
              context,
              playerManager,
              song,
              colors.primary,
            ),
          );
        }

        final playerTheme = AppPreferences.instance.playerTheme; final deepTint = playerTheme == 'simple' ? Colors.black : (playerTheme == 'legacy' ? Color.lerp(colors.primary, const Color(0xFF08080A), 0.88)! : Color.lerp(colors.primary, const Color(0xFF0D0D10), 0.72)!);
        final bottomTint = playerTheme == 'simple' ? Colors.black : (playerTheme == 'legacy' ? Color.lerp(colors.secondary, Colors.black, 0.94)! : Color.lerp(colors.secondary, Colors.black, 0.85)!);
        final dragFraction = (_dragOffset / 340).clamp(0.0, 1.0);
        final cornerRadius = (_dragOffset * 0.22).clamp(0.0, 32.0);

        return Scaffold(
          backgroundColor:
              Colors.black.withValues(alpha: (1 - dragFraction * 0.55).clamp(0.35, 1.0)),
          body: Transform.translate(
            offset: Offset(0, _dragOffset),
            child: ClipRRect(
              borderRadius: BorderRadius.vertical(top: Radius.circular(cornerRadius)),
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onVerticalDragUpdate: _showLyrics ? null : _handleDragUpdate,
                onVerticalDragEnd: _showLyrics ? null : _handleDragEnd,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 520),
                  curve: Curves.easeOutExpo,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        deepTint,
                        bottomTint,
                        Colors.black,
                      ],
                      stops: const [0.0, 0.58, 1.0],
                    ),
                  ),
                  child: song == null
                      ? const SafeArea(
                          child: Center(
                            child: Text(
                              'No song playing',
                              style: TextStyle(color: Colors.white70),
                            ),
                          ),
                        )
                      : _buildPlayerBody(
                          context, playerManager, song, colors.primary),
                ),
              ),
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
    final duration = playerManager.duration;
    final double maxSliderValue =
        duration.inMilliseconds > 0 ? duration.inMilliseconds.toDouble() : 1.0;

    final loopMode = playerManager.loopMode;
    final IconData loopIcon = loopMode == LoopModeOption.one
        ? Icons.repeat_one_rounded
        : Icons.repeat_rounded;
    final Color loopColor =
        loopMode == LoopModeOption.off ? Colors.white60 : Colors.white;
    final topPad = MediaQuery.paddingOf(context).top;

    return Stack(
      children: [
        SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(22, topPad + 8, 22, 14),
            child: Column(
              children: [
                GestureDetector(
                  key: const ValueKey('player_drag_handle'),
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragStart: widget.onHeaderDragStart,
                  onVerticalDragUpdate:
                      widget.onHeaderDragUpdate ?? _handleDragUpdate,
                  onVerticalDragEnd:
                      widget.onHeaderDragEnd ?? _handleDragEnd,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 4.5,
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      Center(
                        child: _QueueHeading(
                          title: playerManager.queueTitle,
                          active: isPlaying && !playerManager.isBuffering,
                          onTap: () {
                            AppHaptics().tabTap();
                            _showQueueSheet(context, playerManager);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(_showLyrics),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    tween: Tween(begin: 0.0, end: 1.0),
                    builder: (context, progress, child) => Opacity(
                      opacity: progress,
                      child: Transform.translate(
                        offset: Offset(0, (1 - progress) * (_showLyrics ? 12 : 7)),
                        child: child,
                      ),
                    ),
                    child: Column(
                      children: [
                        if (_showLyrics) ...[
                          const SizedBox(height: 12),
                          GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onVerticalDragStart: widget.onHeaderDragStart,
                            onVerticalDragUpdate:
                                widget.onHeaderDragUpdate ?? _handleDragUpdate,
                            onVerticalDragEnd:
                                widget.onHeaderDragEnd ?? _handleDragEnd,
                            child: Row(
                              children: [
                                ArtworkThumb(song: song, size: 48, borderRadius: 10),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: ShaderMask(
                                    shaderCallback: (bounds) => const LinearGradient(
                                      colors: [
                                        Colors.white,
                                        Colors.white,
                                        Colors.transparent
                                      ],
                                      stops: [0.0, 0.85, 1.0],
                                    ).createShader(bounds),
                                    blendMode: BlendMode.dstIn,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          song.title,
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.clip,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          song.artist,
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.clip,
                                          style: const TextStyle(
                                            color: Colors.white60,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                SweetHeartButton(
                                  isFavorite: isFav,
                                  inactiveColor: Colors.white,
                                  onToggle: () => playerManager.toggleFavorite(song),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Expanded(child: _buildLyricsView(playerManager)),
                        ] else ...[
                          Expanded(
                            child: widget.embedded
                                ? const SizedBox.shrink()
                                : Center(
                                    child: Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(AppPreferences.instance.fullScreenCoverArt ? 12 : 26),
                                        boxShadow: [
                                          BoxShadow(
                                            color: accent.withValues(alpha: 0.34),
                                            blurRadius: 34,
                                            offset: const Offset(0, 14),
                                          ),
                                        ],
                                      ),
                                      child: ArtworkThumb(
                                        song: song,
                                        size: AppPreferences.instance.fullScreenCoverArt ? MediaQuery.of(context).size.width - 32 : 280,
                                        borderRadius: AppPreferences.instance.fullScreenCoverArt ? 12 : 26,
                                        iconSize: 92,
                                      ),
                                    ),
                                  ),
                          ),
                          AnimatedSwitcher(
                            duration: AppHaptics().uiDuration,
                            switchInCurve: Curves.easeOutExpo,
                            switchOutCurve: Curves.easeIn,
                            child: Row(
                              key: ValueKey(song.id),
                              children: [
                                Expanded(
                                  child: ShaderMask(
                                    shaderCallback: (bounds) => const LinearGradient(
                                      colors: [
                                        Colors.white,
                                        Colors.white,
                                        Colors.transparent
                                      ],
                                      stops: [0.0, 0.88, 1.0],
                                    ).createShader(bounds),
                                    blendMode: BlendMode.dstIn,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          song.title,
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.clip,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 23,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.4,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          song.artist,
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.clip,
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.72),
                                            fontSize: 15.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.14),
                                    shape: BoxShape.circle,
                                  ),
                                  child: SweetHeartButton(
                                    isFavorite: isFav,
                                    inactiveColor: Colors.white,
                                    size: 24,
                                    onToggle: () => playerManager.toggleFavorite(song),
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
                if (AppPreferences.instance.showStatsForNerds) ...[
                  const SizedBox(height: 8),
                  Builder(
                    builder: (context) {
                      final parts = <String>[
                        if (playerManager.streamCodec != null &&
                            playerManager.streamCodec!.isNotEmpty)
                          playerManager.streamCodec!,
                        if (playerManager.streamBitrate != null)
                          '${(playerManager.streamBitrate! / 1000).round()} kbps',
                        if (playerManager.streamSampleRate != null)
                          '${playerManager.streamSampleRate! / 1000} kHz',
                        if (playerManager.streamBitDepth != null)
                          '${playerManager.streamBitDepth}-bit',
                        if (playerManager.streamSource != null &&
                            playerManager.streamSource!.isNotEmpty)
                          playerManager.streamSource!,
                      ];
                      if (parts.isEmpty) return const SizedBox.shrink();
                      return Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.42),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: Text(
                          parts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 8),
                if (song.isLiveRadio) ...[
                  if (!AppPreferences.instance.hideSongStatus)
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
                  else
                    const SizedBox(height: 16),
                ]
                else ...[
                  ValueListenableBuilder<Duration>(
                    valueListenable: playerManager.positionListenable,
                    builder: (context, position, _) => Column(
                      children: [
                        TrackSlider(
                          readPulse: () => playerManager.beatWaveLevel,
                          key: ValueKey(song.id),
                          position: position.inMilliseconds.toDouble().clamp(0.0, maxSliderValue),
                          maximum: maxSliderValue,
                          playing: isPlaying,
                          enabled: duration > Duration.zero,
                          accentColor: accent,
                          onSeek: (value) => playerManager.seek(
                            Duration(milliseconds: value.round()),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: DefaultTextStyle(
                            style: const TextStyle(color: Colors.white60,
                                fontSize: 12, fontWeight: FontWeight.w600),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(_formatDuration(position)),
                                Text(AppPreferences.instance.showTotalDuration
                                    ? _formatDuration(duration)
                                    : (duration > position
                                        ? '-${_formatDuration(duration - position)}'
                                        : _formatDuration(duration))),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.shuffle_rounded,
                        color: playerManager.isShuffling
                            ? Colors.white
                            : Colors.white54,
                        size: 24,
                      ),
                      onPressed: () {
                        AppHaptics().tabTap();
                        playerManager.toggleShuffle();
                      },
                    ),
                    BounceTransportButton(
                      direction: -1,
                      icon: Icons.fast_rewind_rounded,
                      size: 42,
                      color: Colors.white,
                      tooltip: 'Previous',
                      onPressed: playerManager.playPrevious,
                    ),
                    IconButton(
                      tooltip: playerManager.isWaitingToRetry
                          ? 'Cancel retry'
                          : playerManager.isBuffering
                          ? 'Buffering'
                          : isPlaying ? 'Pause' : 'Play',
                      iconSize: 56,
                      icon: SizedBox.square(
                        dimension: 56,
                        child: Center(
                          child: playerManager.isBuffering
                              ? const SizedBox.square(
                                  dimension: 34,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 3, color: Colors.white),
                                )
                              : Icon(isPlaying || playerManager.isWaitingToRetry
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                                  color: Colors.white),
                        ),
                      ),
                      onPressed: playerManager.isLoadingTrack ? null : () {
                        AppHaptics().transport();
                        playerManager.togglePlayPause();
                      },
                    ),
                    BounceTransportButton(
                      direction: 1,
                      icon: Icons.fast_forward_rounded,
                      size: 42,
                      color: Colors.white,
                      tooltip: 'Next',
                      onPressed: playerManager.playNext,
                    ),
                    IconButton(
                      icon: Icon(loopIcon, color: loopColor, size: 24),
                      tooltip: 'Loop: ${loopMode.name}',
                      onPressed: () {
                        AppHaptics().tabTap();
                        playerManager.cycleLoopMode();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                RepaintBoundary(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14)),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceAround,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _UtilityButton(
                          icon: Icons.chat_bubble_outline_rounded,
                          label: 'Lyrics',
                          active: _showLyrics,
                          accent: Colors.white,
                          onTap: () {
                            AppHaptics().tabTap();
                            final next = !_showLyrics;
                            setState(() => _showLyrics = next);
                            widget.lyricsNotifier?.value = next;
                            widget.onLyricsModeChanged?.call(next);
                          },
                        ),
                            TrackDownloadButton(song: song),
                            _UtilityButton(
                              icon: Icons.high_quality_outlined,
                              label: 'Quality',
                              active: true,
                              accent: playerManager.artworkColors.primary,
                              onTap: () {
                                AppHaptics().tabTap();
                                _showQualitySheet(playerManager);
                              },
                            ),
                            _UtilityButton(
                              icon: Icons.info_outline_rounded,
                              label: 'Info',
                              active: false,
                              accent: Colors.white,
                              onTap: () {
                                AppHaptics().tabTap();
                                _showTrackInfo(context, playerManager, song);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLyricsView(PlayerManager playerManager) {
    final appearance = LyricsAppearance.instance.value;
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

    if (lyrics.isSynced) { final reduceBlur = AppPreferences.instance.reduceDynamicBlur || AppPreferences.instance.lowResourceMode; Widget wrapBlur(Widget child) => reduceBlur ? child : BackdropFilter(filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12), child: child);
      return ClipRRect(
        key: const ValueKey('lyrics_synced'),
        borderRadius: BorderRadius.circular(20),
        child: wrapBlur(
          // blur handled by wrapBlur
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              color: reduceBlur ? const Color(0xFF141418) : Colors.black.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: ValueListenableBuilder<Duration>(
              valueListenable: playerManager.positionListenable,
              builder: (context, position, _) {
                final activeIndex = LyricsService.activeLineIndex(lyrics.syncedLines, position);
                _syncLyricsScroll(activeIndex, appearance);
                return ListView.builder(
              controller: _lyricsScrollController,
              itemCount: lyrics.syncedLines.length,
              itemBuilder: (context, index) {
                final line = lyrics.syncedLines[index];
                final isActive = index == activeIndex;
                final flow = appearance == LyricsStyle.flow;
                final focus = appearance == LyricsStyle.focus;
                final highlight = focus
                    ? Color.lerp(playerManager.artworkColors.primary,
                        Colors.white, 0.65)!
                    : Colors.white;
                return GestureDetector(
                  key: isActive ? _activeLyricKey : null,
                  onTap: () => playerManager.seek(line.timestamp),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    padding: EdgeInsets.symmetric(
                        vertical: flow ? 11 : 8, horizontal: 10),
                    decoration: BoxDecoration(
                      color: isActive
                          ? Color.lerp(playerManager.artworkColors.primary,
                              Colors.white, 0.38)!.withValues(alpha: 0.24)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 220),
                      style: TextStyle(
                        color: isActive
                            ? highlight
                            : Colors.white.withValues(alpha: flow ? 0.38 : 0.52),
                        fontSize: flow ? (isActive ? 29 : 23) : (isActive ? 21 : 17),
                        fontWeight: isActive || flow ? FontWeight.bold : FontWeight.w500,
                        height: 1.35,
                      ),
                      child: isActive
                          ? TimedLyricText(line: line, position: position)
                          : (AppPreferences.instance.blurUnfocusedLyrics &&
                                  AppHaptics().fluidMotion
                              ? ImageFiltered(
                                  imageFilter: ImageFilter.blur(
                                    sigmaX: 1.8,
                                    sigmaY: 1.8,
                                  ),
                                  child: Text(line.text),
                                )
                              : Text(line.text)),
                    ),
                  ),
                );
              },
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
          fontSize: appearance == LyricsStyle.flow ? 23 : 16,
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

class _QueueHeading extends StatefulWidget {
  const _QueueHeading({required this.title, required this.active, required this.onTap});

  final String title;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_QueueHeading> createState() => _QueueHeadingState();
}

class _QueueHeadingState extends State<_QueueHeading>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1800));

  void _updateMotion() {
    if (widget.active && !MediaQuery.disableAnimationsOf(context)) {
      if (!_motion.isAnimating) _motion.repeat();
    } else if (_motion.isAnimating) {
      _motion.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMotion();
  }

  @override
  void didUpdateWidget(_QueueHeading oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateMotion();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = Text(
      widget.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
    );
    return TextButton(
      onPressed: widget.onTap,
      style: TextButton.styleFrom(
        foregroundColor: Colors.white60,
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      child: Semantics(
        hint: 'Open queue',
        child: _motion.isAnimating
            ? RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _motion,
                  child: title,
                  builder: (context, child) {
                    final offset = _motion.value * 2 - 1;
                    return ShaderMask(
                      blendMode: BlendMode.srcIn,
                      shaderCallback: (bounds) => LinearGradient(
                        begin: Alignment(offset, 0),
                        end: Alignment(offset + 2, 0),
                        colors: const [
                          Color(0x83FFFFFF),
                          Color(0x83FFFFFF),
                          Colors.white,
                          Color(0x83FFFFFF),
                          Color(0x83FFFFFF),
                        ],
                        stops: const [0, 0.33, 0.5, 0.67, 1],
                        tileMode: TileMode.repeated,
                      ).createShader(bounds),
                      child: child,
                    );
                  },
                ),
              )
            : title,
      ),
    );
  }
}
