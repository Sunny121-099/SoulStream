import 'package:flutter/material.dart';

Color queueControlAccent(Color primary) {
  final hsl = HSLColor.fromColor(primary);
  return hsl.withLightness(hsl.lightness.clamp(.70, .85)).toColor();
}

LinearGradient queueArtworkGradient(Color primary, Color secondary) {
  const base = Color(0xFF09090E);
  return LinearGradient(
    begin: Alignment.topCenter, end: Alignment.bottomCenter,
    colors: [
      Color.lerp(base, primary, .22)!,
      Color.lerp(Color.lerp(base, primary, .50), secondary, .20)!,
      Color.lerp(base, primary, .16)!,
    ],
    stops: const [0, .52, 1],
  );
}

class QueueBottomFade extends StatelessWidget {
  const QueueBottomFade({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.highContrastOf(context)) return child;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [Colors.white, Colors.white, Colors.transparent],
        stops: [0, .84, 1],
      ).createShader(bounds),
      child: child,
    );
  }
}

class QueueModePill extends StatelessWidget {
  const QueueModePill({
    super.key,
    required this.label,
    required this.icon,
    required this.accent,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final Color accent;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    isSelected: selected,
    icon: Icon(icon),
    selectedIcon: Icon(icon),
    onPressed: onPressed,
    iconSize: 24,
    style: IconButton.styleFrom(
      backgroundColor: selected ? accent : accent.withValues(alpha: .17),
      foregroundColor: selected ? const Color(0xFF09090E) : Colors.white,
      minimumSize: const Size(48, 48),
      shape: const StadiumBorder(),
    ),
  );
}
