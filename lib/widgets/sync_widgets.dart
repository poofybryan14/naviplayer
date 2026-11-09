import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/audio_handler.dart';
import '../services/crash_log.dart';
import '../services/cover_cache.dart';
import '../services/library_repository.dart';

/// Affiche [child] s'il y a des données locales. Sinon : progression si une
/// synchro tourne, ou un message vers les Réglages. Ne lance jamais rien.
class LibraryGate extends StatelessWidget {
  const LibraryGate({super.key, required this.repo, required this.child});
  final LibraryRepository repo;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repo,
      child: child, // même instance : pas reconstruit à chaque progression
      builder: (context, child) {
        if (repo.hasData) return child!;
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (repo.syncing) ...[
                  CircularProgressIndicator(value: repo.progress),
                  const SizedBox(height: 16),
                  const Text('Synchronisation en cours…'),
                  const SizedBox(height: 4),
                  Text(repo.progressText,
                      style: Theme.of(context).textTheme.bodySmall),
                ] else ...[
                  const Icon(Icons.library_music_outlined, size: 48),
                  const SizedBox(height: 16),
                  if (repo.lastError != null) ...[
                    Text(
                      'La dernière synchronisation a échoué : ${describeError(repo.lastError!)}',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                  ],
                  const Text(
                    'Aucune donnée locale.\nOuvrez l’onglet Réglages puis touchez '
                        '« Actualiser la base de données locale ».',
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Fin bandeau affiché pendant une synchro (données déjà présentes).
class SyncBanner extends StatelessWidget {
  const SyncBanner({super.key, required this.repo});
  final LibraryRepository repo;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        if (!repo.syncing || !repo.hasData) return const SizedBox.shrink();
        return Material(
          color: const Color(0xFF1B1B1F),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LinearProgressIndicator(value: repo.progress, minHeight: 2),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Synchronisation… ${repo.progressText}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Bloc des Réglages : état de la base et des pochettes + bouton de synchro.
class SyncSection extends StatelessWidget {
  const SyncSection({super.key, required this.repo});
  final LibraryRepository repo;

  String _fmt(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  String _mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} Mo';

  Future<void> _sync(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await repo.syncAll();
      final extra = [
        if (r.coversDownloaded > 0) '${r.coversDownloaded} pochettes téléchargées',
        if (r.coversFailed > 0) '${r.coversFailed} pochettes en échec',
      ];
      final tail = extra.isEmpty ? '' : ' · ${extra.join(' · ')}';
      messenger.showSnackBar(SnackBar(
        content: Text(
          'Synchronisation terminée : ${repo.artistCount} artistes, '
              '${repo.albumCount} albums, ${repo.songCount} morceaux$tail',
        ),
      ));
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) return;
      messenger.showSnackBar(SnackBar(
        content: Text('Échec de la synchronisation : ${describeError(e)}'),
      ));
    }
  }

  Future<void> _clearCovers(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await CoverCache.clear();
    repo.markChanged();
    messenger.showSnackBar(const SnackBar(content: Text('Pochettes supprimées')));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final cache = CoverCache.instance;
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final last = repo.lastSync;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(height: 32),
            Text('Bibliothèque locale', style: text.titleMedium),
            const SizedBox(height: 4),
            Text(
              repo.hasData
                  ? '${repo.artistCount} artistes · ${repo.albumCount} albums · ${repo.songCount} morceaux'
                  : 'Aucune donnée locale',
              style: text.bodySmall,
            ),
            Text(
              last != null ? 'Dernière synchronisation : ${_fmt(last)}' : 'Jamais synchronisée',
              style: text.bodySmall,
            ),
            FutureBuilder<int>(
              future: cache.sizeBytes(),
              builder: (context, snap) => Text(
                'Pochettes : ${cache.count} fichiers'
                    '${snap.hasData ? ' · ${_mb(snap.data!)}' : ''}',
                style: text.bodySmall,
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Télécharger aussi les pochettes'),
              subtitle: const Text('Seules les pochettes manquantes sont téléchargées'),
              value: repo.syncCovers,
              onChanged: repo.syncing ? null : (v) => repo.setSyncCovers(v),
            ),
            if (repo.syncing) ...[
              LinearProgressIndicator(value: repo.progress),
              const SizedBox(height: 4),
              Text(repo.progressText, style: text.bodySmall),
              const SizedBox(height: 8),
            ],
            FilledButton.tonalIcon(
              onPressed: repo.syncing ? null : () => _sync(context),
              icon: repo.syncing
                  ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
                  : const Icon(Icons.sync),
              label: Text(repo.syncing
                  ? 'Synchronisation en cours…'
                  : 'Actualiser la base de données locale'),
            ),
            TextButton.icon(
              onPressed: repo.syncing ? null : () => _clearCovers(context),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Vider les pochettes'),
            ),
          ],
        );
      },
    );
  }
}

/// Dernière erreur de lecture + journal d'erreurs de l'application.
class PlaybackDiagnostics extends StatelessWidget {
  const PlaybackDiagnostics({super.key, required this.handler});
  final MusicHandler handler;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 32),
        Text('Diagnostic', style: text.titleMedium),
        const SizedBox(height: 4),
        ValueListenableBuilder<String?>(
          valueListenable: handler.lastError,
          builder: (context, err, _) => Text(
            err ?? 'Aucune erreur de lecture depuis le lancement.',
            style: text.bodySmall,
          ),
        ),
        const SizedBox(height: 8),
        ValueListenableBuilder<int>(
          valueListenable: CrashLog.changes,
          builder: (context, _, __) => FutureBuilder<String>(
            future: CrashLog.read(),
            builder: (context, snap) {
              final log = snap.data ?? '';
              final shown = log.length > 3000 ? log.substring(log.length - 3000) : log;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    log.isEmpty ? 'Journal d’erreurs : vide' : 'Journal d’erreurs (fin) :',
                    style: text.bodySmall,
                  ),
                  if (log.isNotEmpty)
                    Container(
                      constraints: const BoxConstraints(maxHeight: 180),
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white10,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SingleChildScrollView(
                        reverse: true,
                        child: SelectableText(
                          shown,
                          style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: log.isEmpty
                            ? null
                            : () => Clipboard.setData(ClipboardData(text: log)),
                        icon: const Icon(Icons.copy, size: 18),
                        label: const Text('Copier'),
                      ),
                      TextButton.icon(
                        onPressed: log.isEmpty ? null : CrashLog.clear,
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Effacer'),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Réglages de la lecture aléatoire : mode (un seul à la fois) + nombre de titres.
class RandomPlaySettings extends StatefulWidget {
  const RandomPlaySettings({
    super.key,
    required this.repo,
    this.attentiveAvailable = true,
  });
  final LibraryRepository repo;
  final bool attentiveAvailable; // faux si l'historique n'a pas pu s'ouvrir

  @override
  State<RandomPlaySettings> createState() => _RandomPlaySettingsState();
}

class _RandomPlaySettingsState extends State<RandomPlaySettings> {
  static const _min = 5.0;
  static const _max = 500.0;
  double? _drag; // valeur du curseur pendant le glissement

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: widget.repo,
      builder: (context, _) {
        final mode =
        (widget.repo.randomMode == 'attentive' && widget.attentiveAvailable)
            ? 'attentive'
            : 'random';
        final saved = widget.repo.randomBatch.clamp(5, 500).toDouble();
        final value = _drag ?? saved;
        final n = value.round();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(height: 32),
            Text('Lecture aléatoire', style: text.titleMedium),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: [
                const ButtonSegment(
                  value: 'random',
                  icon: Icon(Icons.shuffle),
                  label: Text('Aléatoire'),
                ),
                ButtonSegment(
                  value: 'attentive',
                  icon: const Icon(Icons.favorite_border),
                  label: const Text('Attentive'),
                  enabled: widget.attentiveAvailable,
                ),
              ],
              selected: {mode},
              showSelectedIcon: false,
              onSelectionChanged: (s) => widget.repo.setRandomMode(s.first),
            ),
            const SizedBox(height: 8),
            Text(
              mode == 'random'
                  ? 'Lecture réellement aléatoire : tirage au hasard dans toute la '
                  'bibliothèque, sans jamais rejouer un titre pendant la session.'
                  : 'Lecture attentive : privilégie les morceaux que vous avez le '
                  'moins écoutés (d’après l’historique), sans jamais rejouer un '
                  'titre pendant la session.',
              style: text.bodySmall,
            ),
            if (!widget.attentiveAvailable)
              Text('Historique indisponible : mode attentive désactivé.',
                  style: text.bodySmall),
            const SizedBox(height: 16),
            Text('Morceaux lancés par le bouton « Lecture aléatoire » : $n',
                style: text.bodyMedium),
            Slider(
              value: value,
              min: _min,
              max: _max,
              divisions: 99, // pas de 5
              label: '$n',
              onChanged: (v) => setState(() => _drag = v),
              onChangeEnd: (v) async {
                await widget.repo.setRandomBatch(v.round());
                if (mounted) setState(() => _drag = null);
              },
            ),
            Text(
              'La file se recharge ensuite automatiquement par lots de cette taille.',
              style: text.bodySmall,
            ),
          ],
        );
      },
    );
  }
}