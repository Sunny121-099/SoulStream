import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_update.dart';

/// Searchable compact About page; Settings uses the same footer.
class AboutSoulStreamScreen extends StatelessWidget {
  const AboutSoulStreamScreen({super.key, this.loadVersion = AppUpdate.installedVersion,
    this.openLink = _openExternal});
  final Future<String> Function() loadVersion;
  final Future<bool> Function(Uri) openLink;
  static Future<bool> _openExternal(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
  @override Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(title: const Text('About SoulStream')),
    body: ListView(padding: const EdgeInsets.fromLTRB(16, 20, 16, 175), children: [
      SoulStreamAboutFooter(loadVersion: loadVersion, openLink: openLink),
    ]),
  );
}

/// Compact project links, local installed version and required credits.
class SoulStreamAboutFooter extends StatefulWidget {
  const SoulStreamAboutFooter({super.key, this.loadVersion = AppUpdate.installedVersion,
    this.openLink = AboutSoulStreamScreen._openExternal});
  final Future<String> Function() loadVersion;
  final Future<bool> Function(Uri) openLink;
  @override State<SoulStreamAboutFooter> createState() => _SoulStreamAboutFooterState();
}
class _SoulStreamAboutFooterState extends State<SoulStreamAboutFooter> {
  late final Future<String> _version = widget.loadVersion();
  Future<void> _visit(String url) async {
    try { if (await widget.openLink(Uri.parse(url))) return; } catch (_) {}
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Could not open the link. Please try again.')));
  }

  Widget _link(String label, VoidCallback action) => TextButton(
    style: TextButton.styleFrom(
      foregroundColor: Colors.white,
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 7),
      tapTargetSize: MaterialTapTargetSize.padded,
    ),
    onPressed: action,
    child: Text(label, style: const TextStyle(fontSize: 12, decoration: TextDecoration.underline)),
  );

  @override Widget build(BuildContext context) => FutureBuilder<String>(
    future: _version, builder: (context, snapshot) {
      final version = snapshot.data ?? (snapshot.connectionState == ConnectionState.done ? 'Unavailable' : 'Reading installed version…');
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Text('SoulStream $version',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, color: Colors.white70),
        ),
        Wrap(alignment: WrapAlignment.center, children: [
          _link('GitHub', ()=>_visit('https://github.com/craftedbysunny/SoulStream')),
          _link('Developer', ()=>_visit('https://github.com/craftedbysunny')),
          _link('Report a Bug', ()=>_visit('https://github.com/craftedbysunny/SoulStream/issues/new')),
          _link('Legal', ()=>Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => SoulStreamLegalScreen(
              version: snapshot.data, openLink: widget.openLink),
          ))),
        ]),
      ]);
    },
  );
}

/// Legal notices and source acknowledgements in one place. Provider-specific
/// links required next to displayed lyrics remain in the player.
class SoulStreamLegalScreen extends StatelessWidget {
  const SoulStreamLegalScreen({super.key, this.version, required this.openLink});
  final String? version;
  final Future<bool> Function(Uri) openLink;

  // These are the public source hosts used by the existing provider adapters;
  // the list does not claim any service has granted broader playback rights.
  static const _sources = [
    ('lrc.red', 'https://lrc.red/'),
    ('Unison', 'https://unison.betterlyrics.org/'),
    ('BiniLyrics', 'https://lyrics-api.binimum.org/'),
    ('BetterLyrics', 'https://api.betterlyrics.org/'),
    ('BetterLyrics Portato', 'https://lyrics-api.boidu.dev/'),
    ('LyricsPlus', 'https://lyricsplus.binimum.org/'),
    ('YouTube captions', 'https://www.youtube.com/'),
    ('YouTube Music', 'https://music.youtube.com/'),
    ('KuGou', 'https://lyrics.kugou.com/'),
    ('LRCLIB', 'https://lrclib.net/'),
    ('Genius', 'https://genius.com/'),
  ];

  Future<void> _visit(BuildContext context, String url) async {
    try {
      if (await openLink(Uri.parse(url))) return;
    } catch (_) {}
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Could not open the source. Please try again.'),
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Legal')),
    body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 175),
      children: [
        ListTile(
          title: const Text('Open-source licenses'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => showLicensePage(context: context,
            applicationName: 'SoulStream', applicationVersion: version),
        ),
        const Divider(),
        const Text('Lyrics sources', style: TextStyle(
          fontSize: 19, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const Text('Thanks to the lyric providers and their contributors. '
          'When a source requires a link alongside its lyrics, the lyric '
          'view displays that credit as well.'),
        for (final (name, url) in _sources)
          ListTile(title: Text(name), subtitle: Text(Uri.parse(url).host),
            trailing: const Icon(Icons.open_in_new_rounded),
            onTap: () => _visit(context, url)),
      ],
    ),
  );
}
