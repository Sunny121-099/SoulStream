import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/song_share_link.dart';
import 'glass_overlays.dart';

import '../services/cover_image_provider.dart';
import '../models/song.dart';
import '../screens/catalog_screen.dart';
import '../services/download_service.dart';
import '../services/player_manager.dart';
import 'playlist_picker.dart';
import 'dislike_action.dart';
import 'player_cover.dart';
import 'soulstream_logo.dart';
import 'sweet_buttons.dart';
import 'track_download_button.dart';

/// Shared album art thumbnail with clean fallback for offline or missing artwork.
class ArtworkThumb extends StatelessWidget {
  final Song song;
  final double size;
  final double borderRadius;
  final double iconSize;
  final bool nowPlaying;

  const ArtworkThumb({
    super.key,
    required this.song,
    this.size = 48,
    this.borderRadius = 8,
    this.iconSize = 24,
    this.nowPlaying = false,
  });

  @override
  Widget build(BuildContext context) {
    final fallback = song.isAsset
        ? SoulStreamLogo(size: size)
        : Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: song.isLiveRadio
                    ? [const Color(0xFF4ECDC4), const Color(0xFF556270)]
                    : [Colors.grey.shade800, Colors.grey.shade900],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Icon(
              song.isLiveRadio ? Icons.radio : Icons.music_note,
              color: Colors.white,
              size: iconSize,
            ),
          );

    if (nowPlaying) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: SizedBox.square(
          dimension: size,
          child: PlayerCover(artwork: PlayerManager().artwork, song: song, placeholder: fallback),
        ),
      );
    }

    final cachePx =
        (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(64, 512);
    final networkArtwork = song.imageUrl.startsWith('http')
        ? Image(key: ObjectKey(song), image: songCoverImage(song.imageUrl,
              cacheWidth: cachePx, cacheHeight: cachePx),
            width: size, height: size,
            gaplessPlayback: true,
            fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback)
        : fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: song.localCoverUri.isEmpty ? networkArtwork
          : FutureBuilder(
              key: ObjectKey(song),
              future: DownloadService().artworkFor(song.localCoverUri),
              builder: (context, snapshot) {
                final cover = snapshot.data;
                return cover == null ? networkArtwork
                    : Image(key: ObjectKey(song), width: size, height: size,
                        image: ResizeImage(MemoryImage(cover),
                            width: cachePx, height: cachePx,
                            policy: ResizeImagePolicy.fit),
                        gaplessPlayback: true,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => networkArtwork);
              }),
    );
  }
}

/// Reusable dark-themed track row with queue & playlist actions.
class SongTile extends StatelessWidget {
  final Song song;
  final PlayerManager playerManager;
  final bool showPlayingIndicator;
  final bool ownInkSurface;
  final VoidCallback? onRemove;
  final VoidCallback? onPlay;

  const SongTile({
    super.key,
    required this.song,
    required this.playerManager,
    this.showPlayingIndicator = true,
    this.ownInkSurface = false,
    this.onRemove,
    this.onPlay,
  });

  void _showSongMenu(BuildContext context, {BuildContext? anchor}) => showMenu(
        context, song: song, playerManager: playerManager, onRemove: onRemove, anchor: anchor,
      );

  static void showMenu(
    BuildContext context, {
    required Song song,
    required PlayerManager playerManager,
    VoidCallback? onRemove,
    BuildContext? anchor,
  }) {
    final isFav = playerManager.isFavorite(song);
    final downloadService = DownloadService();
    Widget menu(BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.only(bottom: anchor == null ? MediaQuery.viewInsetsOf(sheetContext).bottom : 0),
            child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                leading: ArtworkThumb(song: song, size: 42),
                title: Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  '${song.artist} • ${song.displaySource}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.grey[400], fontSize: 12),
                ),
              ),
              const Divider(color: Colors.white12, height: 1),
              if (!song.isYouTube) ...[
                ListTile(
                  leading: const Icon(Icons.playlist_play, color: Colors.white),
                  title: const Text('Play Next', style: TextStyle(color: Colors.white)),
                  onTap: () {
                    playerManager.playNextInQueue(song);
                    Navigator.pop(sheetContext);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Playing "${song.title}" next')),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.queue_music, color: Colors.white),
                  title: const Text('Add to Queue', style: TextStyle(color: Colors.white)),
                  onTap: () {
                    playerManager.addToQueue(song);
                    Navigator.pop(sheetContext);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Added "${song.title}" to queue')),
                    );
                  },
                ),
              ],
              ListTile(
                leading: const Icon(Icons.playlist_add, color: Colors.white),
                title: const Text('Add to Playlist', style: TextStyle(color: Colors.white)),
                onTap: () {
                  Navigator.pop(sheetContext);
                  showPlaylistPicker(context, playerManager, song);
                },
              ),
              ListTile(
                leading: const Icon(Icons.ios_share),
                title: const Text('Share'),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final text = await SongShareLink.shareTextForDelivery(song);
                  try {
                    await const MethodChannel('com.soulstream.app/local_audio')
                        .invokeMethod<void>('shareTrack', {'text': text});
                  } on MissingPluginException {
                    await Clipboard.setData(ClipboardData(text: text));
                  }
                },
              ),
              if (song.isYouTubeMusic)
                ListTile(
                  leading: const Icon(Icons.auto_awesome_outlined, color: Colors.white),
                  title: const Text('Start song mix', style: TextStyle(color: Colors.white)),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    playerManager.playSong(song);
                  },
                ),
              ListenableBuilder(
                listenable: downloadService,
                builder: (_, __) {
                  final active = downloadService.isDownloading(song);
                  final saved = downloadService.isDownloaded(song);
                  if (!downloadService.canSaveTrack(song) && !saved && !active) {
                    return const SizedBox.shrink();
                  }
                  if (active) {
                    return ListTile(
                      leading: DownloadMenuProgress(song: song),
                      title: Text(downloadMenuStatus(downloadService, song)),
                      subtitle: downloadService.downloadRateLabel(song) == null
                          ? null : Text(downloadService.downloadRateLabel(song)!),
                    );
                  }
                  return ListTile(
                    leading: Icon(
                      saved ? Icons.download_done : Icons.download_outlined,
                      color: saved ? Colors.greenAccent : Colors.white,
                    ),
                    title: Text(
                      saved ? 'Remove Offline Download · 100%' : 'Download for Offline',
                      style: const TextStyle(color: Colors.white),
                    ),
                    onTap: () async {
                      if (saved) {
                        Navigator.pop(sheetContext);
                        await downloadService.removeDownload(song);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Removed "${song.title}" download')),
                          );
                        }
                      } else if (sheetContext.mounted) {
                        // Keep the menu open to display real transfer progress.
                        await downloadTrack(sheetContext, song);
                      }
                    },
                  );
                },
              ),
              ListTile(
                leading: Icon(
                  isFav ? Icons.favorite : Icons.favorite_border,
                  color: isFav ? Colors.redAccent : Colors.white,
                ),
                title: Text(
                  isFav ? 'Remove from Favorites' : 'Save to Favorites',
                  style: const TextStyle(color: Colors.white),
                ),
                onTap: () {
                  playerManager.toggleFavorite(song);
                  Navigator.pop(sheetContext);
                },
              ),
              if (canDislikeRecording(song))
                ListTile(
                  leading: Icon(dislikeActionIcon(song)),
                  title: Text(dislikeActionLabel(song)),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    toggleDislikeRecording(context, song);
                  },
                ),
              if (!song.isLiveRadio)
                for (final artist in [true, false])
                  if ((artist ? song.artist : song.album).isNotEmpty)
                    ListTile(
                      leading: Icon(artist ? Icons.person_outline : Icons.album_outlined),
                      title: Text(artist ? 'Open artist' : 'Open album'),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        CatalogScreen.forSong(context, song, artist: artist);
                      },
                    ),
              if (onRemove != null)
                ListTile(
                  leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
                  title: const Text(
                    'Remove from Playlist',
                    style: TextStyle(color: Colors.redAccent),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    onRemove();
                  },
                ),
            ],
            ),
          ),
        );
    }
    if (anchor != null) {
      showSoulGlassAnchored<void>(context: context, anchorContext: anchor, builder: menu);
    } else {
      showSoulGlassSheet<void>(context: context, isScrollControlled: true, builder: menu);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCurrent = playerManager.isCurrentSong(song);
    final isFav = playerManager.isFavorite(song);
    final accent = playerManager.artworkColors.primary;

    Widget ownInk(Widget child) => ownInkSurface
        ? Material(type: MaterialType.transparency, child: child)
        : child;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      // ListTile inks on its nearest Material. Paint the existing row
      // color and outline there, rather than obscuring that ink with a
      // colored DecoratedBox between the tile and its Material ancestor.
      child: Material(
        color: isCurrent
            ? accent.withValues(alpha: 0.22)
            : Colors.grey.shade900.withValues(alpha: 0.65),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: isCurrent
              ? BorderSide(color: accent.withValues(alpha: 0.55), width: 1)
              : BorderSide.none,
        ),
        child: ownInk(ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: ArtworkThumb(song: song),
        title: Row(
          children: [
            Expanded(
              child: Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isCurrent ? accent : Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (song.isLiveRadio) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'LIVE',
                  style: TextStyle(
                    color: Colors.redAccent,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ] else if (song.isYouTube) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'YT',
                  style: TextStyle(
                    color: Colors.redAccent,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ] else if (DownloadService().isDownloaded(song)) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.greenAccent.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'OFFLINE',
                  style: TextStyle(
                    color: Colors.greenAccent,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
        subtitle: Text(
          '${song.artist} • ${song.displaySource}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.grey[400],
            fontSize: 12,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SweetHeartButton(
              compact: true,
              size: 20,
              isFavorite: isFav,
              inactiveColor: Colors.white54,
              onToggle: () => playerManager.toggleFavorite(song),
            ),
            if (showPlayingIndicator && isCurrent && playerManager.isPlaying)
              Icon(Icons.volume_up, color: accent, size: 20),
            Builder(builder: (anchor) => IconButton(
              tooltip: 'More options for ${song.title}',
              icon: Icon(Icons.more_vert, color: Colors.grey[400], size: 20),
              onPressed: () => _showSongMenu(context, anchor: anchor),
            )),
          ],
        ),
        onLongPress: () => _showSongMenu(context),
        onTap: onPlay ?? () => playerManager.playSong(song),
      )),
      ),
    );
  }
}
