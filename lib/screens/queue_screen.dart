import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/audio_handler.dart';
import '../state/app_state.dart';
import '../widgets/mini_player.dart' show CoverArtFromItem;

class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final handler = context.read<AppState>().handler;
    return Scaffold(
      appBar: AppBar(title: const Text("File d'attente")),
      body: SafeArea(top: false, child: _QueueList(handler: handler)),
    );
  }
}

class _QueueList extends StatefulWidget {
  const _QueueList({required this.handler});
  final MusicHandler handler;

  @override
  State<_QueueList> createState() => _QueueListState();
}

class _QueueListState extends State<_QueueList> {
  static const _rowHeight = 64.0;
  static const _labelHeight = 36.0;

  late List<MediaItem> _items; // file complète (copie locale)
  late List<MediaItem> _history; // 20 derniers joués, le plus récent en premier
  int? _current;
  late final ScrollController _scroll;
  StreamSubscription<List<MediaItem>>? _queueSub;
  StreamSubscription<int?>? _indexSub;

  /// Index (dans la file complète) du premier titre affiché dans la liste.
  int get _base => math.min(_current ?? 0, _items.length);

  /// Titres déjà joués à afficher : le plus ancien en haut.
  List<MediaItem> get _played {
    final c = _current;
    final currentId = (c != null && c < _items.length) ? _items[c].id : null;
    return _history.where((m) => m.id != currentId).toList().reversed.toList();
  }

  double _headerHeight(int playedCount) =>
      playedCount == 0 ? 0.0 : 2 * _labelHeight + playedCount * _rowHeight;

  @override
  void initState() {
    super.initState();
    final h = widget.handler;
    _items = List.of(h.queue.value);
    _history = h.history.value;
    _current = h.playbackState.value.queueIndex;

    // Ouvre la liste sur le dernier titre joué, juste avant le titre en cours
    final header = _headerHeight(_played.length);
    _scroll = ScrollController(
      initialScrollOffset: math.max(0.0, header - _labelHeight - _rowHeight),
    );

    _queueSub = h.queue.listen((q) {
      if (mounted) setState(() => _items = List.of(q));
    });
    _indexSub = h.playbackState.map((s) => s.queueIndex).distinct().listen((i) {
      if (mounted) setState(() => _current = i);
    });
    h.history.addListener(_onHistory);
  }

  void _onHistory() {
    if (mounted) setState(() => _history = widget.handler.history.value);
  }

  @override
  void dispose() {
    widget.handler.history.removeListener(_onHistory);
    _queueSub?.cancel();
    _indexSub?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  /// Déplacement local (affichage immédiat), avec ajustement du titre en cours.
  /// Les index sont ceux de la file complète.
  void _moveLocal(int from, int to) {
    _items.insert(to, _items.removeAt(from));
    final c = _current;
    if (c == null) return;
    if (c == from) {
      _current = to;
    } else if (from < c && to >= c) {
      _current = c - 1;
    } else if (from > c && to <= c) {
      _current = c + 1;
    }
  }

  void _onReorderItem(int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    final from = _base + oldIndex;
    final to = _base + newIndex;
    setState(() => _moveLocal(from, to));
    widget.handler.moveQueueItem(from, to);
  }

  void _playNext(int i) {
    final cur = _current;
    final full = _base + i;
    final messenger = ScaffoldMessenger.of(context);
    if (cur == null || full == cur) return;
    final to = full > cur ? cur + 1 : cur;
    if (to == full) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Déjà juste après le titre en cours'),
      ));
      return;
    }
    setState(() => _moveLocal(full, to));
    widget.handler.moveToPlayNext(full);
    messenger.showSnackBar(const SnackBar(
      content: Text('Sera lu juste après le titre en cours'),
    ));
  }

  void _remove(int i) {
    final full = _base + i;
    setState(() {
      _items.removeAt(full);
      final c = _current;
      if (c != null && full < c) _current = c - 1;
    });
    widget.handler.removeQueueItemAt(full);
  }

  Future<void> _play(int i) async {
    final full = _base + i;
    await widget.handler.skipToQueueItem(full);
    widget.handler.play();
  }

  Future<void> _shuffle() async {
    final messenger = ScaffoldMessenger.of(context);
    await widget.handler.shuffleQueue();
    messenger.showSnackBar(
      const SnackBar(content: Text('File mélangée (le titre en cours continue)')),
    );
  }

  Widget _historyHeader(List<MediaItem> played, TextStyle? labelStyle) {
    Widget label(String t) => SizedBox(
      height: _labelHeight,
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(t, style: labelStyle),
        ),
      ),
    );

    const dim = TextStyle(color: Colors.white60);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        label('Déjà joués'),
        for (final item in played)
          SizedBox(
            height: _rowHeight,
            child: ListTile(
              leading: CoverArtFromItem(item: item, size: 44),
              title: Text(item.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: dim),
              subtitle: Text(item.artist ?? '',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: dim),
              trailing: IconButton(
                tooltip: 'Lire ensuite',
                icon: const Icon(Icons.playlist_add),
                onPressed: () {
                  widget.handler.enqueue([item], next: true);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Ajouté à la suite')),
                  );
                },
              ),
              onTap: () => widget.handler.playNow(item),
            ),
          ),
        label('En cours et à suivre'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final played = _played;
    if (_items.isEmpty && played.isEmpty) {
      return const Center(child: Text("La file d'attente est vide"));
    }

    final upcoming = _items.sublist(_base);

    // Clés uniques même si un morceau apparaît plusieurs fois
    final seen = <String, int>{};
    final keys = [
      for (final m in upcoming)
        '${m.id}#${seen.update(m.id, (n) => n + 1, ifAbsent: () => 0)}'
    ];
    final primary = Theme.of(context).colorScheme.primary;
    final small = Theme.of(context).textTheme.bodySmall;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text('${upcoming.length} titres en file', style: small),
              ),
              TextButton.icon(
                onPressed: upcoming.length >= 3 ? _shuffle : null,
                icon: const Icon(Icons.shuffle, size: 18),
                label: const Text('Mélanger'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            scrollController: _scroll,
            itemExtent: _rowHeight,
            buildDefaultDragHandles: false,
            header: played.isEmpty ? null : _historyHeader(played, small),
            footer: upcoming.isEmpty
                ? const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text("La file d'attente est vide")),
            )
                : null,
            itemCount: upcoming.length,
            onReorderItem: _onReorderItem,
            itemBuilder: (context, i) {
              final item = upcoming[i];
              final isCurrent = i == 0 && _current != null;
              return ListTile(
                key: ValueKey(keys[i]),
                tileColor: isCurrent ? Colors.white10 : null,
                leading: CoverArtFromItem(item: item, size: 44),
                title: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: isCurrent
                      ? TextStyle(color: primary, fontWeight: FontWeight.w600)
                      : null,
                ),
                subtitle: Text(
                  item.artist ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Retirer de la file',
                      icon: const Icon(Icons.close),
                      onPressed: () => _remove(i),
                    ),
                    // Glisser = déplacer ; toucher = menu d'options
                    ReorderableDragStartListener(
                      index: i,
                      child: PopupMenuButton<String>(
                        tooltip: 'Options',
                        padding: EdgeInsets.zero,
                        onSelected: (v) {
                          if (v == 'next') _playNext(i);
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem<String>(
                            value: 'next',
                            enabled: !isCurrent,
                            child: const Text('Lire après le titre en cours'),
                          ),
                        ],
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.drag_handle),
                        ),
                      ),
                    ),
                  ],
                ),
                onTap: () => _play(i),
              );
            },
          ),
        ),
      ],
    );
  }
}
