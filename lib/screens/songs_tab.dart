import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/library_repository.dart';
import '../state/app_state.dart';
import '../widgets/cover_art.dart';
import '../widgets/sync_widgets.dart';
import 'album_screen.dart' show formatSeconds;

class SongsTab extends StatefulWidget {
  const SongsTab({super.key});

  @override
  State<SongsTab> createState() => _SongsTabState();
}

class _SongsTabState extends State<SongsTab> {
  static const _pageSize = 150;
  static const _queueWindow = 200; // titres mis en file au clic

  late final LibraryRepository _repo;
  final List<Song> _songs = [];
  final ScrollController _scroll = ScrollController();
  int _seenVersion = 0;
  bool _loading = false;
  bool _done = false;
  bool _reloadPending = false;
  bool _starting = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _repo = context.read<AppState>().library!;
    _seenVersion = _repo.dataVersion;
    _repo.addListener(_onRepoChanged);
    _scroll.addListener(_onScroll);
    SchedulerBinding.instance.addPostFrameCallback((_) => _fetch());
  }

  @override
  void dispose() {
    _repo.removeListener(_onRepoChanged);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onRepoChanged() {
    if (!mounted || _repo.dataVersion == _seenVersion) return;
    _seenVersion = _repo.dataVersion;
    if (_loading) {
      _reloadPending = true;
    } else {
      _fetch(reload: true);
    }
  }

  void _onScroll() {
    if (_error != null || !_scroll.hasClients) return;
    if (_scroll.position.extentAfter < 800) _fetch();
  }

  Future<void> _fetch({bool reload = false}) async {
    if (!mounted || _loading) return;
    if (!reload && _done) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final offset = reload ? 0 : _songs.length;
      // Rechargement : même nombre de lignes qu'avant, la position ne saute pas
      final limit = reload ? math.max(_songs.length, _pageSize) : _pageSize;
      final page = await _repo.songsPage(offset: offset, limit: limit);
      if (!mounted) return;
      setState(() {
        if (reload) _songs.clear();
        _songs.addAll(page);
        _done = page.length < limit;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
    if (mounted && _reloadPending) {
      _reloadPending = false;
      _fetch(reload: true);
    }
  }

  Future<void> _shuffleAll() async {
    if (_starting) return;
    final app = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _starting = true);
    try {
      await app.playRandomAll();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Lecture aléatoire impossible : $e')),
      );
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _play(int i) {
    final end = math.min(i + _queueWindow, _songs.length);
    context.read<AppState>().playSongs(_songs.sublist(i, end), 0);
  }

  Future<void> _enqueue(Song s, {required bool next}) async {
    final app = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    await app.enqueueSongs([s], next: next);
    messenger.showSnackBar(SnackBar(
      content: Text(next ? 'Ajouté à la suite' : 'Ajouté à la file'),
    ));
  }

  Widget _shuffleButton() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: _starting ? null : _shuffleAll,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget list;
    if (_songs.isEmpty && _loading) {
      list = const Center(child: CircularProgressIndicator());
    } else if (_songs.isEmpty && _error != null) {
      list = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Erreur : $_error', textAlign: TextAlign.center),
            TextButton(
              onPressed: () => _fetch(reload: true),
              child: const Text('Réessayer'),
            ),
          ],
        ),
      );
    } else if (_songs.isEmpty) {
      list = Center(
        child: Text(
          _repo.syncing
              ? 'Synchronisation des morceaux en cours…'
              : 'Aucun morceau : lancez une synchronisation dans les Réglages',
          textAlign: TextAlign.center,
        ),
      );
    } else {
      list = ListView.builder(
        controller: _scroll,
        itemExtent: 72,
        itemCount: _songs.length + (_done ? 0 : 1),
        itemBuilder: (context, i) {
          if (i == _songs.length) {
            return Center(
              child: _error != null
                  ? TextButton(
                onPressed: _fetch,
                child: const Text('Erreur de chargement · Réessayer'),
              )
                  : const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          final s = _songs[i];
          return ListTile(
            leading: CoverArt(id: s.coverArt, label: s.album, size: 48, px: 150),
            title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [s.artist, s.album].where((e) => e.isNotEmpty).join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(formatSeconds(s.duration)),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert),
                  onSelected: (v) => _enqueue(s, next: v == 'next'),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'next', child: Text('Lire ensuite')),
                    PopupMenuItem(value: 'end', child: Text('Ajouter à la file')),
                  ],
                ),
              ],
            ),
            onTap: () => _play(i),
          );
        },
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Morceaux')),
      body: LibraryGate(
        repo: _repo,
        child: Column(
          children: [
            _shuffleButton(),
            Expanded(child: list),
          ],
        ),
      ),
    );
  }
}