import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../screens/player_screen.dart';
import '../state/app_state.dart';
import 'cover_art.dart';
import 'position_builder.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, this.safeBottom = true});

  /// true : ajoute la marge de la barre système (écrans sans NavigationBar)
  final bool safeBottom;

  @override
  Widget build(BuildContext context) {
    final handler = context.read<AppState>().handler;

    return StreamBuilder<MediaItem?>(
      stream: handler.mediaItem,
      builder: (context, snap) {
        final item = snap.data;
        if (item == null) return const SizedBox.shrink();

        return Material(
          color: const Color(0xFF1B1B1F),
          child: SafeArea(
            top: false,
            bottom: safeBottom,
            child: InkWell(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                fullscreenDialog: true,
                builder: (_) => const PlayerScreen(),
              )),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MiniProgress(duration: item.duration),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Row(
                      children: [
                        CoverArtFromItem(item: item, size: 44),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(item.title,
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                              Text(item.artist ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                        ),
                        StreamBuilder<PlaybackState>(
                          stream: handler.playbackState,
                          builder: (context, s) {
                            final playing = s.data?.playing ?? false;
                            return IconButton(
                              icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                              onPressed: playing ? handler.pause : handler.play,
                            );
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.skip_next),
                          onPressed: handler.skipToNext,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Pochette à partir de l'artUri d'un MediaItem (l'id et la taille sont lus
/// dans l'URL pour réutiliser la même clé de cache que le reste de l'app).
class CoverArtFromItem extends StatelessWidget {
  const CoverArtFromItem({super.key, required this.item, this.size});
  final MediaItem item;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final id = item.extras?['coverArt'] as String?;
    return CoverArt(
      id: id,
      label: item.album ?? item.title,
      size: size,
      px: size == null ? 600 : 150,
    );
  }
}

class _MiniProgress extends StatelessWidget {
  const _MiniProgress({required this.duration});
  final Duration? duration;

  @override
  Widget build(BuildContext context) {
    final total = duration?.inMilliseconds ?? 0;
    return PositionBuilder(
      builder: (context, pos) => LinearProgressIndicator(
        value: total > 0 ? (pos.inMilliseconds / total).clamp(0.0, 1.0) : 0,
        minHeight: 2,
      ),
    );
  }
}