import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/app_haptics.dart';
import '../services/home_recommendations.dart';
import 'design_effects.dart';
import 'samsung_weather_canvas.dart';

class HomeRecommendations extends StatefulWidget {
  const HomeRecommendations({
    super.key,
    required this.picks,
    this.quickPicks = const [],
    required this.refreshCount,
    required this.scene,
    required this.onLocalSetup,
    required this.loadMood,
    required this.onRefresh,
    required this.onPlay,
    required this.onMore,
  });

  final List<Song> picks;
  final List<Song> quickPicks;
  final int refreshCount;
  final HomeScene scene;
  final VoidCallback onLocalSetup;
  final Future<List<Song>> Function(HomeMood) loadMood;
  final Future<void> Function() onRefresh;
  final void Function(Song, List<Song>, String) onPlay;
  final ValueChanged<Song> onMore;

  @override
  State<HomeRecommendations> createState() => _HomeRecommendationsState();
}

class _HomeRecommendationsState extends State<HomeRecommendations> {
  final _cache = <HomeMood, Future<List<Song>>>{};
  HomeMood _mood = HomeMood.forYou;
  Future<List<List<Song>>>? _blend;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(HomeRecommendations oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_mood == HomeMood.picks && widget.quickPicks.isEmpty &&
        !widget.scene.automatic) {
      _mood = HomeMood.forYou;
    }
    if (oldWidget.refreshCount != widget.refreshCount ||
        oldWidget.scene.dataSaver != widget.scene.dataSaver) {
      _cache.clear();
    } else if (oldWidget.scene != widget.scene) {
      _cache.removeWhere((key, _) =>
          oldWidget.scene.queryFor(key) != widget.scene.queryFor(key));
    } else {
      return;
    }
    _blend = null;
    _prepare();
  }

  Future<List<Song>> _load(HomeMood mood) => _cache.putIfAbsent(
    mood, () => widget.loadMood(mood).onError((_, __) => const <Song>[]),
  );

  void _prepare() {
    if (_mood == HomeMood.forYou) {
      final sources = widget.scene.sources;
      if (sources.isNotEmpty) _blend ??= Future.wait(sources.map(_load));
    } else if (widget.scene.queryFor(_mood) != null) {
      _load(_mood);
    }
  }

  void _select(HomeMood mood) {
    AppHaptics().tabTap();
    setState(() {
      _mood = mood == _mood ? HomeMood.forYou : mood;
      _prepare();
    });
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Widget _chip(HomeMood mood) {
    final selected = mood == _mood;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(mood.label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => _select(mood),
        labelStyle: TextStyle(
          color: selected ? Colors.black : Colors.white,
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        side: const BorderSide(color: Colors.white12),
        backgroundColor: const Color(0xFF191921),
        selectedColor: Colors.white,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final mood in HomeMood.values)
                      if (mood != HomeMood.picks || widget.scene.automatic ||
                          widget.quickPicks.isNotEmpty)
                        _chip(mood),
                  ]),
                ),
              ),
              IconButton(
                tooltip: 'New recommendations',
                onPressed: _refreshing ? null : _refresh,
                icon: _refreshing
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, color: Colors.white70),
              ),
            ],
          ),
          if (widget.scene.captionFor(_mood) case final caption?)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 2),
              child: Text(caption, style: const TextStyle(
                color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600,
              )),
            ),
          const SizedBox(height: 12),
          if (_mood == HomeMood.forYou && _blend != null)
            FutureBuilder<List<List<Song>>>(
              key: ValueKey(_blend),
              future: _blend,
              builder: (_, snapshot) => _results(
                blendHomePicks(widget.picks, snapshot.data ?? const []),
              ),
            )
          else if (_mood == HomeMood.picks && widget.quickPicks.isNotEmpty)
            _results(widget.quickPicks)
          else if (_mood == HomeMood.picks || _mood == HomeMood.forYou)
            _results(widget.picks)
          else if (widget.scene.queryFor(_mood) == null)
            _localSetup()
          else
            FutureBuilder<List<Song>>(
              key: ValueKey(_cache[_mood]),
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
                          onPressed: () => _select(HomeMood.forYou),
                          child: const Text('Back to picks'),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            _cache.remove(_mood);
                            _blend = null;
                            _prepare();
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

  Widget _localSetup() => Column(
    children: [
      const SizedBox(height: 8),
      Icon(_mood == HomeMood.location
          ? Icons.place_outlined : Icons.cloud_outlined, color: Colors.white70),
      const SizedBox(height: 10),
      Text(
        widget.scene.local
            ? 'Local conditions are unavailable right now.'
            : 'Enable weather and location in Soul recommendations for these picks.',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white70),
      ),
      Wrap(
        alignment: WrapAlignment.center,
        children: [
          TextButton(onPressed: () => _select(HomeMood.time),
              child: const Text('Use time instead')),
          TextButton(onPressed: widget.onLocalSetup,
              child: Text(widget.scene.local ? 'Retry' : 'Settings')),
        ],
      ),
    ],
  );

  Widget _results(List<Song> tracks) {
    if (tracks.isEmpty) return const SizedBox.shrink();
    final covers = tracks.take(tracks.length >= 18 ? 18 : 9).toList();
    final mix = tracks.skip(covers.length).toList();
    final title = _mood == HomeMood.picks ? 'Song mixes' : '${_mood.label} mix';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CoverPages(
          key: ValueKey((_mood, widget.refreshCount, covers.length)),
          covers: covers,
          onTap: (song) => widget.onPlay(song, covers, _mood.label),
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
                onPressed: () => widget.onPlay(mix.first, mix, title),
                child: const Text('Play all'),
              ),
            ],
          ),
          _MixRows(
            key: ValueKey((_mood, widget.refreshCount, mix.length)),
            tracks: mix,
            onTap: (song) => widget.onPlay(song, mix, title),
            onMore: widget.onMore,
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
                url: song.imageUrl, width: side, height: side, seed: song.title,
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black26, Color(0xED000000)],
                    stops: [0.42, 0.68, 1],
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
  });

  final List<Song> tracks;
  final ValueChanged<Song> onTap;
  final ValueChanged<Song> onMore;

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
                      trailing: IconButton(
                        tooltip: 'More options for ${song.title}',
                        icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
                        onPressed: () => onMore(song),
                      ),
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
