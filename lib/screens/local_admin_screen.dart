import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/diagnostics.dart';
import '../services/listening_context.dart';
import '../services/weather_atmosphere.dart';
import 'gemini_activity_screen.dart';

class LocalAdminTile extends StatelessWidget {
  const LocalAdminTile({super.key});

  static bool get available =>
      kDebugMode && !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> _unlock(BuildContext context) async {
    const channel = MethodChannel('com.soulstream.app/local_audio');
    var trusted = false;
    try {
      trusted = await channel.invokeMethod<bool>('unlockLocalAdmin') == true;
    } on PlatformException {
      trusted = false;
    } on MissingPluginException {
      trusted = false;
    }
    if (!context.mounted) return;
    if (!trusted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Admin access requires your Android screen lock.')),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const _LocalAdminScreen()),
    );
  }

  @override
  Widget build(BuildContext context) => ListTile(
        leading: const Icon(Icons.admin_panel_settings_outlined),
        title: const Text('Admin'),
        subtitle: const Text('Device and app diagnostics'),
        onTap: () => _unlock(context),
      );
}

class _LocalAdminScreen extends StatelessWidget {
  const _LocalAdminScreen();

  @override
  Widget build(BuildContext context) {
    final listening = ListeningContext.instance;
    final weather = WeatherAtmosphere.instance.effectiveWeather();
    return Scaffold(
      appBar: AppBar(title: const Text('Admin')),
      body: ListView(
        children: [
          FutureBuilder(
            future: listening.device(),
            builder: (context, snapshot) {
              final device = snapshot.data;
              return ListTile(
                title: const Text('This installation'),
                subtitle: Text([
                  Diagnostics.report(device?['androidApi'] as int?),
                  if (device?['output'] case final String output) output,
                  if (device?['powerSaver'] == true) 'Battery Saver on',
                  listening.hasAiBackend
                      ? 'Soul server configured'
                      : 'Soul server unavailable',
                ].join('\n')),
              );
            },
          ),
          if (weather != null && weather.metrics.isNotEmpty)
            ListTile(
              title: const Text('Environmental readings'),
              subtitle: Text([
                for (final entry in weather.metrics.entries)
                  '${entry.key.label} · ${entry.key.format(entry.value)}',
              ].join('\n')),
            ),
          ListTile(
            leading: const Icon(Icons.auto_awesome_outlined),
            title: const Text('Gemini activity'),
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
