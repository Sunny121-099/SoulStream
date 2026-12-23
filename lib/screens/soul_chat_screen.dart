import 'dart:async';

import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/ai_catalog_policy.dart';
import '../services/listening_context.dart';
import '../services/player_manager.dart';
import '../services/soul_chat_history.dart';
import '../services/youtube_api_service.dart';
import '../widgets/song_tile.dart';
import '../widgets/soulstream_logo.dart';

class SoulChatScreen extends StatefulWidget {
  const SoulChatScreen({super.key, this.listening, this.searchCatalog});

  /// Optional dependencies for deterministic, real widget tests.
  final ListeningContext? listening;
  final Future<YouTubeSearchResult> Function(String query)? searchCatalog;

  static void open(BuildContext context) {
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => const SoulChatScreen()),
    );
  }

  @override
  State<SoulChatScreen> createState() => _SoulChatScreenState();
}

class _SoulChatScreenState extends State<SoulChatScreen> {
  late final _soul = widget.listening ?? ListeningContext.instance;
  final _player = PlayerManager();
  late final _searchCatalog = widget.searchCatalog ?? YouTubeApiService().searchCatalog;
  final _store = SoulChatStore();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _conversations = <SoulConversation>[];
  final _inFlight = <String>{};
  String? _selectedId;
  bool _loaded = false;
  bool _loadFailed = false;
  bool _saveFailed = false;
  bool _showJump = false;
  int _serial = 0;

  SoulConversation? get _active =>
      _conversations.where((chat) => chat.id == _selectedId).firstOrNull;
  List<SoulChatTurn> get _turns => _active?.turns ?? const [];
  bool get _waiting => _inFlight.contains(_selectedId);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    unawaited(_loadHistory());
  }

  SoulConversation _blank() => SoulConversation(
    id: '${DateTime.now().microsecondsSinceEpoch}-${_serial++}',
  );

  Future<void> _loadHistory() async {
    try {
      final saved = await _store.load();
      if (!mounted) return;
      setState(() {
        _conversations
          ..clear()
          ..addAll(saved.conversations);
        if (_conversations.isEmpty) _conversations.add(_blank());
        _selectedId = _conversations.any((c) => c.id == saved.selectedId)
            ? saved.selectedId : _conversations.first.id;
        _loaded = true;
        _loadFailed = false;
      });
      _scrollToLatest(animate: false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadFailed = true;
        _loaded = false;
      });
    }
  }

  void _saveHistory() {
    if (!_loaded || _loadFailed) return;
    unawaited(_store.save((
      conversations: _conversations,
      selectedId: _selectedId,
    )).then((_) {
      if (mounted && _saveFailed) setState(() => _saveFailed = false);
    }, onError: (Object _) {
      if (mounted) setState(() => _saveFailed = true);
    }));
  }

  void _newChat() {
    if (!_loaded) return;
    final blank = _conversations.where((chat) => chat.turns.isEmpty).firstOrNull ?? _blank();
    setState(() {
      if (!_conversations.contains(blank)) _conversations.insert(0, blank);
      _selectedId = blank.id;
      _input.clear();
      _showJump = false;
    });
    _saveHistory();
    _scrollToLatest(animate: false);
  }

  void _switchChat(SoulConversation chat) {
    if (!_conversations.contains(chat)) return;
    setState(() {
      _selectedId = chat.id;
      _input.clear();
      _showJump = false;
    });
    _saveHistory();
    _scrollToLatest(animate: false);
  }

  Future<void> _deleteChat(SoulConversation chat) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this chat?'),
        content: Text('“${chat.title}” will be removed from this device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !mounted || !_conversations.contains(chat)) return;
    setState(() {
      _conversations.remove(chat);
      _inFlight.remove(chat.id);
      if (_conversations.isEmpty) _conversations.add(_blank());
      if (_selectedId == chat.id) {
        _selectedId = _conversations.first.id;
        _input.clear();
        _showJump = false;
      }
    });
    _saveHistory();
    _scrollToLatest(animate: false);
  }

  Future<void> _showHistory() async {
    if (!_loaded) return;
    // Return an explicit action and the chat it relates to. Dialog and
    // navigation changes happen only after the sheet has closed.
    final action = await showModalBottomSheet<({SoulConversation chat, bool delete})>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text('Chats · saved on this device',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final chat in _conversations)
                    ListTile(
                      key: ValueKey(chat.id),
                      selected: chat.id == _selectedId,
                      leading: const Icon(Icons.chat_bubble_outline),
                      title: Text(chat.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${chat.turns.length} messages'),
                      onTap: () => Navigator.pop(context, (chat: chat, delete: false)),
                      trailing: IconButton(
                        tooltip: 'Delete ${chat.title}',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => Navigator.pop(context, (chat: chat, delete: true)),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action.delete) {
      await _deleteChat(action.chat);
    } else {
      _switchChat(action.chat);
    }
  }

  bool _isRelevant(SoulConversation target) =>
      mounted && _conversations.contains(target);

  Future<void> _send(String value) async {
    final message = String.fromCharCodes(value.trim().runes.take(240));
    final target = _active;
    if (!_loaded || message.isEmpty || target == null ||
        _inFlight.contains(target.id)) {
      return;
    }

    // Only the active thread's most recent listener/Soul context leaves this
    // device. The service limits it to the deployed server's 3×160 contract.
    final previous = target.turns.skip(target.turns.length > 3 ? target.turns.length - 3 : 0);
    final messages = previous.map((turn) {
      final request = String.fromCharCodes(turn.request.runes.take(85));
      return turn.fromAi && turn.reply != null
          ? 'Listener: $request | Soul: ${turn.reply}' : turn.request;
    }).toList();
    final lastQuery = previous
        .map((turn) => turn.fromAi ? turn.query : null)
        .whereType<String>()
        .where((query) => query.trim().isNotEmpty)
        .lastOrNull;
    final index = target.turns.length;
    setState(() {
      _input.clear();
      _inFlight.add(target.id);
      target.turns.add(SoulChatTurn(request: message));
    });
    _saveHistory();
    _scrollToLatest();

    var result = SoulChatTurn(request: message,
        reply: 'Soul AI could not complete that request.', searchAvailable: true);
    try {
      final answer = await _soul.chatAboutMusicResult(
        message,
        artists: {
          if (_player.personalizedRecommendations) ...[
            ..._soul.preferredArtists,
            for (final song in _player.mostPlayedLovedSongs) song.artist,
          ],
        },
        previous: messages,
        lastQuery: lastQuery,
        stillRelevant: () => _isRelevant(target),
      );
      if (!_isRelevant(target)) return;
      if (!answer.success) {
        result = SoulChatTurn(
          request: message,
          reply: _failureMessage(answer.status),
          searchAvailable: true,
        );
      } else {
        final query = answer.query!;
        final response = answer.text!;
        if (query.isEmpty) {
          result = SoulChatTurn(request: message, reply: response, query: query, fromAi: true);
        } else {
          final found = await _findSongs(query);
          result = SoulChatTurn(
            request: message,
            reply: found.detail == null ? response : '$response\n\n${found.detail}',
            query: query,
            songs: found.songs,
            fromAi: true,
            searchAvailable: found.detail != null,
          );
        }
      }
    } catch (_) {
      // Do not claim the model responded, or generate a generic playlist for a
      // conversational message, when no usable AI answer was obtained.
    }
    _finish(target, index, result);
  }

  static String _failureMessage(SoulAiRequestStatus status) {
    return switch (status.outcome) {
      SoulAiOutcome.disabled => 'Soul AI is off or unavailable. You can search YouTube Music directly.',
      SoulAiOutcome.rateLimited =>
        'Soul AI is receiving too many requests. Please wait'
        '${status.retryAfter == null ? '' : ' at least ${status.retryAfter!.inSeconds} seconds'} before trying again.',
      SoulAiOutcome.timeout => 'Soul AI timed out. You can retry or search YouTube Music directly.',
      SoulAiOutcome.network => 'No connection to Soul AI. Check your network and try again.',
      SoulAiOutcome.invalidInput => 'Soul AI could not process this request. Try a shorter message.',
      SoulAiOutcome.rejected => 'Soul AI’s provider rejected the request. Try again later.',
      SoulAiOutcome.server => 'Soul AI’s server is temporarily unavailable. Try again shortly.',
      SoulAiOutcome.invalidResponse => 'Soul AI returned no usable answer. Send a message to retry.',
      _ => 'Soul AI couldn’t complete this request.',
    };
  }

  Future<({List<Song> songs, String? detail})> _findSongs(String query) async {
    try {
      final matches = await _searchCatalog(query);
      final seen = <String>{};
      final songs = matches.items
          .map((item) => item.toSong())
          .where((song) => AiCatalogPolicy.allowsSong(song) &&
              seen.add(song.youtubeVideoId.isEmpty ? song.id : song.youtubeVideoId))
          .take(5).toList();
      return (songs: songs, detail: songs.isNotEmpty ? null :
          matches.error == null ? 'No playable matches were found in YouTube Music.'
              : 'YouTube Music didn’t load. You can retry the search here.');
    } catch (_) {
      return (songs: <Song>[], detail: 'YouTube Music didn’t load. You can retry the search here.');
    }
  }

  Future<void> _manualSearch(SoulConversation target, int index) async {
    if (!_isRelevant(target) || _inFlight.contains(target.id)) return;
    final turn = target.turns[index];
    final query = turn.query?.trim().isNotEmpty == true ? turn.query! : turn.request;
    setState(() => _inFlight.add(target.id));
    final found = await _findSongs(query);
    _finish(target, index, SoulChatTurn(
      request: turn.request,
      reply: (turn.fromAi ? '${turn.reply}\n\n' : '') +
          (found.detail ?? 'Here are direct matches from YouTube Music.'),
      query: turn.fromAi ? turn.query : null,
      songs: found.songs,
      fromAi: turn.fromAi,
      searchAvailable: found.detail != null,
    ));
  }

  void _finish(SoulConversation target, int index, SoulChatTurn result) {
    if (!_isRelevant(target)) return;
    final followLatest = target.id == _selectedId && !_showJump;
    setState(() {
      target.turns[index] = result;
      _inFlight.remove(target.id);
    });
    _saveHistory();
    if (followLatest) _scrollToLatest();
  }

  void _onScroll() {
    // A reversed chat list is anchored at its leading (latest) edge.
    final show = _scroll.hasClients && _scroll.offset > 120;
    if (mounted && show != _showJump) setState(() => _showJump = show);
  }

  void _scrollToLatest({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (!animate || MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(0);
      } else {
        unawaited(_scroll.animateTo(0, duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic));
      }
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final currentChat = _active;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            SoulStreamLogo(size: 32, showBackdrop: false),
            SizedBox(width: 10),
            Flexible(child: Text('Soul AI', overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          IconButton(tooltip: 'Chat history', onPressed: _loaded ? _showHistory : null,
              icon: const Icon(Icons.history)),
          IconButton(tooltip: 'New chat', onPressed: _loaded ? _newChat : null,
              icon: const Icon(Icons.add_comment_outlined)),
          ListenableBuilder(
            listenable: _player,
            builder: (context, _) {
              if (_player.currentSong == null) return const SizedBox.shrink();
              return IconButton(
                tooltip: _player.isPlaying ? 'Pause music' : 'Resume music',
                onPressed: _player.togglePlayPause,
                icon: Icon(_player.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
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
                if (_loadFailed)
                  ListTile(
                    title: const Text('Saved chats could not be read. Your data has not been changed.'),
                    trailing: TextButton(onPressed: _loadHistory, child: const Text('Retry')),
                  ),
                if (_saveFailed)
                  ListTile(
                    title: const Text('This conversation could not be saved on the device.'),
                    trailing: TextButton(onPressed: _saveHistory, child: const Text('Retry')),
                  ),
                Expanded(
                  child: Stack(
                    children: [
                      ListView.builder(
                        controller: _scroll,
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                        itemCount: _turns.length + 1,
                        itemBuilder: (context, index) {
                          if (index == _turns.length) {
                            return _bubble(
                              'What are you in the mood for? Tell me what you’re doing or name a song you love.',
                              colors.surfaceContainer,
                              colors.onSurface,
                            );
                          }
                          final turnIndex = _turns.length - 1 - index;
                          final turn = _turns[turnIndex];
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _bubble(turn.request, colors.primaryContainer, colors.onPrimaryContainer,
                                  fromListener: true),
                              _bubble(turn.reply ?? 'Thinking…', colors.surfaceContainer, colors.onSurface),
                              if (turn.searchAvailable && currentChat != null)
                                Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: TextButton.icon(
                                    icon: const Icon(Icons.search),
                                    label: const Text('Search YouTube Music'),
                                    onPressed: _waiting ? null : () => _manualSearch(currentChat, turnIndex),
                                  ),
                                ),
                              if (turn.songs.isNotEmpty)
                                ListenableBuilder(
                                  listenable: _player,
                                  builder: (context, _) => Column(
                                    children: [
                                      for (final song in turn.songs)
                                        SongTile(song: song, playerManager: _player),
                                    ],
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      if (_showJump)
                        PositionedDirectional(
                          end: 12, bottom: 12,
                          child: FloatingActionButton.small(
                            heroTag: null,
                            tooltip: 'Jump to latest',
                            onPressed: _scrollToLatest,
                            child: const Icon(Icons.keyboard_arrow_down),
                          ),
                        ),
                    ],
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
                          enabled: _loaded,
                          maxLength: 240,
                          textInputAction: TextInputAction.send,
                          onSubmitted: _send,
                          style: TextStyle(color: colors.onSurface),
                          cursorColor: colors.onSurface,
                          decoration: InputDecoration(
                            hintText: 'Ask for music',
                            hintStyle: TextStyle(color: colors.onSurfaceVariant),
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
                        onPressed: !_loaded || _waiting ? null : () => unawaited(_send(_input.text)),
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

  Widget _bubble(String text, Color background, Color foreground, {bool fromListener = false}) {
    return Align(
      alignment: fromListener ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: FractionallySizedBox(
        widthFactor: 0.85,
        alignment: fromListener ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: Align(
          alignment: fromListener ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: background,
            ),
            child: Text(text, style: TextStyle(color: foreground)),
          ),
        ),
      ),
    );
  }
}
