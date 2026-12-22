import 'dart:async';
import 'package:flutter/material.dart';
import '../widgets/glass_overlays.dart';
import '../models/song.dart';
import '../services/player_manager.dart';
import '../services/song_share_link.dart';
import '../services/youtube_api_service.dart';

/// The public landing page targets the stable package. A side-by-side
/// preview can still review that exact link by explicit paste and confirmation.
const previewSharedLinkImport =
    bool.fromEnvironment('SOULSTREAM_PREVIEW') && soulStreamShareLinksReady;

Future<void> openPreviewSharedSongLink(BuildContext context) async {
  if (!previewSharedLinkImport) return;
  final id = await showDialog<String>(
    context: context,
    builder: (_) => const SharedSongLinkDialog(),
  );
  if (id == null || !context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(builder: (_) => SharedSongScreen(videoId: id)),
  );
}

class SharedSongLinkDialog extends StatefulWidget {
  const SharedSongLinkDialog({super.key});
  @override
  State<SharedSongLinkDialog> createState() => _SharedSongLinkDialogState();
}
class _SharedSongLinkDialogState extends State<SharedSongLinkDialog> {
  final _text = TextEditingController();
  String? _error;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _open() {
    final id = SongShareLink.videoIdFromLink(_text.text.trim());
    if (id == null) {
      setState(() => _error = 'Paste one valid SoulStream song link.');
      return;
    }
    Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) => SoulGlassAlertDialog(
    title: const Text('Open shared song link'),
    content: TextField(
      controller: _text,
      keyboardType: TextInputType.url,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: 'Paste SoulStream link',
        errorText: _error,
        helperText: 'Preview only. Playback requires a tap.',
      ),
      onSubmitted: (_) => _open(),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel')),
      FilledButton(onPressed: _open, child: const Text('Open')),
    ],
  );
}

Song? _validatedSharedSong(Song? song, String videoId) =>
    song != null && SongShareLink.videoIdFor(song) == videoId ? song : null;

/// Resolve the exact ID using trusted local or provider metadata. Sender
/// title/artist hints are never used to select a different recording.
Future<Song?> resolveSharedSong(String videoId) async {
  if (!SongShareLink.validVideoId(videoId)) return null;
  try {
    final player = PlayerManager();
    for (final song in [if (player.currentSong != null) player.currentSong!,
        ...player.favorites, ...player.history]) {
      if (SongShareLink.videoIdFor(song) == videoId && song.isYouTubeMusic) {
        return song;
      }
    }
    final metadata = await YouTubeApiService().fetchOEmbedMetadata(videoId);
    if (metadata.videoId != videoId || metadata.isBlockedByCatalogPolicy ||
        metadata.channelTitle == 'Official YouTube Player' ||
        metadata.title.trim().isEmpty) return null;
    return _validatedSharedSong(metadata.toSong(), videoId);
  } catch (_) {
    return null;
  }
}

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
      return resolver == null
          ? await resolveSharedSong(widget.videoId)
          : _validatedSharedSong(await resolver(widget.videoId), widget.videoId);
    } catch (_) {
      return null;
    }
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
