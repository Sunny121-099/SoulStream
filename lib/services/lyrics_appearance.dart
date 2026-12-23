import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum LyricsStyle {
  classic('Classic'),
  flow('Flow'),
  focus('Focus'),
  karaoke('Karaoke'),
  minimal('Minimal'),
  bitChord('Apple Music Style'),
  spotlight('Spotlight'),
  underline('Underline'),
  stacked('Stacked'),
  kinetic('Kinetic'),
  cinematicFlow('Cinematic Flow');

  const LyricsStyle(this.label);
  final String label;
}

class LyricsAppearance extends ValueNotifier<LyricsStyle> {
  LyricsAppearance._() : super(LyricsStyle.classic) {
    _ready = _load();
  }

  static final instance = LyricsAppearance._();
  static const _key = 'lyrics_appearance_v1';
  late final Future<void> _ready;
  bool _userChanged = false;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (_userChanged) return;
    value = LyricsStyle.values
            .where((style) => style.name == prefs.getString(_key))
            .firstOrNull ??
        LyricsStyle.classic;
  }

  Future<void> setStyle(LyricsStyle style) async {
    _userChanged = true;
    value = style;
    await _ready;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, style.name);
  }
}
