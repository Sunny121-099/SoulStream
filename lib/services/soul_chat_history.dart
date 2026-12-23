import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';
import 'ai_catalog_policy.dart';

/// A conversation lives only in the existing local preferences store. These
/// fields are never part of a request except the bounded active-chat context.
class SoulChatTurn {
  const SoulChatTurn({
    required this.request,
    this.reply,
    this.query,
    this.songs = const [],
    this.fromAi = false,
    this.searchAvailable = false,
  });

  final String request;
  final String? reply;
  final String? query;
  final List<Song> songs;
  final bool fromAi;
  final bool searchAvailable;

  Map<String, dynamic> toJson() => {
    'request': request, 'reply': reply, 'query': query,
    'songs': songs.where(AiCatalogPolicy.allowsSong).map((song) => song.toJson()).toList(),
    'fromAi': fromAi, 'searchAvailable': searchAvailable,
  };

  static SoulChatTurn? fromJson(Object? value) {
    if (value is! Map || value['request'] is! String) return null;
    final request = value['request'] as String;
    if (request.trim().isEmpty) return null;
    final songs = <Song>[];
    final rawSongs = value['songs'];
    if (rawSongs is List) {
      for (final raw in rawSongs) {
        try {
          if (raw is Map) {
            final song = Song.fromJson(Map<String, dynamic>.from(raw));
            if (AiCatalogPolicy.allowsSong(song)) songs.add(song);
          }
        } catch (_) {
          // Ignore a damaged catalog entry without discarding the conversation.
        }
      }
    }
    final reply = value['reply'];
    return SoulChatTurn(
      request: request,
      // An interrupted or killed app must not restore an indefinitely busy turn.
      reply: reply is String ? reply : 'That request was interrupted. Send another message when you are ready.',
      query: value['query'] is String ? value['query'] as String : null,
      songs: songs,
      fromAi: value['fromAi'] == true && reply is String,
      searchAvailable: value['searchAvailable'] == true || reply is! String,
    );
  }
}

class SoulConversation {
  SoulConversation({required this.id, List<SoulChatTurn>? turns})
      : turns = turns ?? [];

  final String id;
  final List<SoulChatTurn> turns;

  String get title {
    if (turns.isEmpty) return 'New chat';
    final first = turns.first.request.replaceAll(RegExp(r'\s+'), ' ').trim();
    return first.runes.length > 58
        ? '${String.fromCharCodes(first.runes.take(58))}…' : first;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'turns': turns.map((turn) => turn.toJson()).toList(),
  };

  static SoulConversation? fromJson(Object? value) {
    if (value is! Map || value['id'] is! String || value['turns'] is! List) return null;
    final id = value['id'] as String;
    if (id.isEmpty) return null;
    return SoulConversation(
      id: id,
      turns: (value['turns'] as List).map(SoulChatTurn.fromJson).whereType<SoulChatTurn>().toList(),
    );
  }
}

typedef SoulChatArchive = ({List<SoulConversation> conversations, String? selectedId});

class SoulChatStore {
  static const archiveKey = 'soul_chat_conversations_v2';
  static const legacyKey = 'soul_chat_history';
  // Serialize writes, even if the user switches chats before an earlier
  // preferences write resolves. Capture each immutable JSON snapshot first.
  static Future<void>? _writeTail;

  Future<SoulChatArchive> load() async {
    final pending = _writeTail;
    if (pending != null) await pending;
    final prefs = await SharedPreferences.getInstance();
    final current = prefs.getString(archiveKey);
    if (current != null) {
      final parsed = jsonDecode(current);
      if (parsed is! Map || parsed['conversations'] is! List) {
        throw const FormatException('Invalid Soul chat archive');
      }
      final chats = <SoulConversation>[];
      final seen = <String>{};
      for (final raw in parsed['conversations'] as List) {
        final chat = SoulConversation.fromJson(raw);
        if (chat == null || !seen.add(chat.id)) {
          // Don't overwrite the only copy of an unreadable archive.
          throw const FormatException('Invalid Soul chat conversation');
        }
        chats.add(chat);
      }
      return (conversations: chats, selectedId: parsed['selected'] as String?);
    }
    final history = prefs.getStringList(legacyKey);
    final turns = <SoulChatTurn>[];
    if (history != null) {
      for (final raw in history) {
        try {
          final turn = SoulChatTurn.fromJson(jsonDecode(raw));
          if (turn != null) turns.add(turn);
        } catch (_) {}
      }
    }
    final chats = turns.isEmpty ? <SoulConversation>[] :
        [SoulConversation(id: 'legacy', turns: turns)];
    final archive = (conversations: chats, selectedId: chats.firstOrNull?.id);
    if (history != null) {
      // Only discard the legacy copy after the migrated snapshot is stored.
      await save(archive);
      await prefs.remove(legacyKey);
    }
    return archive;
  }

  Future<void> save(SoulChatArchive archive) {
    final snapshot = jsonEncode({
      'conversations': archive.conversations.map((chat) => chat.toJson()).toList(),
      'selected': archive.selectedId,
    });
    final write = (_writeTail ?? Future<void>.value()).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(archiveKey, snapshot)) {
        throw StateError('Soul chat archive not saved');
      }
    });
    final tail = write.catchError((Object _) {});
    _writeTail = tail;
    tail.then((_) {
      if (identical(_writeTail, tail)) _writeTail = null;
    });
    return write;
  }
}
