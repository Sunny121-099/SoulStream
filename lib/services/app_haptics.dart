import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum HapticStrength {
  off('Off'),
  soft('Soft'),
  sweet('Sweet'),
  strong('Strong');

  const HapticStrength(this.label);
  final String label;
}

/// Centralized, user-adjustable haptic and motion feel controller.
class AppHaptics extends ChangeNotifier {
  static final AppHaptics _instance = AppHaptics._internal();
  factory AppHaptics() => _instance;

  AppHaptics._internal();

  static const _strengthKey = 'haptic_strength_v1';
  static const _tabVibrationKey = 'tab_vibration_enabled';
  static const _playerVibrationKey = 'player_vibration_enabled';
  static const _fluidMotionKey = 'fluid_120fps_motion';

  HapticStrength _strength = HapticStrength.sweet;
  bool _tabVibration = true;
  bool _playerVibration = true;
  bool _fluidMotion = true;
  Future<void>? _loadFuture;

  HapticStrength get strength => _strength;
  bool get tabVibration => _tabVibration;
  bool get playerVibration => _playerVibration;
  bool get fluidMotion => _fluidMotion;

  Duration get uiDuration =>
      Duration(milliseconds: _fluidMotion ? 260 : 120);

  Future<void> ensureLoaded() => _loadFuture ??= _load();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final idx = prefs.getInt(_strengthKey);
      if (idx != null && idx >= 0 && idx < HapticStrength.values.length) {
        _strength = HapticStrength.values[idx];
      }
      _tabVibration = prefs.getBool(_tabVibrationKey) ?? true;
      _playerVibration = prefs.getBool(_playerVibrationKey) ?? true;
      _fluidMotion = prefs.getBool(_fluidMotionKey) ?? true;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setStrength(HapticStrength value) async {
    _strength = value;
    notifyListeners();
    previewStrength(value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_strengthKey, value.index);
    } catch (_) {}
  }

  Future<void> setTabVibration(bool enabled) async {
    _tabVibration = enabled;
    notifyListeners();
    if (enabled) tabTap();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_tabVibrationKey, enabled);
    } catch (_) {}
  }

  Future<void> setPlayerVibration(bool enabled) async {
    _playerVibration = enabled;
    notifyListeners();
    if (enabled) transport();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_playerVibrationKey, enabled);
    } catch (_) {}
  }

  Future<void> setFluidMotion(bool enabled) async {
    _fluidMotion = enabled;
    notifyListeners();
    tabTap();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_fluidMotionKey, enabled);
    } catch (_) {}
  }

  void previewStrength(HapticStrength s) {
    switch (s) {
      case HapticStrength.off:
        return;
      case HapticStrength.soft:
        unawaited(HapticFeedback.selectionClick());
        return;
      case HapticStrength.sweet:
        unawaited(HapticFeedback.lightImpact());
        Future.delayed(const Duration(milliseconds: 50), () {
          unawaited(HapticFeedback.mediumImpact());
        });
        return;
      case HapticStrength.strong:
        unawaited(HapticFeedback.heavyImpact());
        Future.delayed(const Duration(milliseconds: 55), () {
          unawaited(HapticFeedback.mediumImpact());
        });
        return;
    }
  }

  /// Light tactile click when switching tabs or segmented pills.
  void tabTap() {
    if (_strength == HapticStrength.off || !_tabVibration) return;
    switch (_strength) {
      case HapticStrength.off:
        return;
      case HapticStrength.soft:
        unawaited(HapticFeedback.selectionClick());
        return;
      case HapticStrength.sweet:
        unawaited(HapticFeedback.lightImpact());
        return;
      case HapticStrength.strong:
        unawaited(HapticFeedback.mediumImpact());
        return;
    }
  }

  /// Sweet double-pulse when liking, soft subtle click when disliking.
  void like({required bool liked}) {
    if (_strength == HapticStrength.off || !_playerVibration) return;
    if (liked) {
      previewStrength(_strength);
    } else {
      switch (_strength) {
        case HapticStrength.off:
          return;
        case HapticStrength.soft:
          unawaited(HapticFeedback.selectionClick());
          return;
        case HapticStrength.sweet:
          unawaited(HapticFeedback.lightImpact());
          return;
        case HapticStrength.strong:
          unawaited(HapticFeedback.mediumImpact());
          return;
      }
    }
  }

  /// A single gentle selection pulse for a real volume-step change.
  /// The platform haptic call respects the device's system touch settings.
  void volumeStep() {
    if (_strength == HapticStrength.off || !_playerVibration) return;
    unawaited(HapticFeedback.selectionClick());
  }

  /// Crisp pulse on Next / Previous track actions.
  void transport() {
    if (_strength == HapticStrength.off || !_playerVibration) return;
    switch (_strength) {
      case HapticStrength.off:
        return;
      case HapticStrength.soft:
        unawaited(HapticFeedback.selectionClick());
        return;
      case HapticStrength.sweet:
        unawaited(HapticFeedback.lightImpact());
        return;
      case HapticStrength.strong:
        unawaited(HapticFeedback.mediumImpact());
        return;
    }
  }
}
