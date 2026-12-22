import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_update.dart';

/// About and developer links. No remote request is made until a link is tapped.
class AboutSoulStreamScreen extends StatefulWidget {
  const AboutSoulStreamScreen({
    super.key,
    this.loadVersion = AppUpdate.installedVersion,
    this.openLink = _openExternal,
  });

  final Future<String> Function() loadVersion;
  final Future<bool> Function(Uri) openLink;

  static Future<bool> _openExternal(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  @override
  State<AboutSoulStreamScreen> createState() => _AboutSoulStreamScreenState();
}

class _AboutSoulStreamScreenState extends State<AboutSoulStreamScreen> {
  late final Future<String> _version = widget.loadVersion();

  Future<void> _visit(String path, {String? fragment}) async {
    final uri = Uri.https('github.com', path).replace(fragment: fragment);
    try {
      if (await widget.openLink(uri)) return;
    } catch (_) {
      // The user can retry if no browser is currently available.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open GitHub. Please try again.')),
    );
  }

  Widget _link({
    required IconData icon,
    required String title,
    required String subtitle,
    required String path,
    String? fragment,
  }) =>
      ListTile(
        leading: Icon(icon, color: Colors.white70),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        subtitle: Text(subtitle, style: const TextStyle(color: Colors.white60)),
        trailing: const Icon(Icons.open_in_new_rounded, color: Colors.white54),
        onTap: () => _visit(path, fragment: fragment),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: const Text('About SoulStream'),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 175),
          children: [
            Card(
              color: const Color(0xFF16161B),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Meet the Developer',
                        style: TextStyle(color: Colors.white70, fontSize: 16)),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const CircleAvatar(
                          radius: 30,
                          backgroundColor: Color(0xFF34343C),
                          child: Icon(Icons.person_outline_rounded,
                              size: 32, color: Colors.white),
                        ),
                        const SizedBox(width: 16),
                        const Expanded(child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Sunny Das',
                                style: TextStyle(color: Colors.white,
                                    fontSize: 25, fontWeight: FontWeight.w700)),
                            Text('Creator & Developer',
                                style: TextStyle(color: Colors.white70,
                                    fontSize: 14)),
                          ],
                        )),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text('Music discovery shaped by how you listen.',
                        style: TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              color: const Color(0xFF16161B),
              child: Column(
                children: [
                  _link(icon: Icons.code_rounded, title: 'GitHub profile',
                      subtitle: 'Sunny121-099', path: '/Sunny121-099'),
                  const Divider(height: 1, color: Colors.white12),
                  _link(icon: Icons.folder_open_rounded,
                      title: 'SoulStream source code',
                      subtitle: 'View the project on GitHub',
                      path: '/Sunny121-099/SoulStream'),
                  const Divider(height: 1, color: Colors.white12),
                  _link(icon: Icons.bug_report_outlined, title: 'Report a bug',
                      subtitle: 'Open a public GitHub issue; avoid sharing private details.',
                      path: '/Sunny121-099/SoulStream/issues/new'),
                  const Divider(height: 1, color: Colors.white12),
                  _link(icon: Icons.privacy_tip_outlined,
                      title: 'Privacy & listening context',
                      subtitle: 'Learn how listening data and context are used',
                      path: '/Sunny121-099/SoulStream',
                      fragment: 'the-listening-experience'),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Card(
              color: const Color(0xFF16161B),
              child: FutureBuilder<String>(
                future: _version,
                builder: (context, snapshot) => ListTile(
                  leading: const Icon(Icons.info_outline,
                      color: Colors.white70),
                  title: const Text('App version',
                      style: TextStyle(color: Colors.white)),
                  subtitle: Text(
                    snapshot.data ??
                        (snapshot.connectionState == ConnectionState.done
                            ? 'Unavailable'
                            : 'Reading installed version…'),
                    style: const TextStyle(color: Colors.white60),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}
