import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_haptics.dart';
import '../services/hinglish_lyrics.dart';
import '../services/lyrics_service.dart';
import 'lyrics_credit.dart';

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

/// The original SoulStream single-row lyric preview, using the actual
/// playback clock and preserving source attribution alongside the lyric.
class InlineLyricPreview extends StatelessWidget {
  const InlineLyricPreview({
    super.key,
    required this.lyrics,
    required this.position,
    required this.hinglish,
    required this.onTap,
    this.waveActive = false,
    this.openCreditLink,
    this.englishMeaning,
    this.fontScale = 1,
  });

  final LyricsResult lyrics;
  final Duration position;
  final bool hinglish;
  final VoidCallback onTap;
  final bool waveActive;
  final Future<bool> Function(Uri)? openCreditLink;
  final String? englishMeaning;
  final double fontScale;

  @override
  Widget build(BuildContext context) {
    final lines = lyrics.syncedLines;
    final i = LyricsService.activeLineIndex(lines, position);
    final source = i < 0 ? null : lines[i];
    final lyric = source == null || !hinglish
        ? source
        : HinglishLyrics.line(source);
    // Show the timed lyric first, followed by its small required source
    // credit in the same compact row. Keep the expansion control at the end.
    final credited = lines.isNotEmpty && lyrics.needsCredit;
    return InkWell(
      onTap: onTap,
      child: LayoutBuilder(builder: (context, constraints) {
        return Row(children: [
          Expanded(
            child: Align(
              heightFactor: 1,
              alignment: credited
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              child: _lyricContent(lyric, i, lines, credited),
            ),
          ),
          if (credited) ...[
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth * .48),
              child: openCreditLink == null
                  ? LyricsCredit(lyrics, compact: true)
                  : LyricsCredit(lyrics, compact: true, openLink: openCreditLink!),
            ),
          ],
          const Tooltip(
            message: 'Open full lyrics',
            child: Icon(Icons.chevron_right, size: 18),
          ),
        ]);
      }),
    );
  }

  Widget _lyricContent(LyricLine? lyric, int i, List<LyricLine> lines, bool credited) {
    if (lyric == null || lyric.text.trim().isEmpty) {
      return InstrumentalLyricCue(active: waveActive);
    }
    final content = InlineLyricStatus(
      lyric.text,
      key: ValueKey((lyrics.provider, lyrics.requiredCreditLink)),
      line: i, timedLine: lyric, position: position, waveActive: waveActive,
      trailing: credited, fontScale: fontScale,
      lineEnd: i + 1 < lines.length ? lines[i + 1].timestamp : null,
    );
    final meaning = englishMeaning?.trim();
    if (meaning == null || meaning.isEmpty) return content;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: credited ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        content,
        Text(meaning, style: const TextStyle(color: Colors.white70, fontSize: 12),
            maxLines: 2, overflow: TextOverflow.ellipsis,
            textAlign: credited ? TextAlign.end : TextAlign.start),
        const LyricsMeaningAttribution(),
      ],
    );
  }
}

/// Keep the original muted single-line style. The actual playback clock
/// controls timed words; line-only shimmer follows two real line offsets.
/// A line change crossfades, clock ticks do not.
class InlineLyricStatus extends StatelessWidget {
  const InlineLyricStatus(this.text, {
    super.key,
    required this.line,
    this.timedLine,
    this.position = Duration.zero,
    this.waveActive = false,
    this.trailing = false,
    this.lineEnd,
    this.fontScale = 1,
  });

  final String text;
  final int line;
  final LyricLine? timedLine;
  final Duration position;
  final bool waveActive;
  final bool trailing;
  final Duration? lineEnd;
  final double fontScale;

  // Inherit the original player font/line metrics and accessibility scale.
  static const _style = TextStyle(
    fontWeight: FontWeight.w600,
    color: Colors.white70,
  );

  bool get _hasValidWordTiming => timedLine != null &&
      timedLine!.hasWordTiming &&
      timedLine!.words.map((word) => word.text).join() == text;

  Widget _text(BuildContext context, bool reduced) {
    final style = fontScale == 1 ? _style : _style.copyWith(
        fontSize: (DefaultTextStyle.of(context).style.fontSize ?? 14) * fontScale);
    final lyric = timedLine;
    // Line timestamps never imply timed words. Preserve the original
    // text treatment when timing spans are absent or inconsistent.
    if (lyric == null || !_hasValidWordTiming) {
      return Text(text, maxLines: 1, overflow: TextOverflow.ellipsis,
          textAlign: trailing ? TextAlign.end : null, style: style);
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
      style: style,
      semanticsLabel: text,
      textAlign: trailing ? TextAlign.end : null,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context) ||
        !AppHaptics().fluidMotion;
    final child = _text(context, reduced);
    if (reduced) return child;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: trailing ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        children: [
          // Fast seeks can cross multiple lines; retain only the most recent
          // outgoing line so older words cannot stack or affect row size.
          if (previous.isNotEmpty)
            Positioned.fill(child: Align(
              alignment: trailing ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
              child: ExcludeSemantics(child: previous.last),
            )),
          if (current != null) current,
        ],
      ),
      child: _hasValidWordTiming
          ? KeyedSubtree(key: ValueKey(line), child: child)
          : _lineProgressWave(child),
    );
  }

  Widget _lineProgressWave(Widget child) {
    final start = timedLine?.timestamp;
    final end = lineEnd;
    if (start == null || end == null || end <= start || !waveActive) {
      return KeyedSubtree(key: ValueKey(line), child: child);
    }
    final progress = ((position - start).inMicroseconds /
        (end - start).inMicroseconds).clamp(0.0, 1.0);
    return TimedLineShimmer(key: ValueKey(line), progress: progress, child: child);
  }
}

/// A line timestamp does not reveal the sung word. The existing shimmer
/// travels across the whole line between two known offsets instead.
class TimedLineShimmer extends StatelessWidget {
  const TimedLineShimmer({super.key, required this.progress, required this.child});
  final double progress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final center = progress * 2 - 1;
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment(center - 1, 0), end: Alignment(center + 1, 0),
        colors: const [Color(0xB3FFFFFF), Colors.white, Color(0xB3FFFFFF)],
        stops: const [0, .5, 1],
      ).createShader(bounds),
      child: child,
    );
  }
}

/// Only for verified synced intros or explicit empty instrumental rows.
/// No generic "Lyrics" label; pause and reduced-motion use a static note.
class InstrumentalLyricCue extends StatelessWidget {
  const InstrumentalLyricCue({super.key, required this.active});
  final bool active;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Instrumental',
    child: PlayerTextWave(
      active: active,
      child: const Icon(Icons.music_note_rounded, size: 18,
          key: ValueKey('instrumental_lyric_cue'), color: Colors.white70),
    ),
  );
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
