import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/song.dart';
import '../models/playback_origin.dart';
import '../services/app_haptics.dart';
import '../services/analytics_events.dart';
import '../services/analytics_runtime.dart';
import '../services/home_recommendations.dart';
import '../services/recommendation_filter.dart';
import '../services/weather_discovery.dart';
import 'design_effects.dart';
import 'samsung_weather_canvas.dart';

class HomeRecommendations extends StatefulWidget {
  const HomeRecommendations({
    super.key,
    required this.picks,
    required this.refreshCount,
    required this.loadMood,
    required this.onPlay,
    required this.onMore,
    this.onMoreAnchored,
    this.unfamiliar = const {},
    this.program,
    this.loadWeather,
    this.onApplyPending,
    this.onDismissPending,
  });

  final List<Song> picks;
  final Set<String> unfamiliar;
  final WeatherProgram? program;
  final Future<List<Song>> Function(WeatherSound)? loadWeather;
  final int refreshCount;
  final Future<List<Song>> Function(HomeMood) loadMood;
  final void Function(Song, List<Song>, String, PlaybackOrigin) onPlay;
  final ValueChanged<Song> onMore;
  final void Function(Song, BuildContext)? onMoreAnchored;
  final VoidCallback? onApplyPending;
  final VoidCallback? onDismissPending;

  @override
  State<HomeRecommendations> createState() => HomeRecommendationsState();
}

class HomeRecommendationsState extends State<HomeRecommendations> {
  final _cache = <HomeMood, Future<List<Song>>>{};
  HomeMood _mood = HomeMood.picks;
  bool _newArtists = false;
  bool _contrast = false;
  final _weatherCache = <WeatherSound, Future<List<Song>>>{};
  WeatherSound? get _sound => _contrast ? widget.program?.contrast : widget.program?.match;

  Future<List<Song>> _load(HomeMood mood) {
    final sound = _sound;
    final loader = widget.loadWeather;
    if (mood != HomeMood.weather || sound == null || loader == null) {
      return widget.loadMood(mood);
    }
    return _weatherCache.putIfAbsent(sound, () => loader(sound));
  }

  void _switchSound() {
    setState(() {
      _contrast = !_contrast;
      _cache[HomeMood.weather] = _load(HomeMood.weather);
    });
  }

  final _strip = GlobalKey();
  final _chipKeys = {for (final mood in HomeMood.values) mood: GlobalKey()};
  Rect? _pill;
  List<Rect> _backgrounds = const [];

  bool get _reduced => MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;

  Rect? _measure(HomeMood mood) {
    final strip = _strip.currentContext?.findRenderObject();
    final chip = _chipKeys[mood]?.currentContext?.findRenderObject();
    if (chip is! RenderBox || strip is! RenderBox || !chip.hasSize) return null;
    final bounds = chip.localToGlobal(Offset.zero, ancestor: strip) & chip.size;
    return Rect.fromCenter(
      center: bounds.center, width: bounds.width, height: math.max(32.0, bounds.height - 8));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.textScalerOf(context);
    Directionality.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final rect = _measure(_mood);
      final backgrounds = HomeMood.values.map(_measure).whereType<Rect>().toList();
      setState(() {
        _pill = rect;
        _backgrounds = backgrounds;
      });
    });
  }

  void _reveal() {
    final chip = _chipKeys[_mood]?.currentContext;
    if (chip == null) return;
    final scroll = Scrollable.of(chip, axis: Axis.horizontal);
    final tile = chip.findRenderObject();
    final viewport = scroll.context.findRenderObject();
    // A driven scroll ignores taps for its duration. A fully visible chip
    // only needs the selection animation, even on a rapid second tap.
    if (tile is! RenderBox || !tile.hasSize) return;
    if (viewport is RenderBox && viewport.hasSize) {
      final x = tile.localToGlobal(Offset.zero, ancestor: viewport).dx;
      if (x >= 0 && x + tile.size.width <= viewport.size.width) return;
    }
    scroll.position.ensureVisible(tile, alignment: .5,
      duration: _reduced ? Duration.zero : const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic);
  }

  void returnToMood(HomeMood mood) {
    if (_mood != mood) _select(mood, fromMenu: true);
    _reveal();
    Scrollable.ensureVisible(context, alignment: .05,
        duration: _reduced ? Duration.zero : const Duration(milliseconds: 250));
  }

  @override
  void didUpdateWidget(HomeRecommendations oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.program != oldWidget.program) _contrast = false;
    if (oldWidget.refreshCount != widget.refreshCount) {
      _cache.clear();
      _weatherCache.clear();
      _newArtists = false;
      if (_mood != HomeMood.picks) _cache[_mood] = _load(_mood);
    } else if (widget.program != oldWidget.program) {
      _cache.remove(HomeMood.weather);
      if (_mood == HomeMood.weather) _cache[_mood] = _load(_mood);
    }
  }

  void _select(HomeMood mood, {bool fromMenu = false}) {
    if (!fromMenu) AppHaptics().tabTap();
    setState(() {
      _mood = mood == _mood ? HomeMood.picks : mood;
      AnalyticsRuntime.instance.feature(_mood == HomeMood.picks ? AnalyticsFeature.quickPicks : AnalyticsFeature.recommendations, AnalyticsAction.open);
      _pill = _measure(_mood);
      if (_mood != HomeMood.picks) {
        _cache.putIfAbsent(_mood, () => _load(_mood));
      }
    });
    if (!fromMenu) _reveal();
  }

  Widget _chip(HomeMood mood) {
    final selected = mood == _mood;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        key: _chipKeys[mood],
        label: Text(mood.label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => _select(mood),
        labelStyle: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        side: const BorderSide(color: Colors.white12),
        backgroundColor: const Color(0xFF191921),
        selectedColor: _pill == null ? const Color(0xff51515e) : Colors.transparent,
        color: _pill == null ? null : const WidgetStatePropertyAll(Colors.transparent),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final program = widget.program;
    final fresh = widget.picks.where((s) => widget.unfamiliar.contains(s.id)).toList();
    final canExplore = fresh.isNotEmpty && fresh.length < widget.picks.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Stack(key: _strip, children: [
              for (final rect in _backgrounds)
                Positioned.fromRect(rect: rect, child: IgnorePointer(child: DecoratedBox(
                  decoration: BoxDecoration(color: const Color(0xFF191921),
                    borderRadius: BorderRadius.circular(14)),
                ))),
              if (_pill case final target?)
                AnimatedPositioned.fromRect(
                  key: ValueKey(_reduced ? _mood.name : 'glide'),
                  rect: target,
                  duration: _reduced ? Duration.zero : const Duration(milliseconds: 235),
                  curve: Curves.easeOutCubic,
                  child: IgnorePointer(child: DecoratedBox(
                    key: const ValueKey('quick_picks_indicator'),
                    decoration: BoxDecoration(color: const Color(0xff51515e),
                      border: Border.all(color: Colors.white60, width: 1.4),
                      borderRadius: BorderRadius.circular(14)),
                  )),
                ),
              Row(children: HomeMood.values.map(_chip).toList()),
            ]),
          ),
          const SizedBox(height: 12),
          if (_mood == HomeMood.picks && widget.onApplyPending != null)
            Wrap(
              key: const ValueKey('quick_picks_pending_refresh'),
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: widget.onApplyPending,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Refresh picks'),
                ),
                if (widget.onDismissPending != null)
                  IconButton(
                    onPressed: widget.onDismissPending,
                    tooltip: 'Dismiss new recommendations',
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
              ],
            ),
          if (_mood == HomeMood.weather && program != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Row(children: [
                const Icon(Icons.graphic_eq_rounded, size: 20, color: Color(0xffa2e3dd)),
                const SizedBox(width: 8),
                Expanded(child: Text('${program.scene} · ${_sound!.label}',
                    style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.white))),
                TextButton.icon(
                  key: const ValueKey('change_weather_music'),
                  onPressed: _switchSound,
                  icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                  label: Text(_contrast ? 'Match sky' :
                      program.contrast.energy > 0 ? 'Lift it' : 'Slow down'),
                ),
              ]),
            ),
          if (_mood == HomeMood.picks)
            _results(_newArtists && canExplore ? fresh : widget.picks,
                explore: canExplore)
          else
            FutureBuilder<List<Song>>(
              key: ValueKey((_mood, widget.refreshCount)),
              future: _cache[_mood],
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return ShimmerSkeleton(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: GridView.builder(
                        primary: false,
                        padding: EdgeInsets.zero,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: _grid,
                        itemCount: 9,
                        itemBuilder: (_, __) => const SkeletonBox(height: 100),
                      ),
                    ),
                  );
                }
                final tracks = snapshot.data;
                if (tracks != null && tracks.isNotEmpty) return _results(tracks);
                return Column(
                  children: [
                    Text('Couldn’t load ${_mood.label} songs.'),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: () => _select(HomeMood.picks),
                          child: const Text('Back to picks'),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            if (_mood == HomeMood.weather) _weatherCache.remove(_sound);
                            _cache[_mood] = _load(_mood);
                          }),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _results(List<Song> tracks, {bool explore = false}) {
    tracks = tracks.where(RecommendationFilter.allowsAutomaticSong).toList();
    if (tracks.isEmpty) return const SizedBox.shrink();
    final covers = tracks.take(tracks.length >= 18 ? 18 : 9).toList();
    final mix = tracks.skip(covers.length).toList();
    final isQuickPicks = _mood == HomeMood.picks;
    final name = _mood == HomeMood.weather && _sound != null
        ? _sound!.label
        : explore && _newArtists ? 'New artists' : _mood.label;
    final title = isQuickPicks ? 'Song mixes' : '$name mix';
    final coverOrigin = PlaybackOrigin(OriginType.quickPicks, _mood.name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (covers.length > 1 || explore)
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (covers.length > 1)
                TextButton.icon(
                  key: ValueKey(isQuickPicks ? 'quick_picks_play_all' : 'mood_picks_play_all'),
                  onPressed: () => widget.onPlay(covers.first, covers, name, coverOrigin),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Play all'),
                ),
              if (explore)
                PopupMenuButton<bool>(
                  key: const ValueKey('quick_picks_discovery_menu'),
                  tooltip: _newArtists
                      ? 'Quick Picks options · New artists selected'
                      : 'Quick Picks options',
                  icon: Icon(
                    _newArtists
                        ? Icons.explore_rounded
                        : Icons.more_horiz_rounded,
                  ),
                  onSelected: (enabled) =>
                      setState(() => _newArtists = enabled),
                  itemBuilder: (context) => [
                    CheckedPopupMenuItem<bool>(
                      value: false,
                      checked: !_newArtists,
                      child: const Text('Quick Picks'),
                    ),
                    CheckedPopupMenuItem<bool>(
                      value: true,
                      checked: _newArtists,
                      child: const Text('New artists'),
                    ),
                  ],
                ),
            ],
          ),
        _CoverPages(
          key: ValueKey((_mood, widget.refreshCount, covers.length, _newArtists, _contrast)),
          covers: covers,
          // A Quick Picks tile selects only the song. AutoPlay, not the
          // unrelated discovery shelf, supplies its automatic continuation.
          onTap: (song) => widget.onPlay(song,
              [song], name, coverOrigin),
          onMore: widget.onMore,
        ),
        if (mix.isNotEmpty) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Song mixes',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800, letterSpacing: -0.4, color: Colors.white,
                  ),
                ),
              ),
              OutlinedButton(
                onPressed: () => widget.onPlay(mix.first, mix, title,
                    PlaybackOrigin(OriginType.mix, mix.first.id)),
                child: const Text('Play all'),
              ),
            ],
          ),
          _MixRows(
            key: ValueKey((_mood, widget.refreshCount, mix.length)),
            tracks: mix,
            // Tapping one recommendation starts a radio seed. Only Play all
            // explicitly queues this whole discovery shelf.
            onTap: (song) => widget.onPlay(song, [song], title,
                PlaybackOrigin(OriginType.mix, song.id)),
            onMore: widget.onMore,
            onMoreAnchored: widget.onMoreAnchored,
          ),
        ],
      ],
    );
  }
}

const _gap = 6.0;
const _grid = SliverGridDelegateWithFixedCrossAxisCount(
  crossAxisCount: 3,
  crossAxisSpacing: _gap,
  mainAxisSpacing: _gap,
);

class _CoverPages extends StatefulWidget {
  const _CoverPages({
    super.key,
    required this.covers,
    required this.onTap,
    required this.onMore,
  });

  final List<Song> covers;
  final ValueChanged<Song> onTap;
  final ValueChanged<Song> onMore;

  @override
  State<_CoverPages> createState() => _CoverPagesState();
}

class _CoverPagesState extends State<_CoverPages> {
  final _controller = PageController(keepPage: false);
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = (widget.covers.length / 9).ceil();
    return LayoutBuilder(builder: (context, constraints) {
      final side = (constraints.maxWidth - 2 * _gap) / 3;
      final rows = math.min(3, (widget.covers.length / 3).ceil());
      return Column(
        children: [
          SizedBox(
            height: rows * side + (rows - 1) * _gap,
            child: PageView.builder(
              controller: _controller,
              itemCount: pages,
              onPageChanged: (page) => setState(() => _page = page),
              itemBuilder: (context, page) => GridView.builder(
                primary: false,
                padding: EdgeInsets.zero,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: _grid,
                itemCount: math.min(9, widget.covers.length - page * 9),
                itemBuilder: (context, index) {
                  final song = widget.covers[page * 9 + index];
                  return _cover(song, side);
                },
              ),
            ),
          ),
          if (pages > 1)
            Semantics(
              label: 'Page ${_page + 1} of $pages',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < pages; i++)
                    AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 10),
                      width: _page == i ? 16 : 7,
                      height: 7,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: _page == i ? Colors.white : Colors.white24,
                      ),
                    ),
                ],
              ),
            ),
        ],
      );
    });
  }

  Widget _cover(Song song, double side) {
    final videoId = song.youtubeVideoId;
    final standardCover = 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
    final fallback = song.isYouTubeMusic &&
            RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(videoId)
        ? (song.imageUrl == standardCover
            ? 'https://i.ytimg.com/vi/$videoId/mqdefault.jpg'
            : standardCover)
        : null;
    return Semantics(
      label: '${song.title}, ${song.artist}',
      button: true,
      onTap: () => widget.onTap(song),
      onLongPress: () => widget.onMore(song),
      excludeSemantics: true,
      child: WeatherSurfaceFrost(
        borderRadius: 14,
        strength: 0.7,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ProgressiveArtworkImage(
                url: song.imageUrl, fallbackUrl: fallback,
                // The tight square tile sizes the view; one decode bound
                // preserves the source ratio so BoxFit can crop, not stretch.
                height: side, fit: BoxFit.cover, seed: song.title,
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xA6000000)],
                    stops: [0.69, 1],
                  ),
                ),
              ),
              Positioned(
                left: 8,
                bottom: 8,
                right: 7,
                child: Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    height: 1.15,
                    letterSpacing: -0.15,
                    shadows: [Shadow(color: Colors.black87, blurRadius: 4)],
                  ),
                ),
              ),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () => widget.onTap(song),
                  onLongPress: () => widget.onMore(song),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MixRows extends StatelessWidget {
  const _MixRows({
    super.key,
    required this.tracks,
    required this.onTap,
    required this.onMore,
    this.onMoreAnchored,
  });

  final List<Song> tracks;
  final ValueChanged<Song> onTap;
  final ValueChanged<Song> onMore;
  final void Function(Song, BuildContext)? onMoreAnchored;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final height = math.max(72.0, scaler.scale(15) * 1.4 + scaler.scale(13) * 1.4 + 28);
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      return SizedBox(
        height: math.min(4, tracks.length) * height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: (tracks.length / 4).ceil(),
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (context, page) => SizedBox(
            width: tracks.length > 4 ? width * 0.93 : width,
            child: Column(
              children: [
                for (final song in tracks.skip(page * 4).take(4))
                  SizedBox(
                    height: height,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: () => onTap(song),
                      onLongPress: () => onMore(song),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: ProgressiveArtworkImage(
                          url: song.imageUrl, width: 52, height: 52, seed: song.title,
                        ),
                      ),
                      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                      subtitle: Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white60, fontSize: 13)),
                      trailing: Builder(builder: (anchor) => IconButton(
                        tooltip: 'More options for ${song.title}',
                        icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
                        onPressed: () => onMoreAnchored == null ? onMore(song) : onMoreAnchored!(song, anchor),
                      )),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    });
  }
}
