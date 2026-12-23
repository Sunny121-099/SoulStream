/// An explicit marker from the verified release body; never inferred from
/// ordinary prose, version numbers or the presence of bug fixes.
enum AppReleaseKind { recommended, important, feature }

class AppReleasePresentation {
  const AppReleasePresentation({
    this.notes,
    this.kind = AppReleaseKind.recommended,
    this.summary,
  });

  final String? notes;
  final AppReleaseKind kind;
  final String? summary;
}

const _inputLimit = 12000;
final _unsafeSummary = RegExp(
    r'[\u0000-\u001F\u007F-\u009F\u061C\u200E\u200F\u2028-\u202E\u2066-\u2069<>\[\]`|*~]|https?://|__',
    caseSensitive: false);

/// Optional release-author syntax, placed as the first nonblank line:
/// <!-- soulstream-update: feature | New listening controls -->
/// Only exact important/feature values plus a short plain title are accepted.
/// Absence, malformed metadata and the HEAD fallback remain Recommended.
AppReleasePresentation parseAppReleasePresentation(Object? body) {
  if (body is! String) return const AppReleasePresentation();
  final input = body.runes.take(_inputLimit + 1).toList();
  final boundedText = String.fromCharCodes(input.take(_inputLimit))
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  final firstLine = boundedText
      .split('\n')
      .map((line) => line.trim())
      .firstWhere((line) => line.isNotEmpty, orElse: () => '');
  final marker = RegExp(
      r'^<!-- soulstream-update: (important|feature) \| ([^<>\r\n]+) -->$')
      .firstMatch(firstLine);
  var kind = AppReleaseKind.recommended;
  String? summary;
  if (marker != null &&
      RegExp(r'<!--\s*soulstream-update:').allMatches(boundedText).length == 1) {
    final title = marker[2]!;
    if (title.isNotEmpty &&
        title == title.trim() &&
        title.runes.length <= 80 &&
        !_unsafeSummary.hasMatch(title)) {
      kind = marker[1] == 'important'
          ? AppReleaseKind.important
          : AppReleaseKind.feature;
      summary = title;
    }
  }
  return AppReleasePresentation(
    notes: _formatNotes(input),
    kind: kind,
    summary: summary,
  );
}

/// Plain-text notes only: no linked content is loaded or markup rendered.
String? _formatNotes(List<int> input) {
  const outputLimit = 1600;
  const lineLimit = 12;
  final inputTruncated = input.length > _inputLimit;
  var text = String.fromCharCodes(input.take(_inputLimit))
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]'), '')
      .replaceAll('\t', ' ');
  text = text
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '')
      .replaceAll(RegExp(r'!\[[^\]\n]*\]\([^\)\n]*\)'), '')
      .replaceAllMapped(RegExp(r'\[([^\]\n]+)\]\([^\)\n]*\)'), (match) => match[1]!)
      .replaceAll(RegExp(r'<[^>\n]{1,300}>'), '')
      .replaceAll(RegExp(r'https?://[^\s<>\]]+'), '');
  final lines = <String>[];
  var truncated = inputTruncated;
  for (final rawLine in text.split('\n')) {
    var line = rawLine.trim();
    if (line.startsWith('<!--') ||
        line.startsWith('soulstream-update:') ||
        line.startsWith('```') ||
        line.startsWith('~~~')) {
      continue;
    }
    line = line
        .replaceFirst(RegExp(r'^#{1,6}\s+'), '')
        .replaceFirst(RegExp(r'^[-*+]\s+'), '• ')
        .replaceAll('**', '')
        .replaceAll('__', '')
        .replaceAll('`', '')
        .trim();
    if (line.isEmpty || line == '•') continue;
    if (lines.length == lineLimit) {
      truncated = true;
      break;
    }
    lines.add(line);
  }
  if (lines.isEmpty) return null;
  final result = lines.join('\n').runes.take(outputLimit + 1).toList();
  truncated = truncated || result.length > outputLimit;
  return truncated
      ? '${String.fromCharCodes(result.take(outputLimit - 1)).trimRight()}…'
      : String.fromCharCodes(result);
}
