import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Independent display settings. Existing Hinglish and style preferences
/// are not rewritten by either control.
class LyricsDisplayOptions extends ChangeNotifier {
  LyricsDisplayOptions() { _ready = _load(); }
  static final instance = LyricsDisplayOptions();
  static const scaleKey = 'lyrics_text_scale_v1';
  static const meaningKey = 'lyrics_english_meaning_v1';
  static const scales = <double>[.85, 1, 1.15, 1.3];

  late final Future<void> _ready;
  bool _scaleChanged = false;
  bool _meaningChanged = false;
  double _fontScale = 1;
  bool _englishMeaning = false;

  double get fontScale => _fontScale;
  bool get englishMeaning => _englishMeaning;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!_scaleChanged) {
      final saved = prefs.getDouble(scaleKey);
      _fontScale = scales.contains(saved) ? saved! : 1;
    }
    if (!_meaningChanged) _englishMeaning = prefs.getBool(meaningKey) ?? false;
    notifyListeners();
  }

  Future<void> setFontScale(double scale) async {
    if (!scales.contains(scale)) return;
    _scaleChanged = true;
    _fontScale = scale;
    notifyListeners();
    await _ready;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(scaleKey, _fontScale);
  }

  Future<void> setEnglishMeaning(bool enabled) async {
    _meaningChanged = true;
    _englishMeaning = enabled;
    notifyListeners();
    await _ready;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(meaningKey, _englishMeaning);
  }
}
