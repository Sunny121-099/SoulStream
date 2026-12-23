import 'dart:async';

import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/app_preferences.dart';
import '../services/seasonal_experience.dart';

/// Plain existing Material widgets until an approved motion component can
/// replace the chip presentation. This shelf owns only its bounded fetch and
/// never controls playback or changes the existing Home/Quick Picks feed.
class SeasonalSpecialShelf extends StatefulWidget {
  const SeasonalSpecialShelf({
    super.key,
    required this.kind,
    required this.load,
    required this.requestKey,
    required this.isEligible,
    required this.songRow,
  });

  final SeasonalShelfKind kind;
  final Future<List<Song>> Function() load;
  /// Changes when account/personalization/content preferences change. A stale
  /// result may never be shown for another user or a different festive phase.
  final Object requestKey;
  final bool Function(Song) isEligible;
  final Widget Function(BuildContext, Song, List<Song>) songRow;

  @override
  State<SeasonalSpecialShelf> createState() => _SeasonalSpecialShelfState();
}

class _SeasonalSpecialShelfState extends State<SeasonalSpecialShelf> {
  bool _open = false;
  bool _loading = false;
  int _generation = 0;
  List<Song> _songs = const [];

  @override
  void didUpdateWidget(SeasonalSpecialShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kind != widget.kind) {
      // A distinct seasonal shelf is never automatically fetched on rollover.
      _generation++;
      _open = false;
      _loading = false;
      _songs = const [];
    } else if (oldWidget.requestKey != widget.requestKey) {
      _generation++;
      _songs = const [];
      _loading = false;
      _open = false;
      // Do not use a newly switched account or preference for network work
      // until the person deliberately reopens their seasonal shelf.
    }
  }

  Future<void> _load() async {
    final request = ++_generation;
    setState(() {
      _loading = true;
      _songs = const [];
    });
    List<Song> songs = const [];
    try {
      songs = await widget.load();
    } catch (_) {
      // Empty state with retry is intentionally honest.
    }
    if (!mounted || request != _generation || !_open) return;
    setState(() {
      _songs = List.unmodifiable(songs);
      _loading = false;
    });
  }

  void _toggle() {
    if (_open) {
      _generation++;
      setState(() {
        _open = false;
        _loading = false;
        _songs = const [];
      });
    } else {
      setState(() => _open = true);
      unawaited(_load());
    }
  }

  @override
  Widget build(BuildContext context) {
    final songs = _songs.where(widget.isEligible).toList(growable: false);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ActionChip(
            key: const ValueKey('seasonal-special-chip'),
            avatar: Icon(widget.kind == SeasonalShelfKind.christmas
                ? Icons.ac_unit : Icons.celebration_outlined),
            label: Text(widget.kind.title),
            tooltip: _open ? 'Close seasonal songs' : 'Open seasonal songs',
            onPressed: _toggle,
          ),
          if (_open)
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: LinearProgressIndicator(),
              )
            else if (songs.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    const Expanded(child: Text(
                      'No matching seasonal songs right now.',
                      style: TextStyle(color: Colors.white70),
                    )),
                    TextButton(onPressed: _load, child: const Text('Retry')),
                  ],
                ),
              )
            else
              for (final song in songs)
                widget.songRow(context, song, songs),
        ],
      ),
    );
  }
}

/// Add this one widget to Appearance. Value and save handling stay separate
/// from the animation or shelf, allowing the integrator to merge it without
/// touching unrelated Settings controls.
class SeasonalExperienceSwitch extends StatelessWidget {
  const SeasonalExperienceSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final prefs = AppPreferences.instance;
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) => SwitchListTile(
        key: const ValueKey('seasonal-experience-switch'),
        secondary: const Icon(Icons.ac_unit),
        title: const Text('Seasonal experience'),
        subtitle: const Text(
          'Christmas and New Year decorations and special music each year.'),
        value: prefs.seasonalExperience,
        onChanged: (value) async {
          await prefs.setSeasonalExperience(value);
          if (context.mounted && prefs.saveError != null) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(content: Text(prefs.saveError!)),
            );
          }
        },
      ),
    );
  }
}
