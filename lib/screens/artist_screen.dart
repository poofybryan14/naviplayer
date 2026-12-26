import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../widgets/cover_art.dart';
import '../widgets/future_body.dart';
import '../widgets/mini_player.dart';
import 'album_screen.dart';
import '../widgets/enqueue_menu.dart';

class ArtistScreen extends StatefulWidget {
  const ArtistScreen({super.key, required this.artist});
  final Artist artist;

  @override
  State<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends State<ArtistScreen> {
  late final Future<List<Album>> _future;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _future = context.read<AppState>().library!.artistAlbums(widget.artist.id);
  }

  Future<void> _shuffleArtist() async {
    if (_starting) return;
    final app = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _starting = true);
    try {
      await app.playRandomAll(artistId: widget.artist.id);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Lecture aléatoire impossible : $e')),
      );
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.artist.name)),
      bottomNavigationBar: const MiniPlayer(),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _starting ? null : _shuffleArtist,
                icon: _starting
                    ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
                    : const Icon(Icons.shuffle),
                label: const Text('Lecture aléatoire'),
              ),
            ),
          ),
          Expanded(
            child: FutureBody<List<Album>>(
              future: _future,
              builder: (context, albums) => ListView.builder(
                itemCount: albums.length,
                itemBuilder: (_, i) {
                  final a = albums[i];
                  return ListTile(
                    leading: CoverArt(id: a.coverArt, label: a.name, size: 56, px: 200),
                    title: Text(a.name),
                    subtitle: Text([
                      if (a.year != null) '${a.year}',
                      if (a.songCount > 0) '${a.songCount} titres',
                    ].join(' · ')),
                    onTap: () => Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => AlbumScreen(album: a))),
                    onLongPress: () => showEnqueueMenu(
                      context,
                      title: a.name,
                      loadSongs: () =>
                          context.read<AppState>().library!.albumSongs(a.id),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
