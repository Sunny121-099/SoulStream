import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/lake_sky.dart';
import '../models/lake_weather.dart';
import '../services/soul/ranking.dart';
import 'cloudy_night.dart';

typedef SoulArtwork = Widget Function(SoulPick track, double size);
typedef SoulPlay = void Function(SoulShelf shelf, SoulPick? selection);

/// The same view is used by the live tab, phone-size tests and render tool.
class SoulDiscoveryView extends StatefulWidget {
  const SoulDiscoveryView({
    super.key,
    required this.moment,
    required this.page,
    required this.loading,
    required this.reduced,
    required this.artwork,
    required this.menu,
    required this.play,
    required this.chat,
    required this.retry,
    this.locate,
    this.locationEnabled = false,
    this.locationBusy = false,
    this.locationError,
    this.locationLabel = 'Enable location',
    this.enabled = true,
  });
  final SoulMoment moment;
  final SoulPage page;
  final bool loading, reduced, enabled;
  final SoulArtwork artwork;
  final Widget Function(SoulPick) menu;
  final SoulPlay play;
  final VoidCallback chat, retry;
  final VoidCallback? locate;
  final bool locationEnabled, locationBusy;
  final String? locationError;
  final String locationLabel;

  @override
  State<SoulDiscoveryView> createState() => _SoulDiscoveryViewState();
}

class _SoulDiscoveryViewState extends State<SoulDiscoveryView> {
  bool expanded = false;
  static const dim = Color(0xffb4bac7);
  static const mist = Color(0xff9cceeb);
  static const peach = Color(0xffffc09e);
  static const mint = Color(0xffa5dfc8);
  SoulPage get page => widget.page;
  SoulMoment get moment => widget.moment;
  Duration get duration => widget.reduced ? Duration.zero : const Duration(milliseconds: 200);

  @override
  Widget build(BuildContext context) {
    final reduced = widget.reduced || MediaQuery.disableAnimationsOf(context);
    final mixRows = Column(
      children: [
        for (final p in page[SoulShelf.mix].take(expanded ? 10 : 3)) _row(SoulShelf.mix, p),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.max(
          constraints.maxWidth >= 410 ? 21.0 : 16.0,
          (constraints.maxWidth - 690) / 2,
        );
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        return ListView(
          key: const PageStorageKey('soul_discovery'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(side, 6, side, 176),
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Soul',
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.15,
                    color: Colors.white,
                  ),
                ),
                TextButton.icon(
                  onPressed: widget.chat,
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
                  label: const Text(
                    'Chat with Soul AI',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xffe3e7ef),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                  ),
                ),
              ],
            ),
            if (widget.locate != null) _locationControl(),
            const SizedBox(height: 11),
            _Hero(
              key: const Key('soul_section_mix'),
              moment: moment,
              page: page,
              enabled: widget.enabled,
              loading: widget.loading,
              reduced: reduced,
              onPlay: () => widget.play(SoulShelf.mix, null),
              retry: widget.retry,
            ),
            if (page.empty && widget.loading) const _Skeleton(),
            if (!widget.enabled || (page.empty && !widget.loading))
              Padding(
                padding: const EdgeInsets.only(top: 22),
                child: Text(
                  !widget.enabled
                      ? 'Soul recommendations are off. Turn them on in Settings to see your mixes.'
                      : page.cold
                      ? 'Play a song or choose favorite artists to shape a mix.'
                      : 'No matching tracks came through. Pull down to try again.',
                  style: const TextStyle(color: dim, height: 1.4),
                ),
              ),
            if (page[SoulShelf.mix].isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      page.cold ? 'Chart picks' : 'In this mix',
                      style: const TextStyle(
                        fontSize: 19,
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.35,
                      ),
                    ),
                  ),
                  if (page[SoulShelf.mix].length > 3)
                    TextButton(
                      onPressed: () => setState(() => expanded = !expanded),
                      style: TextButton.styleFrom(foregroundColor: dim),
                      child: Text(expanded ? 'Show less' : 'See all ${page[SoulShelf.mix].length}'),
                    ),
                  if (page[SoulShelf.mix].length <= 3) const SizedBox(height: 48),
                ],
              ),
              if (reduced)
                mixRows
              else
                AnimatedSize(duration: duration, alignment: Alignment.topCenter, child: mixRows),
            ],
            if (widget.enabled)
              for (final shelf in [SoulShelf.time, SoulShelf.location, SoulShelf.weather])
                _shelf(shelf, scale, constraints.maxWidth - 2 * side),
          ],
        );
      },
    );
  }

  Widget _locationControl() {
    final isLocation = widget.locationLabel == 'Enable location';
    final String description = isLocation
        ? 'Use your approximate location for local music, weather and air quality.'
        : 'Location-based Soul picks require this recommendation setting.';
    final action = widget.locationBusy ? null : widget.locate;
    if (widget.locationEnabled) {
      return Row(
        key: const Key('soul_location_refresh'),
        children: [
          const Icon(Icons.place_outlined, color: mint, size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              widget.locationError ??
                  (moment.city == null ? 'Location enabled' : moment.city!),
              style: const TextStyle(color: dim, fontSize: 12.8),
            ),
          ),
          IconButton(
            tooltip: 'Refresh location',
            onPressed: action,
            icon: widget.locationBusy
                ? const SizedBox.square(
                    dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh_rounded, color: mint),
          ),
        ],
      );
    }
    return Container(
      key: const Key('soul_location_permission_card'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: mint.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: mint.withValues(alpha: .25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.location_off_outlined, color: mint, size: 21),
          const SizedBox(height: 6),
          Text(
            isLocation ? 'Location is off' : 'Soul location is unavailable',
            style: const TextStyle(
              color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(widget.locationError ?? description,
              style: const TextStyle(color: dim, fontSize: 13, height: 1.35)),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: action,
            icon: widget.locationBusy
                ? const SizedBox.square(
                    dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.my_location_rounded, size: 18),
            label: Text(widget.locationLabel),
            style: FilledButton.styleFrom(
              backgroundColor: mint, foregroundColor: const Color(0xff101916)),
          ),
        ],
      ),
    );
  }

  Widget _art(SoulPick p, double size) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size < 80 ? 11 : 15),
      child: SizedBox.square(dimension: size, child: widget.artwork(p, size)),
    );
  }

  Widget _row(SoulShelf shelf, SoulPick p) {
    final v = p.item;
    return Row(
      key: ValueKey(v.videoId),
      children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => widget.play(shelf, p),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  _art(p, 58),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _line(v.title, 15.5, Colors.white, FontWeight.w600),
                        _line(v.channelTitle, 13, dim, FontWeight.w400),
                        if (p.why.isNotEmpty)
                          _line(
                            p.why,
                            11.8,
                            shelf == SoulShelf.weather ? mist : mint,
                            FontWeight.w400,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        widget.menu(p),
      ],
    );
  }

  Widget _line(String text, double size, Color color, FontWeight weight) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(fontSize: size, fontWeight: weight, height: 1.32, color: color),
  );

  Widget _shelf(SoulShelf shelf, double scale, double width) {
    final picks = page[shelf];
    final has = picks.isNotEmpty;
    final live = moment.weather != null;
    final (icon, label, heading, tint) = switch (shelf) {
      SoulShelf.time => (
        Icons.schedule_rounded,
        'TIME',
        'For your ${moment.period.toLowerCase()}',
        peach,
      ),
      SoulShelf.location => (
        Icons.place_outlined,
        'LOCATION',
        page.local
            ? 'Recorded in ${moment.city}'
            : has
            ? 'More from your listening'
            : 'Local music',
        mint,
      ),
      _ => (
        Icons.cloud_outlined,
        'WEATHER',
        live
            ? switch (moment.sky.conditions) {
                LakeConditions.rain => 'Rain on the lake',
                LakeConditions.thunder => 'Under storm clouds',
                LakeConditions.clear => 'Clear skies',
                LakeConditions.snow => 'Snowfall',
                LakeConditions.fog => 'Through the mist',
                LakeConditions.wind => 'In the breeze',
                LakeConditions.overcast => 'Cloud cover',
                _ => moment.weather!.conditionName,
              }
            : has
            ? 'More for this hour'
            : 'Weather picks',
        mist,
      ),
    };
    final hint = switch (shelf) {
      SoulShelf.location when !page.local =>
        moment.city == null
            ? (has ? 'Using your taste without a location.' : 'Location unavailable.')
            : (has
                  ? 'No local matches. Chosen from your music.'
                  : 'No verified local matches yet.'),
      SoulShelf.weather when !live => has ? 'Using the time of day.' : 'No current weather report.',
      _ => !has ? 'More listening will help shape these picks.' : '',
    };
    final tile = math.min(172.0, math.max(120.0, width * .385));
    final action = has
        ? IconButton(
            tooltip: 'Play $heading',
            onPressed: () => widget.play(shelf, null),
            icon: const Icon(Icons.play_arrow_rounded, color: Colors.white),
            style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: .10)),
          )
        : null;
    return Padding(
      key: Key('soul_section_${shelf.name}'),
      padding: EdgeInsets.only(top: has ? 25 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!has) const Divider(height: 12, color: Colors.white12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 15, color: tint),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            label,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: tint,
                              letterSpacing: 1.5,
                              fontSize: 10.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (has) ...[
                      const SizedBox(height: 5),
                      Text(
                        heading,
                        style: const TextStyle(
                          fontSize: 21.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          height: 1.16,
                          letterSpacing: -.55,
                        ),
                      ),
                    ],
                    if (hint.isNotEmpty && !widget.loading)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          hint,
                          style: const TextStyle(color: dim, fontSize: 12.8, height: 1.35),
                        ),
                      ),
                  ],
                ),
              ),
              if (action != null) action,
            ],
          ),
          if (has) const SizedBox(height: 13),
          if (has && (shelf == SoulShelf.weather || picks.length == 1))
            for (final p in picks) _row(shelf, p),
          if (picks.length > 1 && shelf != SoulShelf.weather)
            SizedBox(
              height: tile + 17 + 58 * math.max(1.0, scale),
              child: ListView.separated(
                key: PageStorageKey(shelf.name),
                primary: false,
                scrollDirection: Axis.horizontal,
                itemCount: picks.length,
                separatorBuilder: (_, __) => const SizedBox(width: 13),
                itemBuilder: (context, index) {
                  final p = picks[index];
                  return SizedBox(
                    width: tile,
                    child: InkWell(
                      onTap: () => widget.play(shelf, p),
                      borderRadius: BorderRadius.circular(15),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Stack(
                            children: [
                              _art(p, tile),
                              Positioned(
                                right: 0,
                                top: 0,
                                child: Material(
                                  color: Colors.transparent,
                                  child: DecoratedBox(
                                    decoration: const BoxDecoration(
                                      gradient: RadialGradient(
                                        colors: [Colors.black87, Colors.transparent],
                                        radius: .48,
                                      ),
                                    ),
                                    child: widget.menu(p),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 9),
                          _line(p.item.title, 14.2, Colors.white, FontWeight.w600),
                          _line(p.item.channelTitle, 12.8, dim, FontWeight.w400),
                          if (p.why.isNotEmpty) _line(p.why, 11.5, tint, FontWeight.w400),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    super.key,
    required this.page,
    required this.moment,
    required this.enabled,
    required this.loading,
    required this.onPlay,
    required this.retry,
    required this.reduced,
  });
  final SoulPage page;
  final SoulMoment moment;
  final bool enabled, loading, reduced;
  final VoidCallback onPlay, retry;

  @override
  Widget build(BuildContext context) {
    final anchor = page.anchor;
    final weather = moment.weather;
    final period = moment.period;
    final heading = !enabled
        ? 'Soul on pause'
        : anchor != null && anchor.runes.length <= 17
        ? '$period with\n$anchor'
        : page.cold
        ? 'Start your mix'
        : '$period rotation';
    final condition = switch (moment.sky.conditions) {
      LakeConditions.neutral => '',
      LakeConditions.rain => 'Rain',
      LakeConditions.clear => 'Clear',
      LakeConditions.overcast => 'Cloudy',
      LakeConditions.thunder => 'Thunder',
      _ => moment.sky.conditions.name,
    };
    final label = condition.isEmpty ? 'SOUL MIX' : 'SOUL MIX   ·   ${condition.toUpperCase()}';
    final sky = LakeSky.at(moment.clock, sunrise: weather?.sunrise, sunset: weather?.sunset);
    final playable = page[SoulShelf.mix].isNotEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(23),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: reduced ? Duration.zero : const Duration(milliseconds: 260),
              child: CloudyNightScene(
                key: ValueKey((moment.sky.conditions, sky.phase)),
                phase: const AlwaysStoppedAnimation(.23),
                topInset: 0,
                sky: sky,
                weather: moment.sky,
                haze: moment.sky.haze,
              ),
            ),
          ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xeb101520), Color(0xb3152031), Color(0x15101e29)],
                  stops: [0, .45, .8],
                ),
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, c) {
              final compact = c.maxWidth < 330;
              final inset = compact ? 16.0 : 21.0;
              return Padding(
                padding: EdgeInsets.fromLTRB(inset, 22, 10, 20),
                child: SizedBox(
                  width: c.maxWidth * .63,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.6,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.3,
                          color: Color(0xffcae8f7),
                        ),
                      ),
                      const SizedBox(height: 11),
                      Text(
                        heading,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compact
                              ? 25
                              : c.maxWidth >= 490
                              ? 36
                              : 29,
                          letterSpacing: -.85,
                          fontWeight: FontWeight.w800,
                          height: 1.09,
                          color: Colors.white,
                        ),
                      ),
                      if (enabled) const SizedBox(height: 21),
                      if (enabled)
                        FilledButton.icon(
                          key: const Key('soul_play_mix'),
                          onPressed: playable
                              ? onPlay
                              : loading
                              ? null
                              : retry,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 46),
                            padding: const EdgeInsets.symmetric(horizontal: 17),
                            disabledForegroundColor: Colors.white70,
                            disabledBackgroundColor: Colors.white12,
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xff111620),
                          ),
                          icon: Icon(
                            playable
                                ? Icons.play_arrow_rounded
                                : loading
                                ? Icons.graphic_eq_rounded
                                : Icons.refresh_rounded,
                            size: 23,
                          ),
                          label: Text(
                            playable
                                ? 'Play Mix'
                                : loading
                                ? 'Finding music'
                                : 'Try again',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();
  @override
  Widget build(BuildContext context) {
    Widget block(double w, double h) => Container(
      height: h,
      width: w,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: Colors.white.withValues(alpha: .075),
      ),
    );
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(top: 24),
        child: Column(
          children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Row(
                  children: [
                    block(58, 58),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [block(150, 13), const SizedBox(height: 10), block(85, 10)],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
