import 'package:flutter/material.dart';
import 'glass_overlays.dart';

import '../services/listening_context.dart';

Future<void> toggleAutoMoods(BuildContext context) async {
  final listening = ListeningContext.instance;
  await listening.ready;
  if (!context.mounted) return;
  if (listening.enabled) {
    await listening.setEnabled(false);
    return;
  }
  final withLocation = await showDialog<bool>(
    context: context,
    builder: (dialog) => SoulGlassAlertDialog(
      title: const Text('Turn on Soul recommendations?'),
      content: const Text(
        'SoulStream uses the time of day and audio output to find songs. '
        'With personalized recommendations on, it also uses favorites and listening history. '
        'When AI is available, Gemini receives candidate songs, favorite artists and broad listening context. '
        'Weather mode shares approximate location with Open-Meteo for local weather and air quality.',
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel')),
        TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Skip weather')),
        FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Include weather')),
      ],
    ),
  );
  if (withLocation != null) {
    await listening.startAutoMoods(withLocation: withLocation);
  }
}

class AutoMoodsControl extends StatelessWidget {
  const AutoMoodsControl({super.key});

  @override
  Widget build(BuildContext context) {
    final listening = ListeningContext.instance;
    return ListenableBuilder(
      listenable: listening,
      builder: (context, _) => FilterChip(
        avatar: const Icon(Icons.auto_awesome_outlined, size: 17),
        label: const Text('Soul recommendations'),
        selected: listening.enabled,
        onSelected: (_) => toggleAutoMoods(context),
      ),
    );
  }
}
