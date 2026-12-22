import 'package:flutter/material.dart';

import '../services/disliked_tracks.dart';

class HiddenRecommendationsScreen extends StatelessWidget {
  const HiddenRecommendationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = DislikedTracks.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('Hidden recommendations')),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 175),
          children: [
            const Text('These recordings won’t appear in automatic recommendations on this device. Downloads, history and manually chosen songs are unchanged.'),
            const SizedBox(height: 12),
            if (store.entries.isEmpty)
              const ListTile(title: Text('No hidden recordings')),
            for (final row in store.entries)
              ListTile(
                title: Text(row.title),
                subtitle: Text(row.artist),
                trailing: IconButton(
                  tooltip: 'Recommend this song again',
                  icon: const Icon(Icons.thumb_down_alt_rounded),
                  onPressed: () async {
                    final restored = await store.unhide(row.key);
                    if (!restored && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Could not save choice. Try again.')));
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
