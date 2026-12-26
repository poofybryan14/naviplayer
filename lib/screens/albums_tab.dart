import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/library_repository.dart';
import '../state/app_state.dart';
import '../widgets/cover_art.dart';
import '../widgets/future_body.dart';
import '../widgets/sync_widgets.dart';
import 'album_screen.dart';
import '../widgets/enqueue_menu.dart';

class AlbumsTab extends StatefulWidget {
  const AlbumsTab({super.key});

  @override
  State<AlbumsTab> createState() => _AlbumsTabState();
}

class _AlbumsTabState extends State<AlbumsTab> {
  late final LibraryRepository _repo;
  late Future<List<Album>> _future;
  int _seenVersion = 0;

  void _load() => _future = _repo.albums();

  void _onRepoChanged() {
    if (!mounted || _repo.dataVersion == _seenVersion) return;
    _seenVersion = _repo.dataVersion;
    setState(_load);
  }

  @override
  void initState() {
    super.initState();
    _repo = context.read<AppState>().library!;
    _seenVersion = _repo.dataVersion;
    _load();
    _repo.addListener(_onRepoChanged);
  }

  @override
  void dispose() {
    _repo.removeListener(_onRepoChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Albums')),
      body: LibraryGate(
        repo: _repo,
        child: FutureBody<List<Album>>(
          future: _future,
          onRetry: () => setState(_load),
          builder: (context, albums) => GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              childAspectRatio: 0.78,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: albums.length,
            itemBuilder: (_, i) => AlbumTile(album: albums[i]),
          ),
        ),
      ),
    );
  }
}

class AlbumTile extends StatelessWidget {
  const AlbumTile({super.key, required this.album});
  final Album album;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => AlbumScreen(album: album))),
      onLongPress: () => showEnqueueMenu(
        context,
        title: album.name,
        loadSongs: () => context.read<AppState>().library!.albumSongs(album.id),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: SizedBox.expand(
              child: CoverArt(id: album.coverArt, label: album.name, px: 400),
            ),
          ),
          const SizedBox(height: 6),
          Text(album.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(album.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}
