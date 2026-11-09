import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../widgets/cover_art.dart';
import '../widgets/future_body.dart';
import 'album_screen.dart';
import 'albums_tab.dart' show AlbumTile;
import 'artists_tab.dart' show ArtistTile;

class SearchTab extends StatefulWidget {
  const SearchTab({super.key});

  @override
  State<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<SearchTab> {
  Timer? _debounce;
  CancelToken? _cancel;
  Future<SearchResult>? _future;

  @override
  void dispose() {
    _debounce?.cancel();
    _cancel?.cancel(); // Annule la requête HTTP en cours
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    _cancel?.cancel(); // La frappe rend la requête précédente inutile
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      final query = q.trim();
      if (query.isEmpty) {
        setState(() => _future = null);
        return;
      }
      _cancel = CancelToken();
      setState(() {
        _future = context
            .read<AppState>()
            .library!
            .search(query, cancelToken: _cancel);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          onChanged: _onChanged,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Artistes, albums, morceaux…',
            border: InputBorder.none,
          ),
        ),
      ),
      body: _future == null
          ? const Center(child: Text('Tapez pour rechercher'))
          : FutureBody<SearchResult>(
        future: _future!,
        builder: (context, r) {
          if (r.artists.isEmpty && r.albums.isEmpty && r.songs.isEmpty) {
            return const Center(child: Text('Aucun résultat'));
          }
          return ListView(
            children: [
              if (r.artists.isNotEmpty) ...[
                const _Section('Artistes'),
                for (final a in r.artists) ArtistTile(artist: a),
              ],
              if (r.albums.isNotEmpty) ...[
                const _Section('Albums'),
                SizedBox(
                  height: 210,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: r.albums.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (_, i) => SizedBox(
                        width: 150, child: AlbumTile(album: r.albums[i])),
                  ),
                ),
              ],
              if (r.songs.isNotEmpty) ...[
                const _Section('Morceaux'),
                for (var i = 0; i < r.songs.length; i++)
                  ListTile(
                    leading: CoverArt(
                      id: r.songs[i].coverArt,
                      label: r.songs[i].album,
                      size: 48,
                      px: 150,
                    ),
                    title: Text(r.songs[i].title,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                        '${r.songs[i].artist} · ${r.songs[i].album}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    trailing: Text(formatSeconds(r.songs[i].duration)),
                    onTap: () => app.playSongs(r.songs, i),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
}