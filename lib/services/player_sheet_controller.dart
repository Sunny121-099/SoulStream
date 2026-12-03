import 'package:flutter/material.dart';

/// Coordinates the synchronized Mini <-> Full-Screen music player expansion.
class PlayerSheetController extends ChangeNotifier {
  PlayerSheetController._();

  static final PlayerSheetController instance = PlayerSheetController._();

  final ValueNotifier<double> progress = ValueNotifier<double>(0.0);
  bool canExpandInPlace = false;
  VoidCallback? _onExpand;
  VoidCallback? _onCollapse;

  bool get isAttached => _onExpand != null;
  bool get isExpanded => progress.value >= 0.5;

  void attach({
    required VoidCallback onExpand,
    required VoidCallback onCollapse,
  }) {
    _onExpand = onExpand;
    _onCollapse = onCollapse;
  }

  void detach({
    required VoidCallback onExpand,
    required VoidCallback onCollapse,
  }) {
    if (identical(_onExpand, onExpand)) _onExpand = null;
    if (identical(_onCollapse, onCollapse)) _onCollapse = null;
  }

  void updateProgress(double value) {
    final clamped = value.clamp(0.0, 1.0);
    if ((progress.value - clamped).abs() < 0.0001) return;
    final wasExpanded = isExpanded;
    progress.value = clamped;
    if (wasExpanded != isExpanded) {
      notifyListeners();
    }
  }

  void expand() {
    _onExpand?.call();
  }

  void collapse() {
    _onCollapse?.call();
  }

  void openOrPush(BuildContext context, WidgetBuilder fallbackBuilder) {
    if (_onExpand != null && canExpandInPlace) {
      _onExpand!.call();
      return;
    }
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: fallbackBuilder),
    );
  }
}
