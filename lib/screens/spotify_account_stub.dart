import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> resumeSpotifyBrowserSignIn(BuildContext context) async {}

class SpotifyAccountTile extends StatelessWidget {
  const SpotifyAccountTile({super.key});

  @override
  Widget build(BuildContext context) => ListTile(
        leading: const Icon(Icons.graphic_eq_rounded),
        title: const Text('Open Spotify'),
        onTap: () => launchUrl(Uri.https('open.spotify.com')),
      );
}
