import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../state/app_state.dart';

/// Au-delà, seuls les premiers morceaux sont ajoutés : une file démesurée
/// alourdirait la mémoire et la notification Android.
const _maxEnqueue = 500;

/// Appui long sur un morceau, un album ou un artiste : propose « Lire ensuite »
/// et « Ajouter à la file ». [loadSongs] n'est appelé qu'après le choix
/// (lecture dans la base locale, aucun réseau).
Future<void> showEnqueueMenu(
  BuildContext context, {
  required String title,
  required Future<List<Song>> Function() loadSongs,
}) async {
  HapticFeedback.selectionClick();
  final app = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);

  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.playlist_play),
            title: const Text('Lire ensuite'),
            onTap: () => Navigator.pop(ctx, 'next'),
          ),
          ListTile(
            leading: const Icon(Icons.playlist_add),
            title: const Text('Ajouter à la file'),
            onTap: () => Navigator.pop(ctx, 'end'),
          ),
        ],
      ),
    ),
  );
  if (choice == null) return;

  try {
    var songs = await loadSongs();
    if (songs.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Aucun morceau à ajouter')),
      );
      return;
    }
    final truncated = songs.length > _maxEnqueue;
    if (truncated) songs = songs.sublist(0, _maxEnqueue);

    await app.enqueueSongs(songs, next: choice == 'next');

    final n = songs.length;
    var msg = choice == 'next'
        ? (n == 1 ? '1 morceau sera lu ensuite' : '$n morceaux seront lus ensuite')
        : (n == 1 ? '1 morceau ajouté à la file' : '$n morceaux ajoutés à la file');
    if (truncated) msg += ' (limité aux $_maxEnqueue premiers)';
    messenger.showSnackBar(SnackBar(content: Text(msg)));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Ajout impossible : $e')));
  }
}
