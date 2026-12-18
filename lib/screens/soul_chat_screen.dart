import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import '../services/ai_catalog_policy.dart';
import '../services/listening_context.dart';
import '../services/player_manager.dart';
import '../services/youtube_api_service.dart';
import '../widgets/song_tile.dart';
import '../widgets/soulstream_logo.dart';

typedef _MusicTurn = ({
  String request,
  String? reply,
  String? query,
  List<Song> songs,
});

class SoulChatScreen extends StatefulWidget {
  const SoulChatScreen({super.key});

  static void open(BuildContext context) {
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => const SoulChatScreen()),
    );
  }

  @override
  State<SoulChatScreen> createState() => _SoulChatScreenState();
}

class _SoulChatScreenState extends State<SoulChatScreen> {
  final _soul = ListeningContext.instance;
  final _player = PlayerManager();
  final _catalog = YouTubeApiService();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _turns = <_MusicTurn>[];

  bool get _waiting => _turns.isNotEmpty && _turns.last.reply == null;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final history = prefs.getStringList('soul_chat_history');
      if (history != null) {
        setState(() {
          _turns.addAll(history.map((json) {
            final map = jsonDecode(json);
            return (
              request: map['request'] as String,
              reply: map['reply'] as String?,
              query: map['query'] as String?,
              songs: (map['songs'] as List?)
                      ?.map((s) => Song.fromJson(Map<String, dynamic>.from(s)))
                      .where(AiCatalogPolicy.allowsSong)
                      .toList() ??
                  [],
            );
          }));
        });
      }
    } catch (_) {}
  }

  Future<void> _saveHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        'soul_chat_history',
        _turns.map((t) => jsonEncode({
          'request': t.request,
          'reply': t.reply,
          'query': t.query,
          'songs': t.songs.map((s) => s.toJson()).toList(),
        })).toList(),
      );
    } catch (_) {}
  }

  Future<void> _send(String value) async {
    final message = String.fromCharCodes(value.trim().runes.take(240));
    if (message.isEmpty || _waiting) return;

    final previous = _turns.skip(_turns.length > 3 ? _turns.length - 3 : 0);
    final messages = previous.map((turn) => turn.request).toList();
    final lastQuery =
        previous.map((turn) => turn.query).whereType<String>().lastOrNull;
    setState(() {
      _input.clear();
      _turns.add((request: message, reply: null, query: null, songs: []));
    });
    _scrollToLatest();

    var songs = <Song>[];
    String? query;
    String reply;
    try {
      final answer = await _soul.chatAboutMusic(
        message,
        artists: {
          if (_player.personalizedRecommendations) ...[
            ..._soul.preferredArtists,
            for (final song in _player.mostPlayedLovedSongs) song.artist,
          ],
        },
        previous: messages,
        lastQuery: lastQuery,
      );
      if (!mounted) return;
      query = answer?.query ?? message;
      if (query.isEmpty) {
        reply = answer!.text;
      } else {
        final matches = await _catalog.searchCatalog(query);
        songs = matches.items.take(5).map((item) => item.toSong()).toList();
        reply = songs.isEmpty
            ? matches.error == null
                ? 'I couldn’t find a playable match. Try an artist, language, or mood.'
                : 'YouTube Music didn’t load. Send your message again to retry.'
            : answer?.text ??
                (_soul.enabled
                    ? 'Soul AI couldn’t connect. Here are some matches from YouTube Music.'
                    : 'Here are some matches from YouTube Music.');
      }
    } catch (_) {
      reply = 'I couldn’t load recommendations this time. Try again.';
    }
    if (!mounted) return;
    setState(() => _turns[_turns.length - 1] = (
          request: message,
          reply: reply,
          query: query,
          songs: songs,
        ));
    _saveHistory();
    _scrollToLatest();
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            SoulStreamLogo(size: 32, showBackdrop: false),
            SizedBox(width: 10),
            Text('Soul AI'),
          ],
        ),
        actions: [
          ListenableBuilder(
            listenable: _player,
            builder: (context, _) {
              if (_player.currentSong == null) return const SizedBox.shrink();
              return IconButton(
                tooltip: _player.isPlaying ? 'Pause music' : 'Resume music',
                onPressed: _player.togglePlayPause,
                icon: Icon(_player.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 660),
            child: Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    itemCount: _turns.length + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return _bubble(
                          'What are you in the mood for? Tell me what you’re doing or name a song you love.',
                          colors.surfaceContainer,
                        );
                      }
                      final turn = _turns[index - 1];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _bubble(turn.request, colors.primaryContainer,
                              fromListener: true),
                          _bubble(turn.reply ?? 'Finding your music…',
                              colors.surfaceContainer),
                          if (turn.songs.isNotEmpty)
                            ListenableBuilder(
                              listenable: _player,
                              builder: (context, _) => Column(
                                children: [
                                  for (final song in turn.songs)
                                    SongTile(
                                        song: song,
                                        queue: turn.songs,
                                        playerManager: _player),
                                ],
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                ListenableBuilder(
                  listenable: _soul,
                  builder: (context, _) => _soul.enabled || !_soul.hasAiBackend
                      ? const SizedBox.shrink()
                      : TextButton(
                          onPressed: () => _soul.setEnabled(true),
                          child: const Text('Enable Soul AI'),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 12, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _input,
                          maxLength: 240,
                          textInputAction: TextInputAction.send,
                          onSubmitted: _send,
                          decoration: InputDecoration(
                            hintText: 'Ask for music',
                            counterText: '',
                            filled: true,
                            fillColor: colors.surfaceContainer,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filled(
                        tooltip: 'Send message',
                        onPressed: _waiting
                            ? null
                            : () => unawaited(_send(_input.text)),
                        icon: const Icon(Icons.arrow_upward_rounded),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bubble(String text, Color color, {bool fromListener = false}) {
    return Align(
      alignment: fromListener
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: FractionallySizedBox(
        widthFactor: 0.85,
        alignment: fromListener
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: Align(
          alignment: fromListener
              ? AlignmentDirectional.centerEnd
              : AlignmentDirectional.centerStart,
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: color,
            ),
            child: Text(text),
          ),
        ),
      ),
    );
  }
}
