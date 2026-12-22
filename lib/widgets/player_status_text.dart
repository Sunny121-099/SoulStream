import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_haptics.dart';
import '../services/hinglish_lyrics.dart';
import '../services/lyrics_service.dart';

/// Use measured stream metadata, not the requested quality setting.
String describePlaybackFormat({
  String? codec,
  int? bitrate,
  int? bitDepth,
  int? sampleRate,
  bool isLocal = false,
}) => describeMeasuredPlaybackFormat(
      codec: codec,
      bitrate: bitrate,
      bitDepth: bitDepth,
      sampleRate: sampleRate,
    ) ?? (isLocal ? 'Local audio' : 'Audio format unavailable');

/// Null means no stream metadata was reported, not a playback error.
String? describeMeasuredPlaybackFormat({
  String? codec,
  int? bitrate,
  int? bitDepth,
  int? sampleRate,
}) {
  final raw = codec?.trim() ?? '';
  final lower = raw.toLowerCase();
  final format = switch (lower) {
    'opus' => 'Opus',
    'mp4a' || 'aac' => 'AAC',
    String s when s.startsWith('mp4a.40.') => 'AAC',
    '' => '',
    _ => raw.toUpperCase(),
  };
  final details = [
    if (format.isNotEmpty) format,
    if (bitDepth != null && bitDepth > 0) '$bitDepth-bit',
    if (sampleRate != null && sampleRate > 0)
      '${sampleRate % 1000 == 0 ? sampleRate ~/ 1000 : (sampleRate / 1000).toStringAsFixed(1)} kHz',
    if (bitrate != null && bitrate > 0) '${(bitrate / 1000).round()} kbps',
  ];
  return details.isEmpty ? null : details.join(' · ');
}

/// Fade between updates and use the same shimmer as the player heading.
class PlayerStatusText extends StatelessWidget {
  const PlayerStatusText(
    this.text, {
    super.key,
    required this.style,
    this.waveActive = false,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle style;
  final bool waveActive;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    final child = Text(text, key: ValueKey(text), style: style,
        maxLines: maxLines, overflow: overflow);
    if (MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion) {
      return child;
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 400),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          for (final item in previous)
            Positioned.fill(child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ExcludeSemantics(child: item),
            )),
          if (current != null) current,
        ],
      ),
      transitionBuilder: (item, animation) => FadeTransition(
        opacity: animation,
        child: AnimatedBuilder(
          animation: animation,
          child: item,
          builder: (_, child) {
            final progress = animation.value;
            final lift = 3 * math.sin(progress * 2 * math.pi) * (1 - progress);
            return Transform.translate(offset: Offset(0, lift), child: child);
          },
        ),
      ),
      child: PlayerTextWave(
        key: ValueKey(text),
        active: waveActive,
        child: child,
      ),
    );
  }
}

/// Compact player preview. Sources that require a link wherever their data
/// appears are displayed only in the expanded lyrics tab with their credit.
class InlineLyricPreview extends StatelessWidget {
  const InlineLyricPreview({
    super.key,
    required this.lyrics,
    required this.position,
    required this.hinglish,
    required this.onTap,
  });

  final LyricsResult lyrics;
  final Duration position;
  final bool hinglish;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final lines = lyrics.syncedLines;
    final i = lyrics.needsCredit
        ? -1
        : LyricsService.activeLineIndex(lines, position);
    final source = i < 0 ? null : lines[i];
    final lyric = source == null || !hinglish
        ? source
        : HinglishLyrics.line(source);
    return InkWell(
      onTap: onTap,
      child: Row(children: [
        Expanded(
          child: InlineLyricStatus(
            lyric?.text ?? 'Open lyrics',
            line: i,
            timedLine: lyric,
            position: position,
          ),
        ),
        const Icon(Icons.chevron_right, size: 18),
      ]),
    );
  }
}

/// Display the playback clock's actual lyric timing rather than looping
/// a decorative shimmer. Only a line change crossfades; position updates
/// and a script toggle update the same text in place.
class InlineLyricStatus extends StatelessWidget {
  const InlineLyricStatus(this.text, {
    super.key,
    required this.line,
    this.timedLine,
    this.position = Duration.zero,
  });

  final String text;
  final int line;
  final LyricLine? timedLine;
  final Duration position;

  static const _style = TextStyle(
    fontWeight: FontWeight.w600,
    color: Colors.white70,
  );

  Widget _text(bool reduced) {
    final lyric = timedLine;
    // Line timestamps never imply timed words. Prefer an honest, readable
    // whole-line highlight when timing spans are absent or inconsistent.
    if (lyric == null ||
        !lyric.hasWordTiming ||
        lyric.words.map((word) => word.text).join() != text) {
      return Text(text, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: lyric == null ? _style : _style.copyWith(color: Colors.white));
    }

    final words = lyric.words;
    final active = words.lastIndexWhere((word) => word.timestamp <= position);
    double progress = 1;
    if (!reduced && active >= 0 && active + 1 < words.length) {
      final start = words[active].timestamp;
      final span = (words[active + 1].timestamp - start).inMicroseconds;
      if (span > 0) {
        progress = ((position - start).inMicroseconds / span).clamp(0.0, 1.0);
      }
    }
    return Text.rich(
      TextSpan(children: [
        for (var index = 0; index < words.length; index++)
          TextSpan(
            text: words[index].text,
            style: TextStyle(
              color: index > active
                  ? Colors.white54
                  : index == active
                      ? Color.lerp(Colors.white70, Colors.white, progress)
                      : Colors.white,
            ),
          ),
      ]),
      style: _style,
      semanticsLabel: text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context) ||
        !AppHaptics().fluidMotion;
    final child = _text(reduced);
    if (reduced) return child;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          // Fast seeks can cross multiple lines; retain only the most recent
          // outgoing line so older words cannot stack or affect row size.
          if (previous.isNotEmpty)
            Positioned.fill(child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ExcludeSemantics(child: previous.last),
            )),
          if (current != null) current,
        ],
      ),
      child: KeyedSubtree(key: ValueKey(line), child: child),
    );
  }
}

/// The original Quick Picks text shimmer, shared without moving the text.
class PlayerTextWave extends StatefulWidget {
  const PlayerTextWave({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<PlayerTextWave> createState() => _PlayerTextWaveState();
}

class _PlayerTextWaveState extends State<PlayerTextWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this, duration: const Duration(milliseconds: 1800),
  );

  void _sync() {
    final animate = widget.active &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        AppHaptics().fluidMotion;
    if (animate && !_motion.isAnimating) {
      _motion.repeat();
    } else if (!animate && _motion.isAnimating) {
      _motion.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PlayerTextWave oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_motion.isAnimating) return widget.child;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _motion,
        child: widget.child,
        builder: (context, child) {
          final offset = _motion.value * 2 - 1;
          return ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment(offset, 0),
              end: Alignment(offset + 2, 0),
              colors: const [
                Color(0x83FFFFFF), Color(0x83FFFFFF), Colors.white,
                Color(0x83FFFFFF), Color(0x83FFFFFF),
              ],
              stops: const [0, 0.33, 0.5, 0.67, 1],
              tileMode: TileMode.repeated,
            ).createShader(bounds),
            child: child,
          );
        },
      ),
    );
  }
}
