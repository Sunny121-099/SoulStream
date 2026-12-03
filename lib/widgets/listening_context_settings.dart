import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../screens/gemini_activity_screen.dart';
import '../services/diagnostics.dart';
import '../services/listening_context.dart';
import 'auto_moods_control.dart';

class ListeningContextSettings extends StatelessWidget {
  const ListeningContextSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final listening = ListeningContext.instance;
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
                'Send approximate location to Open-Meteo while SoulStream is open.'),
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
          ListTile(
            leading: const Icon(Icons.auto_awesome_outlined),
            title: const Text('Gemini activity'),
            subtitle: const Text('See what SoulStream sends and receives.'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => GeminiActivityScreen(listening: listening),
              ),
            ),
          ),
          ListTile(
            title: const Text('Review an issue report'),
            subtitle: const Text(
                'Preview recent failure counts before opening GitHub.'),
            onTap: () => _reviewReport(context, listening),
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
      builder: (dialog) => AlertDialog(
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

  Future<void> _reviewReport(
      BuildContext context, ListeningContext listening) async {
    final info = await listening.device();
    final report = Diagnostics.report(info['androidApi'] as int?);
    var summary = '';
    if (!context.mounted) return;
    final open = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (sheet, update) {
        return AlertDialog(
          title: const Text('Issue report preview'),
          content: SingleChildScrollView(
              child: SelectableText(
            '${summary.isEmpty ? '' : '$summary\n\n'}$report',
          )),
          actions: [
            if (listening.enabled && listening.hasAiBackend && summary.isEmpty)
              TextButton(
                onPressed: () async {
                  final draft = await listening.summarizeDiagnostics();
                  if (sheet.mounted && draft != null) {
                    update(() =>
                        summary = String.fromCharCodes(draft.runes.take(280)));
                  }
                },
                child: const Text('Summarize with Gemini'),
              ),
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Open GitHub draft')),
          ],
        );
      }),
    );
    if (open != true) return;
    final url = Uri.https('github.com', '/Sunny121-099/SoulStream/issues/new', {
      'title': 'SoulStream issue report',
      'body':
          '${summary.isEmpty ? '' : '$summary\n\n'}$report\n\nWhat happened?\n',
    });
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }
}
