import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_haptics.dart';

/// Heart icon button with spring bounce, glow ring burst, and sweet haptics.
class SweetHeartButton extends StatefulWidget {
  const SweetHeartButton({
    super.key,
    required this.isFavorite,
    required this.onToggle,
    this.size = 24,
    this.inactiveColor = Colors.white70,
    this.activeColor = Colors.redAccent,
    this.compact = false,
    this.liquid = false,
    this.risingHearts = false,
  });

  final bool isFavorite;
  final VoidCallback onToggle;
  final double size;
  final Color inactiveColor;
  final Color activeColor;
  final bool compact;
  final bool liquid;
  final bool risingHearts;

  @override
  State<SweetHeartButton> createState() => _SweetHeartButtonState();
}

class _SweetHeartButtonState extends State<SweetHeartButton>
    with TickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  late final Animation<double> _ring;
  bool _likingBurst = false;
  AnimationController? _hearts;

  bool get _allowMotion => AppHaptics().fluidMotion &&
      !MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
      value: widget.liquid && widget.isFavorite ? 1 : 0,
    );
    _scale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 1.36)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 45,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.36, end: 0.92)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 28,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 0.92, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 27,
      ),
    ]).animate(_controller);
    _ring = CurvedAnimation(parent: _controller, curve: Curves.easeOutExpo);
    if (widget.liquid) AppHaptics().addListener(_syncFill);
  }

  @override
  void dispose() {
    AppHaptics().removeListener(_syncFill);
    _hearts?.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(SweetHeartButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.liquid && oldWidget.isFavorite != widget.isFavorite) {
      _syncFill();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.liquid) _syncFill();
  }

  void _syncFill() {
    if (!_allowMotion) {
      _hearts?.reset();
      _controller.value = widget.isFavorite ? 1 : 0;
    } else if (widget.isFavorite) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  void _handlePressed() {
    final nextLiked = !widget.isFavorite;
    AppHaptics().like(liked: nextLiked);
    if (widget.liquid) {
      if (nextLiked && widget.risingHearts && _allowMotion) {
        _hearts ??= AnimationController(
          vsync: this, duration: const Duration(milliseconds: 1200));
        _hearts!.forward(from: 0);
        setState(() {});
      } else {
        _hearts?.reset();
      }
      widget.onToggle();
      return;
    }
    setState(() => _likingBurst = nextLiked);
    if (AppHaptics().fluidMotion) {
      _controller.forward(from: 0);
    }
    widget.onToggle();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.liquid) {
      final heart = Semantics(
        toggled: widget.isFavorite,
        child: IconButton(
          tooltip: widget.isFavorite ? 'Remove favorite' : 'Favorite',
          onPressed: _handlePressed,
          icon: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value;
              final bounce = widget.isFavorite ? .12 * math.sin(t * math.pi) : 0.0;
              return Transform.scale(
                scale: 1 + bounce,
                child: Stack(children: [
                  Icon(Icons.favorite_border_rounded, size: widget.size,
                      color: Color.lerp(widget.inactiveColor, widget.activeColor, t)),
                  ClipPath(
                    clipper: HeartFill(t),
                    child: Icon(Icons.favorite_rounded,
                        size: widget.size, color: widget.activeColor),
                  ),
                ]),
              );
            },
          ),
        ),
      );
      final hearts = _hearts;
      if (!widget.risingHearts || hearts == null || !_allowMotion) return heart;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: hearts,
                builder: (context, _) => hearts.value > 0 && hearts.value < 1
                    ? CustomPaint(
                        key: const ValueKey('rising-like-hearts'),
                        painter: _RisingHeartsPainter(hearts.value, widget.activeColor),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
          heart,
        ],
      );
    }
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        AnimatedBuilder(
          animation: _ring,
          builder: (context, _) {
            if (!_likingBurst || _ring.value == 0 || _ring.value == 1) {
              return const SizedBox.shrink();
            }
            final burstSize = widget.size * (1.2 + _ring.value * 0.9);
            return IgnorePointer(
              child: Container(
                width: burstSize,
                height: burstSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: widget.activeColor
                        .withValues(alpha: (1 - _ring.value) * 0.75),
                    width: 2.2,
                  ),
                ),
              ),
            );
          },
        ),
        ScaleTransition(
          scale: _scale,
          child: IconButton(
            visualDensity: widget.compact ? VisualDensity.compact : null,
            tooltip: widget.isFavorite ? 'Remove favorite' : 'Favorite',
            icon: Icon(
              widget.isFavorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: widget.isFavorite
                  ? widget.activeColor
                  : widget.inactiveColor,
              size: widget.size,
            ),
            onPressed: _handlePressed,
          ),
        ),
      ],
    );
  }
}

// Paint only the short burst, without changing layout or touch targets.
class _RisingHeartsPainter extends CustomPainter {
  const _RisingHeartsPainter(this.progress, this.color);
  final double progress;
  final Color color;

  static const _hearts = <(double, double, double, double)>[
    (0, -10, 100, 8), (.06, 13, 116, 9), (.10, -25, 87, 7),
    (.15, 27, 111, 11), (.19, 4, 128, 11), (.23, -33, 105, 8),
    (.28, 32, 91, 9), (.32, -3, 81, 8), (.36, 19, 96, 7),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final softColor = Color.lerp(Colors.white, color, .3)!;
    for (final (delay, drift, height, radius) in _hearts) {
      final t = ((progress - delay) / (1 - delay)).clamp(0.0, 1.0).toDouble();
      if (t <= 0 || t >= 1) continue;
      final lift = Curves.easeOutCubic.transform(t);
      final alpha = (.8 * (t / .14).clamp(0.0, 1.0) *
          (1 - Curves.easeIn.transform(t))).toDouble();
      canvas.save();
      canvas.translate(center.dx + drift * lift, center.dy - height * lift);
      canvas.scale(radius * (.45 + .65 * lift));
      final path = Path()
        ..moveTo(0, 1)
        ..cubicTo(-.2, .7, -1, .2, -1, -.3)
        ..cubicTo(-1, -1, -.3, -1.1, 0, -.65)
        ..cubicTo(.3, -1.1, 1, -1, 1, -.3)
        ..cubicTo(1, .2, .2, .7, 0, 1)
        ..close();
      canvas.drawPath(path, Paint()..color = softColor.withValues(alpha: alpha));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_RisingHeartsPainter oldDelegate) =>
      progress != oldDelegate.progress || color != oldDelegate.color;
}

/// Clip the normal heart glyph, keeping its existing shape and hit target.
class HeartFill extends CustomClipper<Path> {
  const HeartFill(this.fraction);
  final double fraction;

  @override
  Path getClip(Size size) {
    final y = (1 - fraction) * size.height;
    final crest = size.height * .13 * math.sin(math.pi * fraction);
    return Path()
      ..moveTo(0, y)
      ..cubicTo(size.width * .28, y - crest, size.width * .69, y + crest,
          size.width, y)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(HeartFill oldClipper) => fraction != oldClipper.fraction;
}

/// Transport control button (Next / Previous) with directional slide + haptic pulse.
class BounceTransportButton extends StatefulWidget {
  const BounceTransportButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.direction,
    this.size = 42,
    this.color = Colors.white,
    this.tooltip,
    this.compact = false,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final double direction; // -1 for previous, +1 for next
  final double size;
  final Color color;
  final String? tooltip;
  final bool compact;

  @override
  State<BounceTransportButton> createState() => _BounceTransportButtonState();
}

class _BounceTransportButtonState extends State<BounceTransportButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  late final Animation<double> _nudge;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _scale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.82), weight: 35),
      TweenSequenceItem(
        tween: Tween(begin: 0.82, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 65,
      ),
    ]).animate(_controller);
    _nudge = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 6.0), weight: 40),
      TweenSequenceItem(
        tween: Tween(begin: 6.0, end: 0.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 60,
      ),
    ]).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handlePressed() {
    if (widget.onPressed == null) return;
    AppHaptics().transport();
    if (AppHaptics().fluidMotion) {
      _controller.forward(from: 0);
    }
    widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Transform.translate(
          offset: Offset(_nudge.value * widget.direction, 0),
          child: Transform.scale(scale: _scale.value, child: child),
        );
      },
      child: IconButton(
        visualDensity: widget.compact ? VisualDensity.compact : null,
        tooltip: widget.tooltip,
        icon: Icon(widget.icon, color: widget.color, size: widget.size),
        onPressed: widget.onPressed == null ? null : _handlePressed,
      ),
    );
  }
}
