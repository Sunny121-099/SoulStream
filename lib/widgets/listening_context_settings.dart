import 'dart:async';

import 'package:flutter/material.dart';
import 'glass_overlays.dart';

import '../services/listening_context.dart';
import 'auto_moods_control.dart';

class ListeningContextSettings extends StatefulWidget {
  const ListeningContextSettings({super.key, this.listening});

  final ListeningContext? listening;

  @override
  State<ListeningContextSettings> createState() => _ListeningContextSettingsState();
}

class _ListeningContextSettingsState extends State<ListeningContextSettings>
    with WidgetsBindingObserver {
  ListeningContext get listening => widget.listening ?? ListeningContext.instance;

  Future<void> _refreshPermission() async {
    final current = listening;
    await current.ready;
    if (mounted && identical(current, listening)) {
      await current.refreshLocationPermission();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Permission may have been granted on another tab since startup.
    unawaited(_refreshPermission());
  }

  @override
  void didUpdateWidget(covariant ListeningContextSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.listening, widget.listening)) {
      unawaited(_refreshPermission());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refreshPermission());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: listening,
      builder: (context, _) => Column(
        children: [
          SwitchListTile(
            title: const Text('Soul recommendations'),
            subtitle: const Text(
                'Use time and audio output to rank picks from your favorite artists.'),
            value: listening.enabled,
            onChanged: (_) => toggleAutoMoods(context),
          ),
          SwitchListTile(
            title: const Text('Weather, air quality and terrain'),
            subtitle: const Text(
                'Send approximate location to Open-Meteo for weather and CAMS air quality while SoulStream is open.'),
            value: listening.useLocation,
            onChanged: listening.enabled
                ? (value) async {
                    final ok = await listening.setUseLocation(value);
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text(
                              'Location access is needed for weather picks.')));
                    }
                  }
                : null,
          ),
          ListTile(
            title: const Text('Favorite artists for Soul'),
            subtitle: Text(listening.preferredArtists.isEmpty
                ? 'Add artists from any music service.'
                : listening.preferredArtists.join(', ')),
            onTap: () => _editArtists(context, listening),
          ),
        ],
      ),
    );
  }

  Future<void> _editArtists(
      BuildContext context, ListeningContext listening) async {
    var value = listening.preferredArtists.join(', ');
    final artists = await showDialog<String>(
      context: context,
      builder: (dialog) => SoulGlassAlertDialog(
        title: const Text('Favorite artists for Soul'),
        content: TextFormField(
          initialValue: value,
          maxLength: 320,
          maxLines: 2,
          decoration: const InputDecoration(
            helperText: 'Separate up to four artists with commas.',
            helperMaxLines: 2,
          ),
          onChanged: (text) => value = text,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, value),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (artists != null) await listening.setPreferredArtists(artists);
  }
}
