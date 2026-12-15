import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_haptics.dart';

/// Use measured stream metadata, not the requested quality setting.
String describePlaybackFormat({
  String? codec,
  int? bitrate,
  int? bitDepth,
  int? sampleRate,
  bool isLocal = false,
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
  return details.isEmpty
      ? (isLocal ? 'Local audio' : 'Audio format unavailable')
      : details.join(' · ');
}

/// A soft fade and wave on text changes. The text rests while unchanged.
class PlayerStatusText extends StatelessWidget {
  const PlayerStatusText(
    this.text, {
    super.key,
    required this.style,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle style;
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
      transitionBuilder: (item, animation) => AnimatedBuilder(
        animation: animation,
        child: item,
        builder: (_, child) {
          final phase = animation.value;
          return Opacity(
            opacity: phase,
            child: Transform.translate(
              offset: Offset(0, 3 * math.sin(phase * 2 * math.pi) * (1 - phase)),
              child: child,
            ),
          );
        },
      ),
      child: child,
    );
  }
}
