import 'dart:ui';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../widgets/output_controls.dart';
import '../widgets/lossless_upgrade_feedback.dart';
import '../widgets/player_title.dart';
import '../widgets/player_status_text.dart';
import '../widgets/soulmate_entry.dart';
import 'soulmate_screen.dart';
import 'catalog_screen.dart';
import 'origin_destination.dart';
import '../models/playback_origin.dart';
import '../services/player_sheet_controller.dart';
import '../services/youtube_api_service.dart';
import '../widgets/playlist_picker.dart';
import '../widgets/dislike_action.dart';
import 'package:flutter/material.dart';
import '../widgets/glass_overlays.dart';
import '../models/song.dart';
import '../services/app_haptics.dart';
import '../services/analytics_events.dart';
import '../services/analytics_runtime.dart';
import '../services/app_preferences.dart';
import '../services/audio_sources.dart';
import '../services/download_service.dart';
import '../services/hinglish_lyrics.dart';
import '../services/lyrics_appearance.dart';
import '../services/lyrics_display_options.dart';
import '../services/lyrics_meaning.dart';
import '../services/lyrics_service.dart';
import '../services/player_manager.dart';
import '../services/list_autoplay_session.dart';
import '../services/song_share_link.dart';
import '../widgets/design_effects.dart';
import '../widgets/song_tile.dart';
import '../widgets/sweet_buttons.dart';
import '../widgets/track_download_button.dart';
import '../widgets/track_slider.dart';
import '../widgets/timed_lyric_text.dart';
import '../widgets/motion_lyric_text.dart';
import '../widgets/lyrics_credit.dart';
import '../widgets/player_cover.dart';
import '../widgets/square_cover_motion.dart';
import '../widgets/queue_player_style.dart';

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
  LyricsStyle? _lastScrolledStyle;
  LyricsResult? _lastLyrics;
  double _dragOffset = 0.0;
  final _scrub = ValueNotifier<({Song song, Duration at})?>(null);
  final _upgradeFeedback = LosslessUpgradeFeedback();
  final _menuUpgradeFeedback = LosslessUpgradeFeedback();
  int _seekRevision = 0;

  void _preview(Song song, double? ms) {
    _seekRevision++;
    _scrub.value = ms == null ? null : (song: song, at: Duration(milliseconds: ms.round()));
  }

  Future<void> _seek(PlayerManager player, Song song, double ms) async {
    if (!identical(player.currentSong, song)) return;
    // Retain the preview until the audio engine acknowledges the seek.
    // A later gesture or a new recording owns its own playhead.
    _preview(song, ms);
    final revision = _seekRevision;
    try {
      await player.seek(_scrub.value!.at);
    } finally {
      if (mounted && revision == _seekRevision) _scrub.value = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _showLyrics = widget.lyricsNotifier?.value ?? false;
    widget.lyricsNotifier?.addListener(_onExternalLyricsChanged);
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

  @override
  void dispose() {
    widget.lyricsNotifier?.removeListener(_onExternalLyricsChanged);
    _snapBackController.dispose();
    _lyricsScrollController.dispose();
    _scrub.dispose();
    _upgradeFeedback.dispose();
    _menuUpgradeFeedback.dispose();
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
    return duration.inHours > 0 ? '${duration.inHours}:$minutes:$seconds' : '$minutes:$seconds';
  }

  void _syncLyricsScroll(int activeIndex, LyricsStyle style, LyricsResult lyrics, bool reduceMotion) {
    final changed = _lastScrolledStyle != style || _lastLyrics != lyrics;
    if (!changed && activeIndex == _lastScrolledLine) return;
    _lastScrolledLine = activeIndex;
    _lastScrolledStyle = style;
    _lastLyrics = lyrics;
    if (style == LyricsStyle.stacked) return;
    final immediate = changed || reduceMotion;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_lyricsScrollController.hasClients ||
          activeIndex != _lastScrolledLine || _lastScrolledStyle != style) {
        return;
      }
      if (activeIndex < 0) {
        _lyricsScrollController.jumpTo(0);
        return;
      }
      final activeLine = _activeLyricKey.currentContext;
      if (activeLine != null) {
        Scrollable.ensureVisible(activeLine, alignment: .32,
            duration: immediate ? Duration.zero : const Duration(milliseconds: 350));
        return;
      }
      // A seek or a style change may put the line outside the lazy list.
      // Estimate from the actual scroll extent, then align the mounted row.
      final scroll = _lyricsScrollController.position;
      final target = ((scroll.maxScrollExtent + scroll.viewportDimension) *
          activeIndex / lyrics.syncedLines.length - scroll.viewportDimension * .32)
          .clamp(0.0, scroll.maxScrollExtent);
      _lyricsScrollController.jumpTo(target);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final row = _activeLyricKey.currentContext;
        if (mounted && row != null && _lastScrolledLine == activeIndex) {
          Scrollable.ensureVisible(row, alignment: .32);
        }
      });
    });
  }

  bool _queueMode = false;

  void _panel(bool queue) {
    final next = !_showLyrics || queue != _queueMode;
    if (next) AnalyticsRuntime.instance.feature(queue ? AnalyticsFeature.queue : AnalyticsFeature.lyrics, AnalyticsAction.open);
    setState(() {
      _queueMode = next && queue;
      _showLyrics = next;
      _lastScrolledLine = -1;
    });
    widget.lyricsNotifier?.value = next;
    widget.onLyricsModeChanged?.call(next);
  }

  Widget _more(PlayerManager player, Song song) => IconButton(
    tooltip: 'Song options',
    style: IconButton.styleFrom(backgroundColor: Colors.white12),
    icon: const Icon(Icons.more_horiz),
    onPressed: () => _options(player, song),
  );

  void _requestUpgrade(PlayerManager player, Song song,
      LosslessUpgradeFeedback feedback) {
    feedback.request(
      quality: player.manualQuality,
      currentChanges: player,
      isCurrent: () => mounted && player.isCurrentSong(song),
      run: () => player.upgradeCurrent(song),
    );
  }

  Future<void> _options(PlayerManager player, Song song) async {
    final source = player.origin;
    final soulmate = SoulmateConfigScope.maybeControllerOf(context);
    final controller = PlayerSheetController.instance;
    bool playlistExists(String id) => player.playlists.any((pl) => pl.id == id);
    bool mixExists(String id) => player.queue.any((s) => s.id == id);
    // A matching song action already opens this exact catalog entry, including
    // when offline. Keep the artist picker for songs with multiple artists.
    final sameEntry = source != null && source.valid &&
        ((source.type == OriginType.album && song.album.isNotEmpty && source.id == song.albumId) ||
         (source.type == OriginType.artist && song.artist.isNotEmpty && source.id == song.artistId));
    final destination = OriginDestination.resolve(sameEntry ? null : source,
      canReturn: controller.canReturn, playlistExists: playlistExists,
      mixExists: mixExists, catalog: YouTubeApiService(),
    ).catchError((Object _) => null);
    _menuUpgradeFeedback.clear();
    final action = await showSoulGlassSheet<String>(
      context: context, useRootNavigator: true, isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheet) {
        Widget option(String name, IconData icon, [String? detail]) => ListTile(
          leading: Icon(icon), title: Text(name),
          subtitle: detail == null ? null : Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => Navigator.pop(sheet, name),
        );
        return SafeArea(child: ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * .82),
                  child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(10), children: [
                    Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                      ListenableBuilder(listenable: player, builder: (_, __) {
                        final liked = player.isFavorite(song);
                        return TextButton.icon(
                          onPressed: player.isCurrentSong(song) ? () => Navigator.pop(sheet, 'Like') : null,
                          icon: Icon(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                              color: liked ? player.artworkColors.primary : Colors.white),
                          label: Text(liked ? 'Unlike' : 'Like'));
                      }),
                      TextButton.icon(onPressed: () => Navigator.pop(sheet, 'Share'),
                        icon: const Icon(Icons.ios_share), label: const Text('Share')),
                    ]),
                    const Divider(),
                    FutureBuilder<OriginDestination?>(
                      future: destination,
                      builder: (context, snapshot) {
                        final target = snapshot.data;
                        if (target == null || source != player.origin) return const SizedBox.shrink();
                        return ListTile(
                          leading: Icon(target.icon), title: Text(target.source.label),
                          onTap: () => Navigator.pop(sheet, 'returnToOrigin'),
                        );
                      },
                    ),
                    ListenableBuilder(listenable: player, builder: (context, _) {
                      if (!player.isCurrentSong(song)) return const SizedBox.shrink();
                      if (soulmate?.connected == true) return const SizedBox.shrink();
                      return LosslessUpgradeMenuTile(
                        quality: player.manualQuality,
                        feedback: _menuUpgradeFeedback,
                        onTap: () => _requestUpgrade(player, song, _menuUpgradeFeedback),
                      );
                    }),
                    if (soulmate != null)
                      ListTile(
                        leading: const SoulmatePairIcon(size: 28),
                        title: const Text('Soulmate'),
                        subtitle: Text(soulmate.connected ? 'Open listening room' : 'Listen together'),
                        onTap: () => Navigator.pop(sheet, 'Soulmate'),
                      ),
                    if (canDislikeRecording(song))
                      option(dislikeActionLabel(song), dislikeActionIcon(song)),
                    if (song.isYouTubeMusic) option('Open video', Icons.ondemand_video),
                    option('Add to playlist', Icons.playlist_add),
                    if (song.isYouTubeMusic) option('Start radio', Icons.sensors),
                    option('Play next', Icons.queue_play_next),
                    option('Add to queue', Icons.queue_music),
                    ListenableBuilder(
                      listenable: DownloadService(),
                      builder: (context, _) {
                        final downloads = DownloadService();
                        if (downloads.isDownloaded(song)) {
                          return const ListTile(leading: Icon(Icons.download_done),
                            title: Text('Downloaded · 100%'));
                        }
                        if (!downloads.canSaveTrack(song)) return const SizedBox.shrink();
                        if (downloads.isDownloading(song)) {
                          return ListTile(
                            leading: SizedBox.square(dimension: 22,
                                child: CircularProgressIndicator(
                                    value: downloads.progress(song), strokeWidth: 2)),
                            title: Text(downloadMenuStatus(downloads, song)),
                          );
                        }
                        return option('Download', Icons.download);
                      },
                    ),
                    const Divider(),
                    if (song.album.isNotEmpty) option('Open album', Icons.album, song.album),
                    if (song.artist.isNotEmpty) option('Open artist', Icons.mic_none, song.artist),
                    option('Song Info', Icons.info_outline),
                    option('Sleep timer', Icons.bedtime_outlined),
                  ])));
      },
    );
    if (!mounted) return;
    _menuUpgradeFeedback.clear();
    if (action == null) return;
    switch (action) {
      case 'Soulmate':
        if (soulmate != null && !soulmate.disposing) {
          await Navigator.of(context, rootNavigator: true).push<void>(
            MaterialPageRoute<void>(builder: (_) => SoulmateScreen(controller: soulmate)),
          );
        }
        return;
      case 'returnToOrigin':
        final target = await destination;
        if (!mounted || target == null || source == null || source != player.origin) return;
        if (source.type == OriginType.mix) {
          if (mixExists(source.id) && !(_queueMode && _showLyrics)) _panel(true);
        } else if (target.page != null) {
          if (source.type == OriginType.playlist && !playlistExists(source.id)) return;
          await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
            settings: RouteSettings(name: target.page is CatalogScreen
                ? 'soulstream/catalog' : 'soulstream/playlist'),
            builder: (_) => target.page!,
          ));
        } else if (controller.canReturn(source)) {
          if (!widget.embedded) Navigator.pop(context);
          controller.returnTo(source);
        }
      case 'Like': if (player.isCurrentSong(song)) player.toggleFavorite(song);
      case 'Don’t recommend this song' || 'Recommend this song again':
        await toggleDislikeRecording(context, song);
      case 'Share':
        final text = await SongShareLink.shareTextForDelivery(song);
        try {
          await playerChannel.invokeMethod<void>('shareTrack', {'text': text});
        } on MissingPluginException {
          await Clipboard.setData(ClipboardData(text: text));
        }
      case 'Streaming quality': await _showQualitySheet(player);
      case 'Add to playlist': showPlaylistPicker(context, player, song);
      case 'Start radio': await player.playSong(song);
      case 'Play next': player.playNextInQueue(song);
      case 'Add to queue': player.addToQueue(song);
      case 'Download': await downloadTrack(context, song);
      case 'Song Info': _showTrackInfo(context, player, song);
      case 'Open artist' || 'Open album':
        await CatalogScreen.forSong(context, song, artist: action == 'Open artist');
      case 'Open video':
        final uri = Uri.https('www.youtube.com', '/watch', {'v': song.youtubeVideoId});
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      case 'Sleep timer':
        final minutes = await showSoulGlassSheet<int>(context: context, useRootNavigator: true,
          builder: (sheet) => SafeArea(child: ListView(shrinkWrap: true, children: [
            for (final m in [15, 30, 45, 60, 0])
              ListTile(title: Text(m == 0 ? 'Turn off timer' : '$m minutes'),
                onTap: () => Navigator.pop(sheet, m)),
          ])));
        if (minutes != null) player.setSleepTimer(minutes == 0 ? null : Duration(minutes: minutes));
    }
  }

  Widget _queue(PlayerManager player, Color accent, IconData loopIcon) {
    final queue = player.queue;
    final first = (player.currentIndex + 1).clamp(0, queue.length).toInt();
    final hasUpcoming = first < queue.length;
    final autoPlayAvailable = player.autoPlayAvailable;
    void change(VoidCallback callback) {
      AppHaptics().tabTap();
      callback();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(child: QueueModePill(
            label: 'Shuffle', icon: Icons.shuffle_rounded, accent: accent,
            selected: player.isShuffling,
            onPressed: () => change(player.toggleShuffle),
          )),
          const SizedBox(width: 8),
          Expanded(child: QueueModePill(
            label: 'Repeat: ${player.loopMode.name}', icon: loopIcon,
            accent: accent, selected: player.loopMode != LoopModeOption.off,
            onPressed: () => change(player.cycleLoopMode),
          )),
          if (autoPlayAvailable) ...[
            const SizedBox(width: 8),
            Expanded(child: QueueModePill(
              label: 'AutoPlay', icon: Icons.all_inclusive_rounded,
              accent: accent, selected: player.autoPlayMix,
              onPressed: () => change(player.toggleAutoPlayMix),
            )),
          ],
        ]),
        if (autoPlayAvailable && player.autoPlayMix && player.hasListAutoPlayContext) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final (mode, label) in const [
                (ListAutoPlayMode.continueList, 'Continue this list'),
                (ListAutoPlayMode.similarSongs, 'Play similar songs'),
              ])
                ChoiceChip(
                  label: Text(label, style: TextStyle(
                    color: player.listAutoPlayMode == mode ? Colors.black : Colors.white,
                    fontSize: 12,
                  )),
                  selectedColor: accent,
                  backgroundColor: accent.withValues(alpha: .17),
                  side: BorderSide(color: accent.withValues(alpha: .40)),
                  checkmarkColor: Colors.black,
                  selected: player.listAutoPlayMode == mode,
                  onSelected: (selected) {
                    if (selected) change(() => player.setListAutoPlayMode(mode));
                  },
                ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Continue Playing', maxLines: 1,
                overflow: TextOverflow.ellipsis, style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white)),
              Text(hasUpcoming
                  ? (player.upcomingIsAutoPlay ? 'From AutoPlay' : player.queueTitle)
                  : player.hasUpcomingSongs
                      ? 'Shuffle will continue'
                      : player.isFindingAutoPlay && autoPlayAvailable && player.autoPlayMix
                          ? 'Finding similar songs…'
                          : autoPlayAvailable && player.autoPlayMix
                              ? 'No related songs available'
                              : 'Queue is empty',
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: accent.withValues(alpha: .82))),
            ],
          )),
          if (!hasUpcoming && !player.hasUpcomingSongs && autoPlayAvailable &&
              player.autoPlayMix && !player.isFindingAutoPlay)
            TextButton(onPressed: player.retryAutoPlay, child: const Text('Find songs')),
          IconButton(
            tooltip: 'Close queue', icon: const Icon(Icons.close_rounded),
            color: accent, onPressed: () => _panel(true),
          ),
        ]),
        if (hasUpcoming)
          Expanded(child: QueueBottomFade(
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              padding: const EdgeInsets.only(bottom: 28),
              itemCount: queue.length - first,
              // ignore: deprecated_member_use
              onReorder: (oldIndex, newIndex) =>
                  player.reorderQueue(oldIndex + first, newIndex + first),
              itemBuilder: (_, offset) {
                final i = first + offset;
                final track = queue[i];
                return Dismissible(
                  key: ValueKey((track.id, i)),
                  direction: DismissDirection.endToStart,
                  background: const ColoredBox(color: Colors.redAccent,
                    child: Align(alignment: Alignment.centerRight,
                      child: Icon(Icons.delete_outline))),
                  onDismissed: (_) => player.removeFromQueue(i),
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: ArtworkThumb(song: track, size: 44),
                    title: Text(track.title, maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white)),
                    subtitle: Text(track.artist, maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: accent.withValues(alpha: .78))),
                    trailing: ReorderableDragStartListener(
                      index: offset,
                      child: Padding(padding: const EdgeInsets.all(10),
                        child: Icon(Icons.drag_handle_rounded,
                          color: accent.withValues(alpha: .75)))),
                    onTap: () => player.playQueueItem(i),
                  ),
                );
              },
            ),
          )),
      ],
    );
  }

  Future<void> _showQualitySheet(PlayerManager player) async {
    final sources = AudioSources.instance;
    final quality = await showSoulGlassSheet<AudioQuality>(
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
    showSoulGlassSheet<void>(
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
                        : (playerManager.lossless.active ? playerManager.lossless.source : playerManager.streamSource) ?? song.displaySource,
                  ),
                  _StatRow('Codec', (playerManager.lossless.active ? playerManager.lossless.codec : playerManager.streamCodec) ?? 'Unavailable'),
                  _StatRow(
                    'Bitrate',
                    playerManager.lossless.active || playerManager.streamBitrate == null
                        ? 'Unavailable'
                        : '${(playerManager.streamBitrate! / 1000).round()} kbps',
                  ),
                  if ((playerManager.lossless.active ? playerManager.lossless.bitDepth : playerManager.streamBitDepth) case final depth?)
                    _StatRow('Bit depth', '$depth-bit'),
                  if ((playerManager.lossless.active ? playerManager.lossless.rate : playerManager.streamSampleRate) case final rate?)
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
        LyricsDisplayOptions.instance,
        LyricsMeaningService.instance,
        AppPreferences.instance,
        AppHaptics(),
      ]),
      builder: (context, _) {
        final song = playerManager.currentSong;
        final currentLyrics = playerManager.lyrics;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !identical(playerManager.lyrics, currentLyrics)) return;
          LyricsMeaningService.instance.use(currentLyrics,
              LyricsDisplayOptions.instance.englishMeaning);
        });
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

        final deepTint = Color.lerp(colors.primary, const Color(0xFF0D0D10), 0.72)!;
        final bottomTint = Color.lerp(colors.secondary, Colors.black, 0.85)!;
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

  Widget _artistLink(BuildContext context, Song song, TextStyle style) {
    final label = Text(song.artist,
      maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: style);
    if (song.artist.trim().isEmpty) return label;
    return Tooltip(
      message: 'Open artist',
      child: Semantics(button: true, child: InkWell(
        onTap: () => CatalogScreen.forSong(context, song, artist: true),
        child: label,
      )),
    );
  }

  Widget _buildPlayerBody(
    BuildContext context,
    PlayerManager playerManager,
    Song song,
    Color accent,
  ) {
    final isPlaying = playerManager.isPlaying;
    final queueVisible = _showLyrics && _queueMode;
    final queueAccent = queueControlAccent(accent);
    final controlAccent = queueVisible ? queueAccent : accent;
    final edgeToEdgeCover = AppPreferences.instance.fullScreenCoverArt;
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
    final tall = MediaQuery.sizeOf(context).height >= 660;
    final upgrade = playerManager.lossless;
    final qualityText = upgrade.active
        ? 'Lossless · ${describePlaybackFormat(codec: upgrade.codec, bitDepth: upgrade.bitDepth, sampleRate: upgrade.rate)}'
        : describeMeasuredPlaybackFormat(
            codec: playerManager.streamCodec,
            bitrate: playerManager.streamBitrate,
            bitDepth: playerManager.streamBitDepth,
            sampleRate: playerManager.streamSampleRate,
          ) ?? (!playerManager.isBuffering && (song.isLocalDevice || song.isAsset)
            ? 'Local audio' : null);

    return Stack(
      children: [
        if (queueVisible)
          Positioned.fill(child: DecoratedBox(
            decoration: BoxDecoration(gradient: queueArtworkGradient(
              accent, playerManager.artworkColors.secondary,
            )),
          )),
        if (!widget.embedded && edgeToEdgeCover && !_showLyrics)
          Positioned(
            key: const ValueKey('edge_to_edge_player_cover'),
            left: 0, right: 0, top: 0,
            height: (MediaQuery.sizeOf(context).width * 1.16)
                .clamp(0.0, MediaQuery.sizeOf(context).height * .59).toDouble(),
            child: IgnorePointer(
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white, Colors.white, Colors.transparent],
                  stops: [0, .55, 1],
                ).createShader(bounds),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    PlayerCover(
                      artwork: playerManager.artwork,
                      song: song,
                      placeholder: const Center(child: Icon(Icons.music_note)),
                    ),
                    const DecoratedBox(decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter, end: Alignment.center,
                        colors: [Colors.black54, Colors.transparent],
                      ),
                    )),
                  ],
                ),
              ),
            ),
          ),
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
                          margin: const EdgeInsets.only(bottom: 5),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      Center(
                        child: _QueueHeading(
                          title: 'Playing from ${playerManager.queueTitle == 'Up next' ? song.displaySource : playerManager.queueTitle}',
                          active: isPlaying && !playerManager.isBuffering,
                          onTap: () {
                            AppHaptics().tabTap();
                            _panel(true);
                          },
                        ),
                      ),
                      if (SoulmateConfigScope.maybeControllerOf(context)?.connected == true)
                        const Padding(
                          padding: EdgeInsets.only(top: 3),
                          child: SoulmateMiniBadge(key: ValueKey('soulmate-full-player-badge')),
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
                                ArtworkThumb(song: song, nowPlaying: true, size: 48, borderRadius: 10),
                                const SizedBox(width: 12),
                                Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        PlayerTitle(
                                          song.title,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        _artistLink(context, song, const TextStyle(
                                          color: Colors.white60, fontSize: 13,
                                        )),
                                      ],
                                    ),
                                ),
                                SweetHeartButton(
                                  key: ValueKey(('like', song.id)),
                                  liquid: true,
                                  risingHearts: true,
                                  activeColor: accent,
                                  isFavorite: isFav,
                                  inactiveColor: Colors.white,
                                  onToggle: () {
                                    if (playerManager.isCurrentSong(song)) playerManager.toggleFavorite(song);
                                  },
                                ),
                                _more(playerManager, song),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Expanded(child: _queueMode ? _queue(playerManager, queueAccent, loopIcon) : _buildLyricsView(playerManager)),
                          if (!_queueMode && !song.isLiveRadio && !song.isAsset)
                            LyricsCredit(playerManager.lyrics, showStyle: true),
                          if (!_queueMode && !song.isLiveRadio && !song.isAsset &&
                              LyricsDisplayOptions.instance.englishMeaning)
                            _meaningStatus(playerManager.lyrics),
                        ] else ...[
                          Expanded(
                            child: edgeToEdgeCover
                                ? const SizedBox.shrink()
                                : LayoutBuilder(builder: (context, constraints) {
                                    // Leave room for the scale effect without
                                    // covering the heading or player controls.
                                    final size = constraints.biggest.shortestSide
                                        .clamp(0.0, 290.0).toDouble() * .89;
                                    if (size < 24) return const SizedBox.shrink();
                                    final reduce = MediaQuery.disableAnimationsOf(context) ||
                                        !AppHaptics().fluidMotion;
                                    return Center(
                                      child: SquareCoverMotion(
                                        key: ValueKey(('square_player_cover', song.id)),
                                        playing: isPlaying && !playerManager.isBuffering,
                                        reduceMotion: reduce,
                                        accent: accent,
                                        child: ArtworkThumb(
                                          key: const ValueKey('square_player_cover_art'),
                                          song: song, nowPlaying: true,
                                          size: size, borderRadius: 24, iconSize: size * .32,
                                        ),
                                      ),
                                    );
                                  }),
                          ),
                          AnimatedSwitcher(
                            duration: AppHaptics().uiDuration,
                            switchInCurve: Curves.easeOutExpo,
                            switchOutCurve: Curves.easeIn,
                            child: Row(
                              key: ValueKey(song.id),
                              children: [
                                Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        PlayerTitle(
                                          song.title,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 23,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.4,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        _artistLink(context, song, TextStyle(
                                          color: Colors.white.withValues(alpha: 0.72),
                                          fontSize: 15.5,
                                        )),
                                      ],
                                    ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.14),
                                    shape: BoxShape.circle,
                                  ),
                                  child: SweetHeartButton(
                                  key: ValueKey(('like', song.id)),
                                  liquid: true,
                                  risingHearts: true,
                                  activeColor: accent,
                                    isFavorite: isFav,
                                    inactiveColor: Colors.white,
                                    size: 24,
                                    onToggle: () {
                                    if (playerManager.isCurrentSong(song)) playerManager.toggleFavorite(song);
                                  },
                                  ),
                                ),
                                _more(playerManager, song),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (!_showLyrics && playerManager.lyrics.isSynced)
                  ValueListenableBuilder<Duration>(
                    valueListenable: playerManager.positionListenable,
                    builder: (_, position, __) {
                      final lyrics = playerManager.lyrics;
                      final index = LyricsService.activeLineIndex(lyrics.syncedLines, position);
                      final options = LyricsDisplayOptions.instance;
                      return InlineLyricPreview(
                        key: ObjectKey(song),
                        lyrics: playerManager.lyrics,
                        position: position,
                        hinglish: AppPreferences.instance.hinglishLyrics,
                        fontScale: options.fontScale,
                        englishMeaning: options.englishMeaning && index >= 0
                            ? LyricsMeaningService.instance.meaningFor(lyrics, lyrics.syncedLines[index].text)
                            : null,
                        waveActive: isPlaying && !playerManager.isBuffering,
                        onTap: () => _panel(false),
                      );
                    },
                  ),
                if (!song.isLiveRadio && (!widget.embedded || TickerMode.of(context)))
                  ValueListenableBuilder<Duration>(
                    valueListenable: playerManager.positionListenable,
                    builder: (context, _, __) {
                      final connected = SoulmateConfigScope.maybeControllerOf(context)?.connected == true;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted && playerManager.isCurrentSong(song)) {
                          playerManager.checkLosslessOffer(song, roomConnected: connected);
                        }
                      });
                      return ListenableBuilder(
                        listenable: Listenable.merge([
                          playerManager.manualQuality.changes, _upgradeFeedback,
                        ]),
                        builder: (context, _) {
                          final message = _upgradeFeedback.message;
                          if (connected ||
                              AudioSources.instance.streamQuality != AudioQuality.high ||
                              (!upgrade.available && message == null) ||
                              !playerManager.isCurrentSong(song)) {
                            return const SizedBox.shrink();
                          }
                          final quality = playerManager.manualQuality;
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton.icon(
                                key: const ValueKey('verified_lossless_upgrade'),
                                onPressed: quality.busy || _upgradeFeedback.pending ||
                                    quality.activeLabel != null
                                    ? null
                                    : () => _requestUpgrade(playerManager, song, _upgradeFeedback),
                                icon: const Icon(Icons.high_quality_outlined, size: 16),
                                label: const Text('Upgrade quality', style: TextStyle(fontSize: 12)),
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                ),
                              ),
                              if (message != null)
                                LosslessUpgradeNotice(message),
                            ],
                          );
                        },
                      );
                    },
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
                  ListenableBuilder(
                    listenable: Listenable.merge([
                      playerManager.positionListenable, playerManager.bufferedListenable, _scrub,
                    ]),
                    builder: (context, _) {
                      final preview = _scrub.value;
                      final position = preview != null && identical(preview.song, song)
                          ? preview.at : playerManager.positionListenable.value;
                      return Column(children: [
                        TrackSlider(
                          readPulse: () => playerManager.beatWaveLevel,
                          key: ObjectKey(song),
                          position: position.inMilliseconds.toDouble().clamp(0.0, maxSliderValue),
                          maximum: maxSliderValue,
                          buffered: playerManager.bufferedListenable.value.inMilliseconds.toDouble(),
                          onScrub: (ms) => _preview(song, ms),
                          playing: isPlaying,
                          enabled: duration > Duration.zero && !playerManager.isLoadingTrack,
                          accentColor: controlAccent,
                          onSeek: (value) => _seek(playerManager, song, value),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: DefaultTextStyle(
                            style: TextStyle(color: queueVisible ? queueAccent : Colors.white60,
                                fontSize: 12, fontWeight: FontWeight.w600),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(_formatDuration(position)),
                                Flexible(child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                  child: Stack(
                                    alignment: AlignmentDirectional.centerStart,
                                    children: [
                                      const ExcludeSemantics(
                                        child: Text(' ', maxLines: 1,
                                          style: TextStyle(fontSize: 11)),
                                      ),
                                      if (qualityText != null)
                                        Transform.translate(
                                          offset: const Offset(0, -3),
                                          child: PlayerStatusText(
                                            qualityText,
                                            key: ObjectKey(song),
                                            maxLines: 1,
                                            waveActive: isPlaying && !playerManager.isBuffering,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(color: Colors.white, fontSize: 10),
                                          ),
                                        ),
                                    ],
                                  ),
                                )),
                                Text('-${_formatDuration(duration > position ? duration - position : Duration.zero)}'),
                              ],
                            ),
                          ),
                        ),
                      ]);
                    },
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    if (!queueVisible) IconButton(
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
                      size: queueVisible ? 58 : 42,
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
                      iconSize: queueVisible ? 64 : 56,
                      icon: SizedBox.square(
                        dimension: queueVisible ? 64 : 56,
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
                      size: queueVisible ? 58 : 42,
                      color: queueVisible && !playerManager.canSkipToNext
                          ? queueAccent.withValues(alpha: .38) : Colors.white,
                      tooltip: 'Next',
                      onPressed: !queueVisible || playerManager.canSkipToNext
                          ? playerManager.playNext : null,
                    ),
                    if (!queueVisible) IconButton(
                      icon: Icon(loopIcon, color: loopColor, size: 24),
                      tooltip: 'Loop: ${loopMode.name}',
                      onPressed: () {
                        AppHaptics().tabTap();
                        playerManager.cycleLoopMode();
                      },
                    ),
                  ],
                ),
                OutputControls(
                  accentOverride: queueVisible ? queueAccent : null,
                  onPipeline: () => _showTrackInfo(context, playerManager, song),
                  leading: tall ? IconButton(
                    tooltip: 'Lyrics',
                    isSelected: _showLyrics && !_queueMode,
                    selectedIcon: const Icon(Icons.chat_bubble_rounded),
                    icon: const Icon(Icons.chat_bubble_outline_rounded),
                    onPressed: () => _panel(false),
                  ) : null,
                  trailing: tall ? IconButton(
                    tooltip: 'Queue',
                    isSelected: _showLyrics && _queueMode,
                    selectedIcon: Icon(Icons.queue_music_rounded, color: queueAccent),
                    icon: const Icon(Icons.queue_music_rounded, color: Colors.white70),
                    onPressed: () => _panel(true),
                  ) : null,
                ),
                if (!tall) ...[
                const SizedBox(height: 4),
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
                          active: _showLyrics && !_queueMode,
                          accent: Colors.white,
                          onTap: () {
                            AppHaptics().tabTap();
                            _panel(false);
                          },
                        ),
                        _UtilityButton(
                          icon: Icons.queue_music_rounded, label: 'Queue',
                          active: _queueMode && _showLyrics, accent: Colors.white,
                          onTap: () => _panel(true),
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
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _meaningStatus(LyricsResult lyrics) {
    final service = LyricsMeaningService.instance;
    final status = service.statusFor(lyrics);
    if (status == LyricsMeaningStatus.loading) {
      return const Text('Preparing English meaning…', style: TextStyle(color: Colors.white70, fontSize: 12));
    }
    if (status == LyricsMeaningStatus.unavailable && service.supported) {
      return TextButton(onPressed: () => service.retry(lyrics), child: const Text('English meaning unavailable • Retry'));
    }
    return const SizedBox.shrink();
  }

  Widget _buildLyricsView(PlayerManager playerManager) {
    final options = LyricsDisplayOptions.instance;
    final meanings = LyricsMeaningService.instance;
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Lyrics unavailable',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 15),
            ),
            if (playerManager.canRetryCurrentLyrics)
              TextButton(
                onPressed: playerManager.retryCurrentLyrics,
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                child: const Text('Retry lyrics'),
              ),
          ],
        ),
      );
    }

    if (lyrics.isSynced) {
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
            child: ValueListenableBuilder<Duration>(
              valueListenable: playerManager.positionListenable,
              builder: (context, position, _) {
                final activeIndex = LyricsService.activeLineIndex(lyrics.syncedLines, position);
                final reduced = MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;
                _syncLyricsScroll(activeIndex, appearance, lyrics, reduced);
                final stacked = appearance == LyricsStyle.stacked;
                final spotlight = appearance == LyricsStyle.spotlight;
                final underline = appearance == LyricsStyle.underline;
                final immersive = appearance == LyricsStyle.bitChord;
                final flow = appearance == LyricsStyle.flow || immersive;
                final karaoke = appearance == LyricsStyle.karaoke;
                final minimal = appearance == LyricsStyle.minimal;
                final kinetic = appearance == LyricsStyle.kinetic;
                final cinematic = appearance == LyricsStyle.cinematicFlow;
                final motion = kinetic || cinematic;
                final accent = playerManager.artworkColors.primary;
                final duration = reduced ? Duration.zero : const Duration(milliseconds: 220);

                Widget row(int index) {
                  final source = lyrics.syncedLines[index];
                  final line = AppPreferences.instance.hinglishLyrics
                      ? HinglishLyrics.line(source) : source;
                  final active = index == activeIndex;
                  final distance = (index - activeIndex).abs();
                  final highlight = appearance == LyricsStyle.focus || karaoke
                      ? Color.lerp(accent, Colors.white, karaoke ? .48 : .65)!
                      : Colors.white;
                  final fade = immersive ? (distance == 1 ? .48 : .28)
                      : spotlight ? (distance == 1 ? .46 : distance == 2 ? .29 : .20)
                      : cinematic ? (distance == 1 ? .50 : .27)
                      : kinetic ? .40 : flow ? .38 : .52;
                  final size = switch (appearance) {
                    LyricsStyle.bitChord || LyricsStyle.flow => active ? 34.0 : 29.0,
                    LyricsStyle.kinetic => active ? 32.0 : 23.0,
                    LyricsStyle.cinematicFlow => active ? 32.0 : 25.0,
                    LyricsStyle.karaoke => active ? 31.0 : 23.0,
                    LyricsStyle.minimal => active ? 20.0 : 17.0,
                    LyricsStyle.stacked => active ? 24.0 : 18.0,
                    LyricsStyle.spotlight => active ? 30.0 : 22.0,
                    _ => active ? 28.0 : 22.0,
                  };
                  final meaning = options.englishMeaning
                      ? meanings.meaningFor(lyrics, source.text) : null;
                  Widget withMeaning(Widget text) => meaning == null ? text : Column(
                    crossAxisAlignment: karaoke ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                    children: [
                      text,
                      Text(meaning, style: TextStyle(fontSize: 14 * options.fontScale,
                          color: Colors.white70, fontWeight: FontWeight.w400)),
                      const LyricsMeaningAttribution(),
                    ],
                  );
                  return GestureDetector(
                    key: active && !stacked ? _activeLyricKey : ValueKey(index),
                    onTap: () => playerManager.seek(line.timestamp),
                    child: AnimatedContainer(
                      duration: duration,
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(
                        vertical: minimal || stacked ? 5 : (flow || karaoke ? 11 : 8),
                        horizontal: 10,
                      ),
                      decoration: BoxDecoration(
                        color: active && !minimal && !karaoke && !spotlight && !underline && !stacked && !immersive && !motion
                            ? Color.lerp(accent, Colors.white, .38)!.withValues(alpha: .24)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: AnimatedDefaultTextStyle(
                        duration: duration,
                        style: TextStyle(
                          color: active ? highlight : Colors.white.withValues(alpha: fade),
                          fontSize: size * options.fontScale,
                          fontWeight: minimal
                              ? (active ? FontWeight.w600 : FontWeight.w400)
                              : (active || flow ? FontWeight.bold : FontWeight.w500),
                          height: stacked ? 1.2 : 1.35,
                        ),
                        child: withMeaning(active && motion
                            ? MotionLyricText(
                                line: line,
                                position: position,
                                mode: kinetic ? LyricMotionMode.kinetic : LyricMotionMode.cinematicFlow,
                                accent: accent,
                                reduceMotion: reduced,
                                playing: playerManager.isPlaying && !playerManager.isBuffering,
                                playbackSpeed: playerManager.playbackSpeed,
                              )
                            : active && !spotlight
                            ? TimedLyricText(
                                line: line,
                                position: position,
                                align: karaoke ? TextAlign.center : null,
                                underline: underline ? Color.lerp(accent, Colors.white, .36) : null,
                                reduceMotion: reduced,
                                progressive: immersive,
                              )
                            : immersive
                                ? ImageFiltered(
                                    imageFilter: ImageFilter.blur(
                                      sigmaX: distance == 1 ? .9 : 1.7,
                                      sigmaY: distance == 1 ? .9 : 1.7,
                                    ),
                                    child: Text(line.text),
                                  )
                                : Text(line.text, textAlign: karaoke ? TextAlign.center : null)),
                      ),
                    ),
                  );
                }

                if (stacked) {
                  final first = activeIndex < 0 ? 0 : activeIndex;
                  return Center(
                    child: SingleChildScrollView(
                      key: ValueKey(('stacked', first)),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        row(first),
                        if (first + 1 < lyrics.syncedLines.length) row(first + 1),
                      ]),
                    ),
                  );
                }
                return ListView.builder(
                  controller: _lyricsScrollController,
                  itemCount: lyrics.syncedLines.length,
                  itemBuilder: (_, index) => row(index),
                );
              },
            ),
          ),
        ),
      );
    }

    if (options.englishMeaning && meanings.statusFor(lyrics) == LyricsMeaningStatus.ready) {
      return SingleChildScrollView(
        key: const ValueKey('lyrics_plain'),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in lyrics.plainLyrics.split('\n')) ...[
              Text(AppPreferences.instance.hinglishLyrics ? HinglishLyrics.text(line) : line,
                  style: TextStyle(color: Colors.white, fontSize: 16 * options.fontScale)),
              if (meanings.meaningFor(lyrics, line) case final String meaning) ...[
                Text(meaning, style: TextStyle(color: Colors.white70, fontSize: 13 * options.fontScale)),
                const LyricsMeaningAttribution(),
              ],
            ],
          ],
        ),
      );
    }
    return SingleChildScrollView(
      key: const ValueKey('lyrics_plain'),
      padding: const EdgeInsets.all(16),
      child: Text(
        AppPreferences.instance.hinglishLyrics
            ? HinglishLyrics.text(lyrics.plainLyrics) : lyrics.plainLyrics,
        textAlign: appearance == LyricsStyle.karaoke ? TextAlign.center : null,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.85),
          fontSize: (switch (appearance) {
            LyricsStyle.bitChord || LyricsStyle.flow || LyricsStyle.karaoke => 23.0,
            LyricsStyle.minimal => 15.0,
            _ => 16.0,
          }) * options.fontScale,
          fontWeight: appearance == LyricsStyle.bitChord ? FontWeight.w700 : null,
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

class _QueueHeading extends StatelessWidget {
  const _QueueHeading({required this.title, required this.active, required this.onTap});

  final String title;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: Colors.white60,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    child: Semantics(
      hint: 'Open queue',
      child: PlayerTextWave(
        active: active,
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
        ),
      ),
    ),
  );
}
