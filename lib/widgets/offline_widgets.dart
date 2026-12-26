import 'dart:async';

import 'package:flutter/material.dart';

import '../services/local_db.dart';
import '../services/offline_manager.dart';

String _gb(int bytes) => bytes >= (1 << 30)
    ? '${(bytes / (1 << 30)).toStringAsFixed(1)} Go'
    : '${(bytes / (1 << 20)).round()} Mo';

class OfflineSection extends StatelessWidget {
  const OfflineSection({super.key, required this.offline});
  final OfflineManager offline;

  String _summary(OfflineStats s) {
    if (s.missing == 0 && s.downloaded == 0) {
      return 'Aucun morceau dans la bibliothèque : synchronisez-la d’abord.\n\n';
    }
    final String size;
    if (s.missingUnknownSize > 0 && s.missingBytes == 0) {
      size = 'taille inconnue (relancez une synchronisation pour l’estimer)';
    } else {
      size = '≈ ${_gb(s.missingBytes)}'
          '${s.missingUnknownSize > 0 ? ' + ${s.missingUnknownSize} morceaux de taille inconnue' : ''}';
    }
    return '${s.missing} morceaux à télécharger, $size.\n\n';
  }

  Future<void> _toggle(BuildContext context, bool value) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!value) {
      await offline.setEnabled(false);
      return;
    }

    final stats = await offline.estimate();
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Activer le mode hors ligne ?'),
        content: Text(
          '${_summary(stats)}'
              'Les fichiers sont enregistrés tels quels (sans chiffrement) dans '
              'Music/NaviPlayer, visibles dans votre gestionnaire de fichiers.\n\n'
              'À chaque démarrage, l’application vérifie qu’ils sont tous présents et '
              'télécharge les manquants, tant qu’elle est ouverte ou qu’une musique est '
              'en lecture.\n\n'
              'Android va demander l’accès à tous les fichiers.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Activer'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    // L'intention est enregistrée avant la demande : si Android redémarre l'app
    // au moment d'accorder l'accès, le téléchargement reprend tout seul.
    await offline.setEnabled(true);
    if (!await offline.hasPermission()) {
      final granted = await offline.requestPermission();
      if (!granted) {
        await offline.setEnabled(false);
        messenger.showSnackBar(const SnackBar(
          content: Text(
            'Autorisation refusée : « Accès à tous les fichiers » est nécessaire '
                'pour enregistrer les musiques dans Music/NaviPlayer.',
          ),
        ));
        return;
      }
    }
    unawaited(offline.start());
  }

  Future<void> _delete(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final s = offline.stats;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer les fichiers locaux ?'),
        content: Text(
          'Le dossier Music/NaviPlayer sera entièrement supprimé '
              '(${s?.downloaded ?? 0} morceaux, ${_gb(s?.downloadedBytes ?? 0)}), y compris '
              'tout fichier que vous y auriez ajouté.\n\n'
              'Le mode hors ligne sera désactivé. Les musiques restent disponibles en streaming.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final n = await offline.deleteAll();
      messenger.showSnackBar(SnackBar(content: Text('$n morceaux supprimés')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Suppression impossible : $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: offline,
      builder: (context, _) {
        final s = offline.stats;
        final status = offline.running
            ? [
          if (offline.phase.isNotEmpty) offline.phase,
          if (offline.total > 0)
            '${offline.done} / ${offline.total} · ${_gb(offline.bytesDone)}',
        ].join('  ')
            : (s == null
            ? ''
            : '${s.downloaded} morceaux hors ligne · ${_gb(s.downloadedBytes)}'
            '${s.missing > 0 ? ' · ${s.missing} à télécharger' : ''}');

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(height: 32),
            Text('Mode hors ligne', style: text.titleMedium),
            const SizedBox(height: 4),
            Row(
              children: [
                const Expanded(child: Text('Rendre les musiques hors ligne')),
                Switch(
                  value: offline.enabled,
                  onChanged: (v) => _toggle(context, v),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => _delete(context),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Supprimer les fichiers locaux'),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Dossier : Music/NaviPlayer · fichiers d’origine, sans chiffrement.',
              style: text.bodySmall,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Télécharger en Wi‑Fi uniquement'),
              value: offline.wifiOnly,
              onChanged: offline.running ? null : (v) => offline.setWifiOnly(v),
            ),
            if (offline.enabled) ...[
              if (offline.running)
                LinearProgressIndicator(
                  value: offline.total > 0 ? offline.done / offline.total : null,
                ),
              if (status.isNotEmpty) Text(status, style: text.bodySmall),
              if (offline.failed > 0)
                Text('${offline.failed} échec(s)', style: text.bodySmall),
              if (offline.lastError != null)
                Text(
                  offline.lastError!,
                  style: text.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                ),
              if (!offline.running)
                TextButton.icon(
                  onPressed: () => unawaited(offline.start()),
                  icon: const Icon(Icons.sync),
                  label: const Text('Vérifier et télécharger maintenant'),
                ),
            ],
          ],
        );
      },
    );
  }
}