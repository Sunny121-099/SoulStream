import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/apple_music_service.dart';

class AppleMusicSearchScreen extends StatefulWidget {
  const AppleMusicSearchScreen({super.key});

  @override
  State<AppleMusicSearchScreen> createState() => _AppleMusicSearchScreenState();
}

class _AppleMusicSearchScreenState extends State<AppleMusicSearchScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  final _controller = TextEditingController();
  Timer? _debounce;
  String _country = 'IN';
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _results = [];
  List<String> _recent = [];

  static const _entities = ['song', 'album', 'musicArtist'];
  static const _recentKey = 'apple_music_recent_searches';

  @override
  void initState() {
    super.initState();
    _loadRecent();
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging && _controller.text.trim().isNotEmpty) {
        _search(_controller.text.trim());
      }
    });
  }

  Future<void> _loadRecent() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _recent = prefs.getStringList(_recentKey) ?? []);
  }

  Future<void> _saveRecent(String q) async {
    final prefs = await SharedPreferences.getInstance();
    _recent = [q, ..._recent.where((e) => e != q)].take(10).toList();
    await prefs.setStringList(_recentKey, _recent);
    if (mounted) setState(() {});
  }

  Future<void> _search(String query) async {
    if (query.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await AppleMusicService.search(
        query,
        _entities[_tabs.index],
        _country,
      );
      if (!mounted) return;
      setState(() => _results = results);
      _saveRecent(query);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Failed: $e\nCheck internet connection.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      if (value.trim().isNotEmpty) _search(value.trim());
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Apple Music Metadata'),
        actions: [
          DropdownButton<String>(
            value: _country,
            underline: const SizedBox(),
            items: ['IN', 'US', 'GB', 'JP']
                .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                .toList(),
            onChanged: (v) {
              if (v == null) return;
              setState(() => _country = v);
              if (_controller.text.trim().isNotEmpty) {
                _search(_controller.text.trim());
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.data_object),
            tooltip: 'Copy all results as JSON',
            onPressed: _results.isEmpty
                ? null
                : () {
                    Clipboard.setData(
                      ClipboardData(
                        text: const JsonEncoder.withIndent('  ')
                            .convert(_results),
                      ),
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('JSON copied')),
                    );
                  },
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Songs'),
            Tab(text: 'Albums'),
            Tab(text: 'Artists'),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _controller,
              onChanged: _onChanged,
              onSubmitted: _search,
              decoration: InputDecoration(
                hintText: 'Search Arijit Singh, Midnights...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          if (_results.isEmpty && !_loading && _recent.isNotEmpty)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: _recent
                    .map(
                      (r) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          label: Text(r),
                          onPressed: () {
                            _controller.text = r;
                            _search(r);
                          },
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Text(_error!));
    if (_results.isEmpty) {
      return const Center(child: Text('Search songs, albums or artists'));
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 110),
      itemCount: _results.length,
      itemBuilder: (context, i) {
        final item = _results[i];
        final title = item['trackName'] ??
            item['collectionName'] ??
            item['artistName'] ??
            'Unknown';
        final subtitle = [
          item['artistName'],
          item['collectionName'],
          item['primaryGenreName'],
        ].whereType<String>().toSet().join(' • ');
        return ListTile(
          leading: item['artworkUrl100'] != null
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.network(
                    item['artworkUrl100'],
                    width: 52,
                    height: 52,
                    fit: BoxFit.cover,
                  ),
                )
              : const CircleAvatar(child: Icon(Icons.person)),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle:
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Text(appleMusicDurationText(item['trackTimeMillis'])),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) =>
                  AppleMusicDetailScreen(item: item, country: _country),
            ),
          ),
        );
      },
    );
  }
}

class AppleMusicDetailScreen extends StatefulWidget {
  const AppleMusicDetailScreen({
    super.key,
    required this.item,
    required this.country,
  });

  final Map<String, dynamic> item;
  final String country;

  @override
  State<AppleMusicDetailScreen> createState() => _AppleMusicDetailScreenState();
}

class _AppleMusicDetailScreenState extends State<AppleMusicDetailScreen> {
  final _player = AudioPlayer();
  bool _playing = false;
  List<Map<String, dynamic>> _related = [];

  Map<String, dynamic> get item => widget.item;
  bool get isSong => item['wrapperType'] == 'track';
  bool get isAlbum => item['wrapperType'] == 'collection';
  bool get isArtist => item['wrapperType'] == 'artist';

  @override
  void initState() {
    super.initState();
    _loadRelated();
  }

  Future<void> _loadRelated() async {
    try {
      if (isAlbum && item['collectionId'] is int) {
        final r = await AppleMusicService.lookup(
          item['collectionId'] as int,
          'song',
          widget.country,
        );
        _related = r.skip(1).toList()
          ..sort(
            (a, b) =>
                ((a['trackNumber'] as int?) ?? 0)
                    .compareTo((b['trackNumber'] as int?) ?? 0),
          );
      } else if (isArtist && item['artistId'] is int) {
        final r = await AppleMusicService.lookup(
          item['artistId'] as int,
          'album',
          widget.country,
        );
        _related = r.skip(1).toList();
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _togglePreview() async {
    final url = item['previewUrl'] as String?;
    if (url == null) return;
    if (_playing) {
      await _player.pause();
    } else {
      await _player.setUrl(url);
      await _player.play();
    }
    if (mounted) setState(() => _playing = !_playing);
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = item['trackName'] ??
        item['collectionName'] ??
        item['artistName'] ??
        'Details';
    final link = item['trackViewUrl'] ??
        item['collectionViewUrl'] ??
        item['artistLinkUrl'];

    return Scaffold(
      appBar: AppBar(
        title: Text('$title'),
        actions: [
          IconButton(
            icon: const Icon(Icons.data_object),
            tooltip: 'View JSON',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => AppleMusicJsonScreen(data: item),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
        children: [
          if (item['artworkUrl100'] != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.network(
                appleMusicBigArt(item['artworkUrl100'] as String?),
                height: 320,
                fit: BoxFit.cover,
              ),
            ),
          const SizedBox(height: 16),
          Text('$title', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          _row('Artist', item['artistName']),
          _row('Album', item['collectionName']),
          _row('Genre', item['primaryGenreName']),
          _row('Release', (item['releaseDate'] as String?)?.split('T').first),
          _row('Duration', appleMusicDurationText(item['trackTimeMillis'])),
          _row('Tracks', item['trackCount']?.toString()),
          const SizedBox(height: 16),
          if (isSong && item['previewUrl'] != null)
            FilledButton.icon(
              onPressed: _togglePreview,
              icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
              label: Text(_playing ? 'Pause preview' : 'Play 30s preview'),
            ),
          if (link != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => launchUrl(
                Uri.parse('$link'),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open in Apple Music'),
            ),
          ],
          if (_related.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(
              isAlbum ? 'Track list' : 'Albums',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            ..._related.map(
              (r) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: r['artworkUrl100'] != null
                    ? Image.network(
                        r['artworkUrl100'],
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                      )
                    : null,
                title: Text(r['trackName'] ?? r['collectionName'] ?? ''),
                subtitle: Text(
                  '${r['artistName'] ?? ''} ${appleMusicDurationText(r['trackTimeMillis'])}',
                ),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        AppleMusicDetailScreen(item: r, country: widget.country),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(String label, dynamic value) {
    if (value == null || value == '') return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Expanded(child: Text('$value')),
        ],
      ),
    );
  }
}

class AppleMusicJsonScreen extends StatelessWidget {
  const AppleMusicJsonScreen({super.key, required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final json = const JsonEncoder.withIndent('  ').convert(data);
    return Scaffold(
      appBar: AppBar(
        title: const Text('JSON'),
        actions: [
          IconButton(
            icon: const Icon(Icons.copy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: json));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Copied')),
              );
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: SelectableText(
          json,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
        ),
      ),
    );
  }
}
