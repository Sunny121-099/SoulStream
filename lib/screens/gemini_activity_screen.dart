import 'dart:convert';

import 'package:flutter/material.dart';

import '../services/listening_context.dart';

class GeminiActivityScreen extends StatelessWidget {
  const GeminiActivityScreen({super.key, required this.listening});

  final ListeningContext listening;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<GeminiActivity>(
      valueListenable: listening.geminiActivity,
      builder: (context, activity, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Gemini activity'),
          actions: [
            IconButton(
              tooltip: 'Clear activity',
              onPressed: activity.exchanges.isEmpty
                  ? null
                  : () => listening.recordGeminiActivity(true),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        body: ListView(
          children: [
            SwitchListTile(
              title: const Text('Record Gemini activity'),
              subtitle: const Text('Kept on this screen for this app session.'),
              value: activity.recording,
              onChanged: listening.hasAiBackend
                  ? listening.recordGeminiActivity
                  : null,
            ),
            if (activity.exchanges.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  !listening.hasAiBackend
                      ? 'This web build needs a configured Soul server.'
                      : !activity.recording
                          ? 'Turn on recording to see new requests.'
                          : !listening.enabled
                              ? 'Turn on Soul recommendations to send Gemini requests.'
                              : 'New recommendations and issue summaries appear here.',
                ),
              ),
            for (final exchange in activity.exchanges)
              _ExchangeTile(
                  key: ObjectKey(exchange.startedAt), exchange: exchange),
          ],
        ),
      ),
    );
  }
}

class _ExchangeTile extends StatelessWidget {
  const _ExchangeTile({super.key, required this.exchange});

  final GeminiExchange exchange;

  @override
  Widget build(BuildContext context) {
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(exchange.startedAt),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final status = exchange.statusCode;
    final data = jsonDecode(exchange.sent) as Map<String, dynamic>;
    final reply = exchange.reply;
    return ExpansionTile(
      title: Text(switch (exchange.action) {
        'rank' => 'Song recommendations',
        'search' => 'Music search',
        'chat' => 'Soul chat',
        _ => 'Issue report summary',
      }),
      subtitle:
          Text('$time · ${status == null ? 'No response' : 'HTTP $status'}'),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        _detail(context, 'Sent to the SoulStream server',
            const JsonEncoder.withIndent('  ').convert(data)),
        if (exchange.prompt case final prompt?)
          _detail(context, 'Prompt sent to Gemini', prompt),
        _detail(
          context,
          'Result returned to SoulStream',
          switch (reply) {
            List<int> indices => _rankedSongs(data['tracks'] as List, indices),
            String summary when summary.isNotEmpty => summary,
            _ => 'No result returned.',
          },
        ),
        if (exchange.copy case final copy?)
          _detail(context, 'Recommendation copy', copy),
      ],
    );
  }

  static String _rankedSongs(List tracks, List<int> indices) {
    final songs = <String>[];
    for (final index in indices) {
      if (index >= 0 && index < tracks.length) {
        final track = tracks[index] as Map<String, dynamic>;
        songs
            .add('${songs.length + 1}. ${track['title']} — ${track['artist']}');
      }
    }
    return songs.isEmpty ? 'No songs ranked.' : songs.join('\n');
  }

  static Widget _detail(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          SelectableText(value),
        ],
      ),
    );
  }
}
