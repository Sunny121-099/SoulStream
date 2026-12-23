import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An optional local appearance preference. No logo, playback or artwork
/// settings are changed by selecting it.
enum SoulColorMode { original, midnightAura }

class SoulColorPreference extends ValueNotifier<SoulColorMode> {
  SoulColorPreference() : super(SoulColorMode.original);
  static final instance = SoulColorPreference();
  static const storageKey = 'appearance_color_mode_v1';
  bool _saving = false;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      value = prefs.getString(storageKey) == SoulColorMode.midnightAura.name
          ? SoulColorMode.midnightAura
          : SoulColorMode.original;
    } catch (_) {
      value = SoulColorMode.original;
    }
  }

  Future<bool> select(SoulColorMode next) async {
    if (_saving) return false;
    if (next == value) return true;
    _saving = true;
    final old = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(storageKey, next.name)) return false;
      value = next;
      return true;
    } catch (_) {
      value = old;
      return false;
    } finally {
      _saving = false;
    }
  }
}

/// A fixed dark navy palette. The aura is a static gradient: no ticker,
/// particle overlay, animation, image load, or reduction in touch contrast.
@immutable
class SoulPalette extends ThemeExtension<SoulPalette> {
  const SoulPalette(this.midnight);
  final bool midnight;

  static const background = Color(0xFF101322);
  static const surface = Color(0xFF181D30);
  static const elevated = Color(0xFF21263B);
  static const accent = Color(0xFFC0BCFF);
  static const onAccent = Color(0xFF171733);
  static const muted = Color(0xFFBAC1D5);
  static const aura = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF20233F), background, Color(0xFF151B30)],
    stops: [0, .55, 1],
  );

  static bool enabled(BuildContext context) =>
      Theme.of(context).extension<SoulPalette>()?.midnight ?? false;
  static Color tone(BuildContext context, Color original, Color other) =>
      enabled(context) ? other : original;
  static Color page(BuildContext context) =>
      tone(context, Colors.black, background);
  static Color tab(BuildContext context) =>
      tone(context, Colors.black, Colors.transparent);

  @override
  SoulPalette copyWith({bool? midnight}) => SoulPalette(midnight ?? this.midnight);

  @override
  SoulPalette lerp(covariant SoulPalette? other, double t) =>
      t < .5 ? this : (other ?? this);

  static ThemeData apply(ThemeData original, SoulColorMode mode) {
    if (mode == SoulColorMode.original) return original;
    final scheme = original.colorScheme.copyWith(
      primary: accent,
      onPrimary: onAccent,
      secondary: const Color(0xFFADC8FF),
      onSecondary: const Color(0xFF17243B),
      surface: surface,
      onSurface: const Color(0xFFF1F3FF),
      surfaceContainer: surface,
      surfaceContainerLow: const Color(0xFF151A2A),
      surfaceContainerHigh: elevated,
      surfaceContainerHighest: const Color(0xFF292E46),
      onSurfaceVariant: muted,
      outline: const Color(0xFF848EAF),
      outlineVariant: const Color(0xFF3D4762),
    );
    return original.copyWith(
      extensions: const [SoulPalette(true)],
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      appBarTheme: original.appBarTheme.copyWith(backgroundColor: background),
      snackBarTheme: original.snackBarTheme.copyWith(
        backgroundColor: elevated,
        actionTextColor: accent,
      ),
      dividerColor: const Color(0xFF343D56),
    );
  }
}

class SoulColorModeTile extends StatelessWidget {
  const SoulColorModeTile({super.key, this.preference});
  final SoulColorPreference? preference;

  @override
  Widget build(BuildContext context) {
    final pref = preference ?? SoulColorPreference.instance;
    return ValueListenableBuilder<SoulColorMode>(
      valueListenable: pref,
      builder: (context, mode, _) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('App colors', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 5),
            Text('Change the color palette without changing your app icon.',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 12),
            for (final option in SoulColorMode.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(
                  button: true,
                  selected: mode == option,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () async {
                      if (!await pref.select(option) && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Could not save app colors. Try again.')),
                        );
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: mode == option
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.outlineVariant),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 44, height: 38,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(9),
                              gradient: option == SoulColorMode.midnightAura
                                  ? SoulPalette.aura : null,
                              color: option == SoulColorMode.original
                                  ? Colors.black : null,
                              border: Border.all(color: Colors.white24),
                            ),
                            child: Center(child: Icon(Icons.circle,
                              size: 14, color: option == SoulColorMode.midnightAura
                                  ? SoulPalette.accent : Colors.white)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(option == SoulColorMode.original ? 'Original' : 'Midnight Aura',
                                style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text(option == SoulColorMode.original
                                  ? 'Classic black'
                                  : 'Deep navy with violet-blue accents',
                                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                            ],
                          )),
                          const SizedBox(width: 6),
                          if (mode == option)
                            Icon(Icons.check_circle, color: Theme.of(context).colorScheme.primary)
                          else const Icon(Icons.radio_button_unchecked),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
