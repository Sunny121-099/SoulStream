import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'cloudy_night.dart' show LakeSkyContinuation;
import 'soulstream_logo.dart';

Color _fade(Color color, double opacity) =>
    color.withAlpha((opacity.clamp(0.0, 1.0) * 255).round());

class HomeMusicRefreshStage extends StatelessWidget {
  const HomeMusicRefreshStage({
    super.key,
    required this.height,
    required this.topInset,
    required this.accent,
    required this.phase,
    required this.pullProgress,
    required this.gathering,
    required this.releasing,
    this.skyEdgeColor,
    this.skyContinuation,
  });

  final double height, topInset, phase, pullProgress;
  final Color accent;
  final bool gathering, releasing;
  final Color? skyEdgeColor;
  final LakeSkyContinuation? skyContinuation;

  @override
  Widget build(BuildContext context) {
    final stationary = MediaQuery.disableAnimationsOf(context);
    final label = gathering
        ? 'Gathering your picks'
        : pullProgress >= 1
        ? 'Release to refresh'
        : 'Pull to refresh';
    return SizedBox(
      height: height,
      child: ClipRect(
        child: Semantics(
          liveRegion: gathering,
          label: releasing ? 'New picks ready' : label,
          child: ExcludeSemantics(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (skyEdgeColor case final color?)
                  DecoratedBox(
                    key: const ValueKey('home-refresh-sky'),
                    decoration: BoxDecoration(gradient: LinearGradient(
                      begin: Alignment.topCenter, end: Alignment.bottomCenter,
                      colors: [Color.lerp(color, const Color(0xff728aa9), .08)!, color],
                    )),
                  ),
                if (skyContinuation case final continuation?)
                  CustomPaint(
                    key: const ValueKey('home-refresh-cloud-sky'),
                    painter: _HomePullSkyPainter(continuation),
                  ),
                if (!releasing)
                  CustomPaint(
                    painter: _MusicNotePainter(
                      centerY: _noteY(height, topInset),
                      accent: accent,
                      progress: stationary ? 0 : phase,
                      gathering: gathering && !stationary,
                    ),
                  ),
                if (!releasing)
                  Positioned(
                    top: _noteY(height, topInset) - 29,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: SoulStreamLogo(
                        size: 58,
                        mood: gathering
                            ? SoulMascotMood.gathering
                            : SoulMascotMood.listening,
                        phase: stationary ? 0 : phase,
                        showBackdrop: false,
                      ),
                    ),
                  ),
                if (!releasing && height > topInset + 81)
                  Positioned(
                    bottom: 9,
                    left: 0,
                    right: 0,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: Colors.white.withValues(alpha: .87),
                            shadows: const [Shadow(color: Colors.black87, blurRadius: 5)]),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomePullSkyPainter extends CustomPainter {
  _HomePullSkyPainter(this.continuation) : super(repaint: continuation);
  final LakeSkyContinuation continuation;

  @override
  void paint(Canvas canvas, Size size) => continuation.paint(canvas, size);

  @override
  bool shouldRepaint(_HomePullSkyPainter oldDelegate) =>
      oldDelegate.continuation != continuation;
}

double _noteY(double height, double inset) =>
    math.min(height * 0.70, math.max(inset + 24, height * 0.52));

class HomeMusicRefreshReveal extends StatelessWidget {
  const HomeMusicRefreshReveal({
    super.key,
    required this.stageHeight,
    required this.topInset,
    required this.progress,
    required this.accent,
  });

  final double stageHeight, topInset, progress;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final shimmer = math.sin(math.pi * progress);
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.hardEdge,
        children: [
          if (shimmer > 0.01)
            Positioned(
              left: 0,
              right: 0,
              top: stageHeight + 214 * progress,
              height: 116,
              child: ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: 2.4 * shimmer,
                    sigmaY: 2.4 * shimmer,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          _fade(accent, shimmer * 0.28),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          CustomPaint(
            painter: _MusicNotePainter(
              centerY: _noteY(stageHeight, topInset),
              accent: accent,
              progress: progress,
              releasing: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _MusicNotePainter extends CustomPainter {
  const _MusicNotePainter({
    required this.centerY,
    required this.accent,
    required this.progress,
    this.gathering = false,
    this.releasing = false,
  });

  final double centerY, progress;
  final Color accent;
  final bool gathering, releasing;

  void _note(Canvas canvas, Offset center, double size, Color color) {
    final icon = Icons.music_note_rounded;
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: color,
        ),
      ),
    )..layout();
    painter.paint(canvas, center - Offset(painter.width, painter.height) / 2);
    painter.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, centerY);
    final flight = Curves.easeInCubic.transform(progress);
    final opacity = releasing ? 1 - progress : 1.0;
    final halo = Paint()
      ..shader = RadialGradient(
        colors: [_fade(accent, opacity * 0.47), Colors.transparent],
      ).createShader(Rect.fromCircle(center: center, radius: 31));
    canvas.drawCircle(center, 31, halo);

    if (!gathering && !releasing) return;
    for (var i = 0; i < 5; i++) {
      final wing = i.isEven ? -1 : 1;
      final reach = math.min(size.width * 0.41, 140.0);
      final t = ((progress * 4.0) + i * 0.21) % 1;
      final approach = Curves.easeOutCubic.transform(t);
      final start =
          center + Offset(wing * reach * (0.62 + i * 0.08), -12.0 + i * 6.0);
      final point = releasing
          ? Offset(
              center.dx + (i - 2) * reach * 0.39 * flight,
              center.dy + (size.height - center.dy) * flight,
            )
          : Offset.lerp(start, center, approach)!;
      final alpha = releasing ? 1 - progress : math.sin(math.pi * t);
      _note(
        canvas,
        point,
        15 + i.toDouble(),
        _fade(Color.lerp(accent, Colors.white, 0.65)!, alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MusicNotePainter oldDelegate) =>
      centerY != oldDelegate.centerY ||
      accent != oldDelegate.accent ||
      progress != oldDelegate.progress ||
      gathering != oldDelegate.gathering ||
      releasing != oldDelegate.releasing;
}
