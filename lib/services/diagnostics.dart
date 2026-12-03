enum DiagnosticEvent {
  playback('Playback failures'),
  download('Download failures'),
  recommendations('Home feed failures');

  const DiagnosticEvent(this.label);
  final String label;
}

class Diagnostics {
  static final _counts = <DiagnosticEvent, int>{};

  static void record(DiagnosticEvent event) =>
      _counts.update(event, (count) => count + 1, ifAbsent: () => 1);

  static Map<String, int> get counts => {
        for (final event in DiagnosticEvent.values)
          event.name: (_counts[event] ?? 0).clamp(0, 1000000),
      };

  static String report(int? androidApi) {
    return [
      if (androidApi != null) 'Android API $androidApi',
      for (final event in DiagnosticEvent.values)
        '${event.label}: ${_counts[event] ?? 0}',
    ].join('\n');
  }
}
