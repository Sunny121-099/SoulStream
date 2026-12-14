import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppPreferences extends ChangeNotifier {
  AppPreferences._();
  static final AppPreferences instance = AppPreferences._();

  static const _hideStatusBarKey = 'hide_status_bar_in_player_v1';

  bool _hideStatusBarInPlayer = false;
  bool get hideStatusBarInPlayer => _hideStatusBarInPlayer;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _hideStatusBarInPlayer = prefs.getBool(_hideStatusBarKey) ?? false;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setHideStatusBarInPlayer(bool value) async {
    if (_hideStatusBarInPlayer == value) return;
    _hideStatusBarInPlayer = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_hideStatusBarKey, value);
    } catch (_) {}
  }
}
