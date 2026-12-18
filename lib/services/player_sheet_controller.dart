import 'package:flutter/material.dart';
import '../models/playback_origin.dart';

/// Coordinates the synchronized Mini <-> Full-Screen music player expansion.
class PlayerSheetController extends ChangeNotifier {
  PlayerSheetController._();

  static final PlayerSheetController instance = PlayerSheetController._();

  final ValueNotifier<double> progress = ValueNotifier<double>(0.0);
  bool canExpandInPlace = false;
  VoidCallback? _onExpand;
  VoidCallback? _onCollapse;

  bool Function(PlaybackOrigin)? _canReturn;
  ValueChanged<PlaybackOrigin>? _onReturn;

  bool canReturn(PlaybackOrigin origin) => _canReturn?.call(origin) ?? false;

  void returnTo(PlaybackOrigin origin) {
    if (canReturn(origin)) _onReturn?.call(origin);
  }

  bool get isAttached => _onExpand != null;
  bool get isExpanded => progress.value >= 0.5;

  void attach({
    required VoidCallback onExpand,
    required VoidCallback onCollapse,
    bool Function(PlaybackOrigin)? canReturn,
    ValueChanged<PlaybackOrigin>? onReturn,
  }) {
    _canReturn = canReturn;
    _onReturn = onReturn;
    _onExpand = onExpand;
    _onCollapse = onCollapse;
  }

  void detach({
    required VoidCallback onExpand,
    required VoidCallback onCollapse,
  }) {
    if (_onExpand == onExpand && _onCollapse == onCollapse) {
      _onExpand = null;
      _onCollapse = null;
      _onReturn = null;
      _canReturn = null;
    }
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
