import 'dart:async';
import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/player_manager.dart';
import '../services/song_share_link.dart';
import '../services/youtube_api_service.dart';

/// An incoming link selects a public catalog ID, not a URL or audio bytes.
/// Metadata is resolved locally from the existing provider. An explicit tap
/// is needed to play, so an external sender cannot interrupt current audio.
class SharedSongScreen extends StatefulWidget {
  const SharedSongScreen({super.key, required this.videoId,
    this.resolveForTesting, this.playForTesting});
  final String videoId;
  @visibleForTesting
  final Future<Song?> Function(String)? resolveForTesting;
  @visibleForTesting
  final void Function(Song)? playForTesting;
  @override State<SharedSongScreen> createState() => _SharedSongScreenState();
}
class _SharedSongScreenState extends State<SharedSongScreen> {
  late Future<Song?> _song;
  @override void initState() { super.initState(); _song = _resolve(); }
  Future<Song?> _resolve() async {
    if (!SongShareLink.validVideoId(widget.videoId)) return null;
    try {
      final resolver = widget.resolveForTesting;
      if (resolver != null) {
        final song = await resolver(widget.videoId);
        return song != null && SongShareLink.videoIdFor(song) == widget.videoId
            ? song : null;
      }
      final player = PlayerManager();
      for (final song in [if (player.currentSong != null) player.currentSong!,
          ...player.favorites,...player.history]) {
        if (SongShareLink.videoIdFor(song) == widget.videoId &&
            song.isYouTubeMusic) return song;
      }
      final metadata = await YouTubeApiService().fetchOEmbedMetadata(widget.videoId);
      if (metadata.videoId != widget.videoId || metadata.isBlockedByCatalogPolicy ||
          metadata.channelTitle == 'Official YouTube Player' ||
          metadata.title.trim().isEmpty) return null;
      final song = metadata.toSong();
      return SongShareLink.videoIdFor(song) == widget.videoId ? song : null;
    } catch (_) { return null; }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Shared song')),
    body: FutureBuilder<Song?>(future:_song,builder:(context,snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child:CircularProgressIndicator());
      }
      final song = snapshot.data;
      if (song == null) return Center(child: Padding(
        padding:const EdgeInsets.all(24),child:Column(
          mainAxisSize:MainAxisSize.min,children:[
            const Text('This recording could not be verified or is unavailable.'),
            TextButton(onPressed:()=>setState(()=>_song=_resolve()),child:const Text('Retry')),
          ],
        )));
      return Center(child: Padding(padding:const EdgeInsets.all(24),child:Column(
        mainAxisSize:MainAxisSize.min,children:[
          const Icon(Icons.music_note_rounded,size:64),
          const SizedBox(height:24),
          Text(song.title,textAlign:TextAlign.center,style:Theme.of(context).textTheme.headlineSmall),
          Text(song.artist,textAlign:TextAlign.center),
          const SizedBox(height:24),
          FilledButton.icon(icon:const Icon(Icons.play_arrow),label:const Text('Play song'),
            onPressed:(){
              final testPlay = widget.playForTesting;
              if (testPlay == null) {
                unawaited(PlayerManager().playSong(song));
              } else {
                testPlay(song);
              }
              Navigator.of(context).pop();
            }),
        ],
      )));
    }),
  );
}
