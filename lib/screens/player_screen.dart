import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/audio_handler.dart';
import '../state/app_state.dart';
import '../widgets/mini_player.dart' show CoverArtFromItem;
import '../widgets/seek_bar.dart';
import 'album_screen.dart';
import 'artist_screen.dart';
import 'queue_screen.dart';

class PlayerScreen extends StatelessWidget {
  const PlayerScreen({super.key});

  void _openArtist(BuildContext context, MediaItem item) {
    final id = item.extras?['artistId'] as String?;
    if (id == null) return;
    final nav = Navigator.of(context);
    nav.pop(); // ferme le lecteur : le mini-lecteur reprend la main
    nav.push(MaterialPageRoute(
      builder: (_) => ArtistScreen(artist: Artist(id: id, name: item.artist ?? '')),
    ));
  }

  void _openAlbum(BuildContext context, MediaItem item) {
    final id = item.extras?['albumId'] as String?;
    if (id == null) return;
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(MaterialPageRoute(
      builder: (_) => AlbumScreen(
        album: Album(
          id: id,
          name: item.album ?? '',
          artist: item.artist ?? '',
          coverArt: item.extras?['coverArt'] as String?,
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final handler = context.read<AppState>().handler;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down, size: 32),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Lecture en cours'),
        actions: [
          IconButton(
            tooltip: "File d'attente",
            icon: const Icon(Icons.queue_music),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const QueueScreen()),
            ),
          ),
        ],
      ),
      body: StreamBuilder<MediaItem?>(
        stream: handler.mediaItem,
        builder: (context, snap) {
          final item = snap.data;
          if (item == null) return const SizedBox.shrink();

          final album = item.album;
          final hasAlbum = album != null && album.isNotEmpty;
          final canOpenArtist = item.extras?['artistId'] != null;
          final canOpenAlbum = item.extras?['albumId'] != null;

          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  Expanded(
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: CoverArtFromItem(item: item),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  _LinkText(
                    item.artist ?? '',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: canOpenArtist ? theme.colorScheme.primary : null,
                    ),
                    onTap: canOpenArtist ? () => _openArtist(context, item) : null,
                  ),
                  if (hasAlbum)
                    _LinkText(
                      album,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: Colors.white70),
                      onTap: canOpenAlbum ? () => _openAlbum(context, item) : null,
                    ),
                  const SizedBox(height: 12),
                  SeekBar(handler: handler),
                  _Controls(handler: handler),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LinkText extends StatelessWidget {
  const _LinkText(this.text, {required this.style, this.onTap});
  final String text;
  final TextStyle? style;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: style,
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.handler});
  final MusicHandler handler;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PlaybackState>(
      stream: handler.playbackState,
      builder: (context, snap) {
        final st = snap.data;
        final playing = st?.playing ?? false;
        final loading = st?.processingState == AudioProcessingState.loading ||
            st?.processingState == AudioProcessingState.buffering;
        final shuffleOn = st?.shuffleMode == AudioServiceShuffleMode.all;
        final repeat = st?.repeatMode ?? AudioServiceRepeatMode.none;
        final accent = Theme.of(context).colorScheme.primary;

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconButton(
              icon: Icon(Icons.shuffle, color: shuffleOn ? accent : null),
              onPressed: () => handler.setShuffleMode(
                shuffleOn ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all,
              ),
            ),
            IconButton(
              iconSize: 40,
              icon: const Icon(Icons.skip_previous),
              onPressed: handler.skipToPrevious,
            ),
            loading
                ? const SizedBox(
              width: 64,
              height: 64,
              child: Center(child: CircularProgressIndicator()),
            )
                : IconButton.filled(
              iconSize: 40,
              icon: Icon(playing ? Icons.pause : Icons.play_arrow),
              onPressed: playing ? handler.pause : handler.play,
            ),
            IconButton(
              iconSize: 40,
              icon: const Icon(Icons.skip_next),
              onPressed: handler.skipToNext,
            ),
            IconButton(
              icon: Icon(
                repeat == AudioServiceRepeatMode.one ? Icons.repeat_one : Icons.repeat,
                color: repeat == AudioServiceRepeatMode.none ? null : accent,
              ),
              onPressed: () => handler.setRepeatMode(switch (repeat) {
                AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
                AudioServiceRepeatMode.all => AudioServiceRepeatMode.one,
                _ => AudioServiceRepeatMode.none,
              }),
            ),
          ],
        );
      },
    );
  }
}