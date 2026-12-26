import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../widgets/cover_art.dart';
import '../widgets/future_body.dart';
import '../widgets/mini_player.dart';
import '../widgets/enqueue_menu.dart';

String formatSeconds(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

class AlbumScreen extends StatefulWidget {
  const AlbumScreen({super.key, required this.album});
  final Album album;

  @override
  State<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends State<AlbumScreen> {
  late final Future<List<Song>> _future; // créé une seule fois

  @override
  void initState() {
    super.initState();
    _future = context.read<AppState>().library!.albumSongs(widget.album.id);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final album = widget.album;
    return Scaffold(
      appBar: AppBar(title: Text(album.name, overflow: TextOverflow.ellipsis)),
      bottomNavigationBar: const MiniPlayer(),
      body: FutureBody<List<Song>>(
        future: _future,
        builder: (context, songs) => ListView.builder(
          itemCount: songs.length + 1,
          itemBuilder: (_, i) {
            if (i == 0) return _Header(album: album, songs: songs);
            final s = songs[i - 1];
            return ListTile(
              leading: SizedBox(
                width: 28,
                child: Center(child: Text('${s.track ?? i}')),
              ),
              title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: Text(formatSeconds(s.duration)),
              onTap: () => app.playSongs(songs, i - 1),
              onLongPress: () => showEnqueueMenu(
                context,
                title: s.title,
                loadSongs: () async => [s],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.album, required this.songs});
  final Album album;
  final List<Song> songs;

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CoverArt(id: album.coverArt, label: album.name, size: 140, px: 500),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(album.name, style: Theme.of(context).textTheme.titleMedium),
                Text(album.artist),
                if (album.year != null) Text('${album.year}'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: songs.isEmpty ? null : () => app.playSongs(songs, 0),
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Lecture'),
                    ),
                    OutlinedButton.icon(
                      onPressed: songs.isEmpty
                          ? null
                          : () => app.playSongs(
                        songs,
                        DateTime.now().microsecondsSinceEpoch % songs.length,
                        shuffle: true,
                      ),
                      icon: const Icon(Icons.shuffle),
                      label: const Text('Aléatoire'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
