import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/listening_insights.dart';
import '../services/usage_tracker.dart';

class ListeningDashboardScreen extends StatefulWidget {
  const ListeningDashboardScreen({
    super.key, required this.initialMetric, required this.usage,
    required this.knownPlayCounts,
    this.now,
  });

  final ListeningMetric initialMetric;
  final UsageTracker usage;
  final Map<Song, int> Function() knownPlayCounts;
  final DateTime Function()? now;

  @override
  State<ListeningDashboardScreen> createState() => _ListeningDashboardScreenState();
}

class _ListeningDashboardScreenState extends State<ListeningDashboardScreen> {
  late ListeningMetric _metric = widget.initialMetric;
  ListeningRange _range = ListeningRange.allTime;
  ListeningSnapshot? _lastSnapshot;
  ListeningRange? _lastRange;
  DateTime? _lastDate;
  int _lastPlays = -1, _lastTimeBucket = -1;

  String _metricTitle(ListeningMetric metric) => switch (metric) {
    ListeningMetric.time => 'Listening time',
    ListeningMetric.songs => 'Top songs',
    ListeningMetric.artists => 'Top artists',
    ListeningMetric.albums => 'Top albums',
  };
  String _rangeTitle(ListeningRange range) => switch (range) {
    ListeningRange.today => 'Today',
    ListeningRange.week => 'Last 7 days',
    ListeningRange.month => 'Last 30 days',
    ListeningRange.allTime => 'All time',
  };
  String _date(DateTime date) => '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final usage = widget.usage;
    return Scaffold(
      appBar: AppBar(title: const Text('Your listening experience')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: usage,
          builder: (context, _) {
            final now = widget.now?.call() ?? DateTime.now();
            final date = DateTime(now.year, now.month, now.day);
            // The playback ticker notifies each second. Keep the stopwatch
            // current without rebuilding the full retained ranking on every tick.
            final timeBucket = usage.totalListeningSeconds ~/ 10;
            if (_lastSnapshot == null || _lastRange != _range ||
                _lastDate != date || _lastPlays != usage.totalPlays ||
                _lastTimeBucket != timeBucket) {
              _lastRange = _range;
              _lastDate = date;
              _lastPlays = usage.totalPlays;
              _lastTimeBucket = timeBucket;
              _lastSnapshot = ListeningSnapshot.build(usage.listeningDetails, _range, now,
                knownAllTimePlayCounts: _range == ListeningRange.allTime ? widget.knownPlayCounts() : const {});
            }
            final snapshot = _lastSnapshot!;
            final totalSeconds = switch (_range) {
              ListeningRange.allTime => math.max(snapshot.seconds, usage.totalListeningSeconds),
              ListeningRange.today => math.max(snapshot.seconds, usage.listeningSeconds),
              _ => snapshot.seconds,
            };
            final totalPlays = _range == ListeningRange.allTime
                ? math.max(snapshot.plays, usage.totalPlays)
                : snapshot.plays;
            final rankings = switch (_metric) {
              ListeningMetric.time => const <ListeningRank>[],
              ListeningMetric.songs => snapshot.songs,
              ListeningMetric.artists => snapshot.artists,
              ListeningMetric.albums => snapshot.albums,
            };
            return CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('YOUR PERSONAL MUSIC STORY', style: TextStyle(
                          color: scheme.primary, letterSpacing: 1.4, fontSize: 11,
                          fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        Text(_metricTitle(_metric), style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8, runSpacing: 4,
                          children: [
                            for (final range in ListeningRange.values)
                              ChoiceChip(
                                key: ValueKey('listening_range_${range.name}'),
                                label: Text(_rangeTitle(range)),
                                selected: _range == range,
                                onSelected: (_) => setState(() => _range = range),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6, runSpacing: 2,
                          children: [
                            for (final metric in ListeningMetric.values)
                              FilterChip(
                                key: ValueKey('listening_metric_${metric.name}'),
                                label: Text(_metricTitle(metric)),
                                selected: _metric == metric,
                                onSelected: (_) => setState(() => _metric = metric),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: [
                              scheme.primaryContainer, scheme.secondaryContainer,
                            ]),
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(UsageTracker.formatDurationSeconds(totalSeconds),
                                  key: const Key('listening_total_time'),
                                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w900, color: scheme.onPrimaryContainer)),
                              Text('$totalPlays recorded play starts',
                                  style: TextStyle(color: scheme.onPrimaryContainer)),
                              const SizedBox(height: 10),
                              Text(
                                snapshot.earliest == null
                                  ? 'Detailed time patterns will appear as you listen.'
                                  : 'Detailed records from ${_date(snapshot.earliest!)}',
                                style: TextStyle(color: scheme.onPrimaryContainer),
                              ),
                            ]),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Older versions saved totals and some play counts only. '
                          'Charts and per-track time show retained detailed records from this device, '
                          'not your YouTube Music account history. Counts are recorded starts, not completed songs.',
                          key: const Key('listening_accuracy_note'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 16),
                        if (_metric == ListeningMetric.time) ...[
                          if (snapshot.seconds == 0)
                            const Text('No detailed listening time for this period yet.')
                          else ...[
                            Text('Time of day', style: Theme.of(context).textTheme.titleLarge),
                            const SizedBox(height: 8),
                            _BarChart(values: snapshot.byHour,
                              labels: List.generate(24, (i) => '${i.toString().padLeft(2, '0')}:00'),
                              visibleLabels: const {0, 6, 12, 18, 23}),
                            const SizedBox(height: 10),
                            _PeakHours(hours: snapshot.byHour),
                            const SizedBox(height: 24),
                            Text(_range == ListeningRange.allTime ? 'Recent detailed days' : 'Daily listening',
                                style: Theme.of(context).textTheme.titleLarge),
                            const SizedBox(height: 8),
                            _DayChart(snapshot: snapshot),
                            const SizedBox(height: 24),
                          ],
                        ] else ...[
                          Text('Ranked by recorded play starts', style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 4),
                          if (rankings.isEmpty)
                            const Text('No ranked listening data for this period yet.'),
                        ],
                      ],
                    ),
                  ),
                ),
                if (rankings.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    sliver: SliverList.builder(
                      itemCount: rankings.length,
                      itemBuilder: (context, i) {
                        final rank = rankings[i];
                        final ratio = rankings.first.plays > 0
                            ? (rank.plays / rankings.first.plays).clamp(0.0, 1.0)
                            : 0.0;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 9),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(width: 34, child: Text('${i + 1}',
                                    style: TextStyle(color: scheme.primary, fontWeight: FontWeight.bold))),
                                Expanded(child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(rank.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                    if (rank.subtitle.isNotEmpty) Text(rank.subtitle, style: Theme.of(context).textTheme.bodySmall),
                                    const SizedBox(height: 7),
                                    Text('${rank.plays} plays • ${rank.seconds > 0 ? UsageTracker.formatDurationSeconds(rank.seconds) + ' measured' : 'Time not recorded'}',
                                        style: Theme.of(context).textTheme.bodySmall),
                                    const SizedBox(height: 8),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: LinearProgressIndicator(value: ratio.toDouble(), minHeight: 5),
                                    ),
                                  ],
                                )),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PeakHours extends StatelessWidget {
  const _PeakHours({required this.hours});
  final List<int> hours;

  @override
  Widget build(BuildContext context) {
    final peaks = List<int>.generate(24, (i) => i)
        .where((i) => hours[i] > 0).toList()
        ..sort((a,b) => hours[b].compareTo(hours[a]));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Most active hours', style: Theme.of(context).textTheme.titleSmall),
      for (final h in peaks.take(3))
        Padding(padding: const EdgeInsets.only(top: 4),
          child: Text('${h.toString().padLeft(2, '0')}:00–${((h + 1) % 24).toString().padLeft(2, '0')}:00  •  ${UsageTracker.formatDurationSeconds(hours[h])}')),
    ]);
  }
}

class _DayChart extends StatelessWidget {
  const _DayChart({required this.snapshot});
  final ListeningSnapshot snapshot;
  @override
  Widget build(BuildContext context) {
    final sorted = snapshot.byDay.keys.toList()..sort();
    final days = sorted.skip(math.max(0, sorted.length - 30)).toList();
    return _BarChart(
      values: [for (final day in days) snapshot.byDay[day]!],
      labels: [for (final day in days) '${day.day}/${day.month}'],
      visibleLabels: {0, for (var i = 6; i < days.length; i += 7) i, days.length - 1},
    );
  }
}

class _BarChart extends StatelessWidget {
  const _BarChart({required this.values, required this.labels, required this.visibleLabels});
  final List<int> values;
  final List<String> labels;
  final Set<int> visibleLabels;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maximum = values.fold<int>(0, (max, value) => math.max(max, value));
    if (values.isEmpty || maximum == 0) return const Text('No measured time yet.');
    return SizedBox(
      height: 148,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < values.length; i++)
          Expanded(
            child: Tooltip(
              message: '${labels[i]}: ${UsageTracker.formatDurationSeconds(values[i])}',
              child: Semantics(
                label: '${labels[i]}: ${UsageTracker.formatDurationSeconds(values[i])}',
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Container(
                    height: math.max(2.0, 108.0 * values[i] / maximum),
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      color: values[i] > 0 ? scheme.primary : scheme.outlineVariant,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                    ),
                  ),
                  SizedBox(
                    height: 30,
                    child: visibleLabels.contains(i)
                      ? RotatedBox(quarterTurns: 3, child: Text(labels[i],
                          maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(fontSize: 9)))
                      : null,
                  ),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}
