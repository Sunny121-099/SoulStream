import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/listening_context.dart';

/// Opt-in local session diagnostics. Only explicit search/chat input and query,
/// plus request outcome; no previous conversations, credentials or account data.
class SoulAiActivityScreen extends StatelessWidget {
  const SoulAiActivityScreen({super.key, required this.listening});
  final ListeningContext listening;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<GeminiActivity>(
      valueListenable: listening.geminiActivity,
      builder: (context, activity, _) {
        final entries = activity.exchanges.where((e) => e.action != 'diagnostics');
        return Scaffold(
          appBar: AppBar(title: const Text('Soul AI activity'), actions: [
            IconButton(
              tooltip: 'Clear activity',
              onPressed: activity.exchanges.isEmpty ? null : () =>
                listening.recordGeminiActivity(activity.recording, includeDiagnostics: false),
              icon: const Icon(Icons.delete_outline),
            ),
          ]),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SwitchListTile(
                title: const Text('Record Soul AI activity'),
                subtitle: const Text('Off by default. Entries are kept on this device for this app session only.'),
                value: activity.recording,
                onChanged: !listening.hasAiBackend ? null : (value) =>
                  listening.recordGeminiActivity(value, includeDiagnostics: false),
              ),
              if (entries.isEmpty)
                ListTile(title: Text(!listening.hasAiBackend
                    ? 'This build has no Soul AI server configured.'
                    : !activity.recording
                        ? 'Turn on recording to check new searches and errors.'
                        : 'No new requests recorded yet.')),
              for (final entry in entries)
                _ActivityRow(entry: entry),
            ],
          ),
        );
      },
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.entry});
  final GeminiExchange entry;

  @override
  Widget build(BuildContext context) {
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(entry.startedAt),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
    final status = entry.requestStatus.outcome == SoulAiOutcome.success && entry.reply == null
        ? 'No usable result' : entry.requestStatus.label;
    final fields = jsonDecode(entry.sent) as Map<String, dynamic>;
    final input = entry.action == 'search' || entry.action == 'chat'
        ? fields['request'] : null;
    final query = fields['query'];
    return ListTile(
      title: Text(switch (entry.action) {
        'search' => 'Music search',
        'chat' => 'Soul AI chat',
        _ => 'Recommendations',
      }),
      subtitle: Text([
        '$time · $status',
        if (input is String && input.isNotEmpty) 'Asked: $input',
        if (query is String && query.isNotEmpty && query != input)
          'Search: $query',
      ].join('\n')),
      isThreeLine: input is String && input.isNotEmpty,
    );
  }
}
