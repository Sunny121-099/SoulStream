import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_haptics.dart';
import '../services/weather_atmosphere.dart';

/// Shared rotating funny, cool error messages for feeds & playback failures.
class ErrorHumor {
  static int _feedIndex = 0;
  static int _playIndex = 0;

  static const _feedLines = [
    'The Wi-Fi went to grab chai. Tap for an encore.',
    'The DJ tripped over the AUX cord. Spin it again!',
    'Beats got stuck in rush-hour traffic — retry!',
    'Silence snuck onto the setlist. Kick it off!',
    'Zero signal, maximum dramatic pause.',
    'The speaker gremlins hid this playlist. Retry?',
    'Cloud DJ forgot the chorus. Tap to remind them!',
  ];

  static const _playbackLines = [
    'ghosted us mid-intro — spinning a backup vibe!',
    'slipped into another dimension. Tap to retry!',
    'needed a quick mic check — try again in a sec.',
    'hit a plot twist on the stream. Next time it plays!',
    'paused for dramatic tension. Give it another tap!',
  ];

  static String nextFeedLine() {
    if (!WeatherAtmosphere.instance.funnyErrors) {
      return 'Unable to load tracks right now. Tap to retry.';
    }
    final line = _feedLines[_feedIndex % _feedLines.length];
    _feedIndex++;
    return line;
  }

  static String nextPlaybackLine(String title) {
    if (!WeatherAtmosphere.instance.funnyErrors) {
      return 'Could not load "$title". Tap play to retry.';
    }
    final line = _playbackLines[_playIndex % _playbackLines.length];
    _playIndex++;
    return '"$title" $line';
  }
}

/// Animated gradient shimmer block for skeleton loading states.
class ShimmerSkeleton extends StatefulWidget {
  const ShimmerSkeleton({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  State<ShimmerSkeleton> createState() => _ShimmerSkeletonState();
}

class _ShimmerSkeletonState extends State<ShimmerSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = WeatherAtmosphere.instance.shimmerEnabled &&
        !MediaQuery.disableAnimationsOf(context);
    if (!enabled) {
      if (_controller.isAnimating) _controller.stop();
      return widget.child;
    }
    if (!_controller.isAnimating) _controller.repeat();

    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final slide = _controller.value * 2.4 - 1.2;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(slide - 0.6, -0.3),
            end: Alignment(slide + 0.6, 0.3),
            colors: const [
              Color(0xFF191920),
              Color(0xFF2D2E39),
              Color(0xFF191920),
            ],
            stops: const [0.1, 0.5, 0.9],
          ).createShader(bounds),
          child: child,
        );
      },
    );
  }
}

class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 12,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A22),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

class HomeSkeletonView extends StatelessWidget {
  const HomeSkeletonView({super.key});

  @override
  Widget build(BuildContext context) {
    return ShimmerSkeleton(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          for (var section = 0; section < 3; section++) ...[
            const SkeletonBox(width: 150, height: 22, radius: 8),
            const SizedBox(height: 12),
            SizedBox(
              height: section == 0 ? 200 : 196,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 4,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (_, __) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(
                      width: section == 0 ? 185 : 146,
                      height: section == 0 ? 150 : 146,
                      radius: 18,
                    ),
                    const SizedBox(height: 8),
                    const SkeletonBox(width: 112, height: 13, radius: 6),
                    const SizedBox(height: 4),
                    const SkeletonBox(width: 78, height: 11, radius: 6),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
          ],
        ),
      ),
    );
  }
}

class TrackListSkeleton extends StatelessWidget {
  const TrackListSkeleton({super.key, this.itemCount = 7});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return ShimmerSkeleton(
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 175),
        physics: const NeverScrollableScrollPhysics(),
        itemCount: itemCount,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, __) => const Row(
          children: [
            SkeletonBox(width: 52, height: 52, radius: 10),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: 190, height: 14, radius: 6),
                  SizedBox(height: 7),
                  SkeletonBox(width: 120, height: 11, radius: 6),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class GridSkeletonView extends StatelessWidget {
  const GridSkeletonView({super.key});

  @override
  Widget build(BuildContext context) {
    return ShimmerSkeleton(
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 175),
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 225,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 0.83,
        ),
        itemCount: 6,
        itemBuilder: (_, __) => const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: SkeletonBox(radius: 16, height: 150)),
            SizedBox(height: 8),
            SkeletonBox(width: 120, height: 13, radius: 6),
          ],
        ),
      ),
    );
  }
}

/// Progressive BlurHash-like tinted backdrop + smooth blur-to-crisp image reveal.
class ProgressiveArtworkImage extends StatelessWidget {
  const ProgressiveArtworkImage({
    super.key,
    required this.url,
    this.fallbackUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.fallbackIcon = Icons.music_note_rounded,
    this.fallbackIconSize = 36,
    this.seed = '',
  });

  final String url;
  final String? fallbackUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final IconData fallbackIcon;
  final double fallbackIconSize;
  final String seed;

  List<Color> _blurHashColors() {
    final hash = (seed.isEmpty ? url : seed).hashCode;
    final h1 = (hash & 0xFF) * 360.0 / 255.0;
    final h2 = ((hash >> 8) & 0xFF) * 360.0 / 255.0;
    return [
      HSLColor.fromAHSL(1, h1, 0.45, 0.22).toColor(),
      HSLColor.fromAHSL(1, h2, 0.38, 0.14).toColor(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = _blurHashColors();
    final placeholder = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Center(
        child: Icon(fallbackIcon,
            size: fallbackIconSize, color: Colors.white38),
      ),
    );

    final alternative = fallbackUrl;
    final fallback = alternative != null && alternative != url &&
            alternative.startsWith('https://')
        ? ProgressiveArtworkImage(
            url: alternative,
            width: width,
            height: height,
            fit: fit,
            fallbackIcon: fallbackIcon,
            fallbackIconSize: fallbackIconSize,
            seed: seed,
          )
        : placeholder;
    if (url.isEmpty || !url.startsWith('http')) return fallback;

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheW = width != null && width!.isFinite
        ? (width! * dpr).round().clamp(64, 960)
        : null;
    final cacheH = height != null && height!.isFinite
        ? (height! * dpr).round().clamp(64, 960)
        : null;
    final fadeIn = WeatherAtmosphere.instance.shimmerEnabled &&
        !MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-0.35, -0.35),
              radius: 1.2,
              colors: [colors[0], colors[1], const Color(0xFF101016)],
            ),
          ),
        ),
        Image.network(
          url,
          width: width,
          height: height,
          cacheWidth: cacheW,
          cacheHeight: cacheH,
          fit: fit,
          errorBuilder: (_, __, ___) => fallback,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || !fadeIn) {
              return child;
            }
            return AnimatedOpacity(
              opacity: frame != null ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: child,
            );
          },
        ),
      ],
    );
  }
}

/// Classic refined spinner ring for inline buttons or sync indicators.
class ClassicLoadingRing extends StatelessWidget {
  const ClassicLoadingRing({
    super.key,
    this.size = 24,
    this.color = Colors.white,
    this.label,
  });

  final double size;
  final Color color;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final ring = SizedBox.square(
      dimension: size,
      child: CircularProgressIndicator(
        strokeWidth: 2.2,
        color: color,
        backgroundColor: Colors.white12,
      ),
    );
    if (label == null) return ring;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ring,
        const SizedBox(width: 10),
        Text(label!, style: const TextStyle(color: Colors.white70, fontSize: 13)),
      ],
    );
  }
}

/// Custom animated branded vector / Lottie-like character state for errors.
class SoulStreamErrorState extends StatefulWidget {
  const SoulStreamErrorState({
    super.key,
    required this.message,
    required this.onRetry,
    this.retryLabel = 'Try again',
    this.compact = false,
  });

  final String message;
  final VoidCallback onRetry;
  final String retryLabel;
  final bool compact;

  @override
  State<SoulStreamErrorState> createState() => _SoulStreamErrorStateState();
}

class _SoulStreamErrorStateState extends State<SoulStreamErrorState>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animated = !MediaQuery.disableAnimationsOf(context) &&
        AppHaptics().fluidMotion;
    if (!animated && _controller.isAnimating) {
      _controller.stop();
    } else if (animated && !_controller.isAnimating) {
      _controller.repeat();
    }

    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: 24, vertical: widget.compact ? 18 : 36),
        child: Container(
          padding: EdgeInsets.all(widget.compact ? 18 : 24),
          decoration: BoxDecoration(
            color: const Color(0xCC14141A),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: widget.compact ? 92 : 124,
                height: widget.compact ? 92 : 124,
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) => CustomPaint(
                    painter: _VinylErrorPainter(phase: _controller.value),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                widget.message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: widget.compact ? 14.5 : 16,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  shape: const StadiumBorder(),
                ),
                onPressed: () {
                  AppHaptics().tabTap();
                  widget.onRetry();
                },
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(widget.retryLabel,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VinylErrorPainter extends CustomPainter {
  const _VinylErrorPainter({required this.phase});
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final bob = math.sin(phase * math.pi * 2) * 3.5;
    final center = Offset(c.dx, c.dy + bob);
    final r = size.width * 0.34;

    // Breathing aura halo (gradient-based to avoid per-frame blur pass).
    final haloRadius = r * (1.36 + 0.08 * math.sin(phase * math.pi * 4));
    canvas.drawCircle(
      center,
      haloRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFF526D).withValues(alpha: 0.24),
            const Color(0xFFFF526D).withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: haloRadius)),
    );

    // Spinning vinyl record with slight wobble.
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(math.sin(phase * math.pi * 2) * 0.25);

    canvas.drawCircle(
      Offset.zero,
      r,
      Paint()..color = const Color(0xFF1F2029),
    );
    canvas.drawCircle(
      Offset.zero,
      r,
      Paint()
        ..color = Colors.white24
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawCircle(
      Offset.zero,
      r * 0.72,
      Paint()
        ..color = Colors.white12
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    canvas.drawCircle(
      Offset.zero,
      r * 0.36,
      Paint()..color = const Color(0xFFFF526D),
    );
    canvas.drawCircle(
      Offset.zero,
      r * 0.1,
      Paint()..color = Colors.black,
    );

    // Cute puzzled/quirky equalizer bars above record.
    for (var i = -1; i <= 1; i++) {
      final bh = 6 + 6 * math.sin(phase * math.pi * 6 + i * 1.4).abs();
      canvas.drawLine(
        Offset(i * 9.0, -r - 8),
        Offset(i * 9.0, -r - 8 - bh),
        Paint()
          ..color = const Color(0xFF9AD4FF)
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _VinylErrorPainter old) => old.phase != phase;
}

/// Compact floating glass error toast matching SoulStreamErrorState aesthetics
/// for track playback failures (no external brand labels, includes Retry).
class PlaybackErrorToast extends StatefulWidget {
  const PlaybackErrorToast({
    super.key,
    required this.message,
    required this.onRetry,
    required this.onDismiss,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  @override
  State<PlaybackErrorToast> createState() => _PlaybackErrorToastState();
}

class _PlaybackErrorToastState extends State<PlaybackErrorToast>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animated =
        !MediaQuery.disableAnimationsOf(context) && AppHaptics().fluidMotion;
    if (!animated && _spin.isAnimating) {
      _spin.stop();
    } else if (animated && !_spin.isAnimating) {
      _spin.repeat();
    }

    return Dismissible(
      key: ValueKey(widget.message),
      direction: DismissDirection.horizontal,
      onDismissed: (_) => widget.onDismiss(),
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            color: const Color(0xF0171821),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFFFF526D).withValues(alpha: 0.35),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 38,
                child: AnimatedBuilder(
                  animation: _spin,
                  builder: (_, __) => CustomPaint(
                    painter: _VinylErrorPainter(phase: _spin.value),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.message,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  minimumSize: const Size(0, 34),
                  shape: const StadiumBorder(),
                ),
                onPressed: () {
                  AppHaptics().tabTap();
                  widget.onRetry();
                },
                child: const Text(
                  'Retry',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Custom "Relaxing Floating Soul" icon for the middle Soul tab.
class RelaxSoulIcon extends StatefulWidget {
  const RelaxSoulIcon({
    super.key,
    required this.active,
    this.size = 26,
  });

  final bool active;
  final double size;

  @override
  State<RelaxSoulIcon> createState() => _RelaxSoulIconState();
}

class _RelaxSoulIconState extends State<RelaxSoulIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _float.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant RelaxSoulIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_float.isAnimating) {
      _float.repeat(reverse: true);
    } else if (!widget.active && _float.isAnimating) {
      _float.stop();
      _float.value = 0;
    }
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _float,
      builder: (_, __) {
        final offsetY =
            widget.active ? -2.0 * math.sin(_float.value * math.pi) : 0.0;
        return Center(
          child: SizedBox.square(
            dimension: widget.size,
            child: Transform.translate(
              offset: Offset(0, offsetY),
              child: CustomPaint(
                size: Size.square(widget.size),
                painter: _RelaxSoulPainter(
                  color: widget.active ? Colors.white : Colors.white54,
                  active: widget.active,
                  pulse: _float.value,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RelaxSoulPainter extends CustomPainter {
  const _RelaxSoulPainter({
    required this.color,
    required this.active,
    required this.pulse,
  });

  final Color color;
  final bool active;
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = active ? PaintingStyle.fill : PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (active) {
      final glowCenter = Offset(w * 0.5, h * 0.45);
      final glowR = w * (0.48 + 0.06 * pulse);
      canvas.drawCircle(
        glowCenter,
        glowR,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFF9AD4FF).withValues(alpha: 0.26),
              const Color(0xFF9AD4FF).withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: glowCenter, radius: glowR)),
      );
    }

    // Head + studio headphones headband & earcups.
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.24),
        width: w * 0.36,
        height: h * 0.28,
      ),
      math.pi,
      math.pi,
      false,
      Paint()
        ..color = color.withValues(alpha: active ? 0.92 : 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(Offset(w * 0.5, h * 0.24), w * 0.125, stroke);
    final cupPaint = Paint()
      ..color = active ? const Color(0xFF4ECDC4) : color.withValues(alpha: 0.75)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(w * 0.32, h * 0.25),
          width: w * 0.085,
          height: h * 0.145,
        ),
        const Radius.circular(3),
      ),
      cupPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(w * 0.68, h * 0.25),
          width: w * 0.085,
          height: h * 0.145,
        ),
        const Radius.circular(3),
      ),
      cupPaint..color = active ? const Color(0xFFFF6B8B) : color.withValues(alpha: 0.75),
    );

    // Serene floating silhouette / torso + relaxed arms.
    final body = Path()
      ..moveTo(w * 0.34, h * 0.42)
      ..quadraticBezierTo(w * 0.5, h * 0.34, w * 0.66, h * 0.42)
      ..quadraticBezierTo(w * 0.72, h * 0.56, w * 0.78, h * 0.62)
      ..quadraticBezierTo(w * 0.5, h * 0.70, w * 0.22, h * 0.62)
      ..quadraticBezierTo(w * 0.28, h * 0.56, w * 0.34, h * 0.42)
      ..close();
    canvas.drawPath(body, stroke);

    // Levitation ripples under floating soul.
    final ripple = Paint()
      ..color = color.withValues(alpha: active ? 0.72 : 0.48)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.77),
        width: w * 0.62,
        height: h * 0.18,
      ),
      0.15,
      math.pi - 0.3,
      false,
      ripple,
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.87),
        width: w * 0.36,
        height: h * 0.12,
      ),
      0.2,
      math.pi - 0.4,
      false,
      ripple,
    );
  }

  @override
  bool shouldRepaint(covariant _RelaxSoulPainter old) =>
      old.color != color || old.active != active || old.pulse != pulse;
}
