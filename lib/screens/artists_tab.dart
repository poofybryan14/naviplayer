import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../widgets/cover_art.dart';
import '../widgets/future_body.dart';
import '../widgets/sync_widgets.dart';
import '../services/library_repository.dart';
import 'artist_screen.dart';

class ArtistsTab extends StatefulWidget {
  const ArtistsTab({super.key});

  @override
  State<ArtistsTab> createState() => _ArtistsTabState();
}

class _ArtistsTabState extends State<ArtistsTab> {
  late final LibraryRepository _repo;
  late Future<List<Artist>> _future;
  int _seenVersion = 0;

  void _load() => _future = _repo.artists();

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
      appBar: AppBar(title: const Text('Artistes')),
      body: LibraryGate(
        repo: _repo,
        child: FutureBody<List<Artist>>(
          future: _future,
          onRetry: () => setState(_load),
          builder: (context, artists) => ListView.builder(
            itemCount: artists.length,
            itemBuilder: (_, i) => ArtistTile(artist: artists[i]),
          ),
        ),
      ),
    );
  }
}

class ArtistTile extends StatelessWidget {
  const ArtistTile({super.key, required this.artist});
  final Artist artist;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: CoverArt(
          id: artist.coverArt, size: 48, px: 150, radius: 24, icon: Icons.person),
      title: Text(artist.name),
      subtitle: artist.albumCount > 0 ? Text('${artist.albumCount} album(s)') : null,
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => ArtistScreen(artist: artist))),
    );
  }
}