import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_preferences.dart';
import '../services/app_haptics.dart';
import 'liquid_glass.dart';

/// A bounded, rounded surface using the same treatment and preference as the
/// navigation dock. Only the card samples the backdrop, never the whole page.
class SoulGlassSurface extends StatelessWidget {
  const SoulGlassSurface({super.key, required this.child, this.radius = 24});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final prefs = AppPreferences.instance;
    return ListenableBuilder(listenable: prefs, builder: (context, _) {
      final treatment = LiquidGlassTreatment.of(context);
      final fast = prefs.effectiveGlassPerformance;
      final glass = treatment == LiquidGlassTreatment.glass;
      final theme = Theme.of(context);
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: LiquidGlassBackdrop(
          treatment: glass ? treatment : LiquidGlassTreatment.opaque,
          // One local blur, rather than several shader or full-page passes.
          progressive: false, performance: fast, sigma: 16, originalSigma: 0,
          child: Stack(fit: StackFit.passthrough, children: [
            Material(
              color: glass
                  ? (fast ? const Color(0xF0181921) : const Color(0xC91C1D25))
                  : const Color(0xFF181920),
              child: Theme(
                data: theme.copyWith(
                  colorScheme: theme.colorScheme.copyWith(
                    brightness: Brightness.dark, onSurface: Colors.white,
                    onSurfaceVariant: Colors.white70,
                  ),
                  textTheme: theme.textTheme.apply(bodyColor: Colors.white, displayColor: Colors.white),
                  listTileTheme: theme.listTileTheme.copyWith(
                    textColor: Colors.white, iconColor: Colors.white70,
                  ),
                ),
                child: child,
              ),
            ),
            if (glass)
              Positioned.fill(child: LiquidGlassRim(radius: radius, strength: .85)),
          ]),
        ),
      );
    });
  }
}

/// Root navigator is essential: tab navigator routes are underneath the
/// persistent mini-player and navigation dock.
Future<T?> showSoulGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useRootNavigator = true,
  bool useSafeArea = true,
  bool? showDragHandle,
  Color? backgroundColor,
  ShapeBorder? shape,
  BoxConstraints? constraints,
}) => showModalBottomSheet<T>(
  context: context, useRootNavigator: true, useSafeArea: true,
  isScrollControlled: isScrollControlled, showDragHandle: false,
  backgroundColor: Colors.transparent,
  barrierColor: const Color(0x55000000),
  constraints: constraints,
  sheetAnimationStyle: (MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion)
      ? AnimationStyle.noAnimation : null,
  builder: (sheet) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: SoulGlassSurface(child: Column(mainAxisSize: MainAxisSize.min, children: [
      if (showDragHandle == true)
        Container(width: 34, height: 4, margin: const EdgeInsets.only(top: 10, bottom: 5),
            decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(2))),
      Flexible(child: builder(sheet)),
    ])),
  ),
);

/// Retains ordinary Flutter dialog semantics, keyboard inset handling and
/// dismissal while replacing only the material/content arrangement.
class SoulGlassAlertDialog extends AlertDialog {
  const SoulGlassAlertDialog({super.key, super.title, super.content,
    super.actions, super.constraints, super.backgroundColor});

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
    constraints: constraints ?? const BoxConstraints(maxWidth: 420, minWidth: 280),
    child: SoulGlassSurface(child: Semantics(
      scopesRoute: true, namesRoute: true, explicitChildNodes: true,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null) DefaultTextStyle(
            style: Theme.of(context).textTheme.titleLarge!.copyWith(color: Colors.white),
            child: title!,
          ),
          if (title != null && content != null) const SizedBox(height: 14),
          if (content != null) Flexible(
            child: SingleChildScrollView(
              child: DefaultTextStyle(
                style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: Colors.white70),
                child: content!,
              ),
            ),
          ),
          if (actions != null && actions!.isNotEmpty) ...[
            const SizedBox(height: 18),
            OverflowBar(alignment: MainAxisAlignment.end, spacing: 8,
              overflowSpacing: 8, children: actions!),
          ],
        ]),
      ),
    )),
  );
}

class SoulGlassSimpleDialog extends SimpleDialog {
  const SoulGlassSimpleDialog({super.key, super.title, super.children});
  @override
  Widget build(BuildContext context) => SoulGlassAlertDialog(
    title: title, content: Column(mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch, children: children ?? const []),
  );
}

/// Centered account card, including short displays and keyboard-safe insets.
Future<T?> showSoulGlassCentered<T>(BuildContext context, WidgetBuilder builder) =>
    showDialog<T>(context: context, useRootNavigator: true,
      barrierColor: const Color(0x55000000),
      builder: (dialog) => Dialog(
        backgroundColor: Colors.transparent, elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
        constraints: const BoxConstraints(maxWidth: 420),
        child: SoulGlassSurface(child: SingleChildScrollView(child: builder(dialog))),
      ));

/// Contextual menu placement: choose the space above/below the tapped control,
/// then clamp the entire card within the real safe screen. Long lists scroll.
Future<T?> showSoulGlassAnchored<T>({
  required BuildContext context,
  required BuildContext anchorContext,
  required WidgetBuilder builder,
}) {
  final box = anchorContext.findRenderObject();
  if (box is! RenderBox || !box.hasSize) {
    return showSoulGlassSheet<T>(context: context, builder: builder,
      isScrollControlled: true);
  }
  final anchor = box.localToGlobal(Offset.zero) & box.size;
  return showGeneralDialog<T>(
    context: context, useRootNavigator: true, barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: const Color(0x38000000),
    transitionDuration: (MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion)
        ? Duration.zero : const Duration(milliseconds: 130),
    pageBuilder: (route, _, __) {
      final media = MediaQuery.of(route);
      final safe = EdgeInsets.fromLTRB(media.padding.left + 8, media.padding.top + 8,
        media.padding.right + 8, math.max(media.padding.bottom, media.viewInsets.bottom) + 8);
      return CustomSingleChildLayout(
        delegate: _AnchoredGlassLayout(anchor, safe),
        child: SoulGlassSurface(radius: 20, child: builder(route)),
      );
    },
    transitionBuilder: (_, animation, __, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

class _AnchoredGlassLayout extends SingleChildLayoutDelegate {
  const _AnchoredGlassLayout(this.anchor, this.safe);
  final Rect anchor;
  final EdgeInsets safe;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.max(0.0, math.min(340.0, constraints.maxWidth - safe.horizontal));
    final available = math.max(0.0, constraints.maxHeight - safe.vertical);
    // Long menus use a bounded, scrollable card rather than a clipped column.
    return BoxConstraints.tightFor(width: width).copyWith(
      minHeight: 0, maxHeight: math.min(available, 540));
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final right = math.max(safe.left, size.width - safe.right - childSize.width);
    final bottom = math.max(safe.top, size.height - safe.bottom - childSize.height);
    final x = (anchor.right - childSize.width).clamp(safe.left, right).toDouble();
    final below = anchor.bottom + 4;
    final above = anchor.top - childSize.height - 4;
    final y = (below <= bottom ? below : above >= safe.top ? above : below)
        .clamp(safe.top, bottom).toDouble();
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_AnchoredGlassLayout old) => old.anchor != anchor || old.safe != safe;
}
