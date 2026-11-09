import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../screens/recap_screen.dart';
import '../services/crash_log.dart';
import '../services/history_db.dart';
import '../services/history_export.dart';
import '../state/app_state.dart';

class HistorySection extends StatelessWidget {
  const HistorySection({super.key});

  @override
  Widget build(BuildContext context) {
    final history = context.read<AppState>().history;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 32),
        Text('Historique d’écoute', style: text.titleMedium),
        const SizedBox(height: 12),
        if (history == null)
          Text('Historique indisponible (la base n’a pas pu s’ouvrir).',
              style: text.bodySmall)
        else ...[
          _RecapCard(history: history),
          const SizedBox(height: 4),
          _ExportTile(history: history),
        ],
      ],
    );
  }
}

class _RecapCard extends StatelessWidget {
  const _RecapCard({required this.history});
  final HistoryDb history;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ValueListenableBuilder<int>(
      valueListenable: history.changes,
      builder: (context, _, __) => FutureBuilder<int>(
        future: history.totalPlays(),
        builder: (context, snap) {
          final n = snap.data;
          final subtitle = n == null
              ? '…'
              : n == 0
              ? 'Aucune écoute enregistrée pour l’instant'
              : '$n ${n == 1 ? 'écoute enregistrée' : 'écoutes enregistrées'}'
              ' · années précédentes incluses';
          return Material(
            color: Colors.transparent,
            child: Ink(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: const LinearGradient(
                  colors: [Color(0xFF6A11CB), Color(0xFF2575FC)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const RecapScreen()),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      const Icon(Icons.auto_awesome, color: Colors.white, size: 32),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Récapitulatif',
                              style: text.titleMedium?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              subtitle,
                              style: text.bodySmall?.copyWith(color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: Colors.white),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ExportTile extends StatefulWidget {
  const _ExportTile({required this.history});
  final HistoryDb history;

  @override
  State<_ExportTile> createState() => _ExportTileState();
}

class _ExportTileState extends State<_ExportTile> {
  bool _busy = false;

  Future<void> _export() async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);

    if (await widget.history.totalPlays() == 0) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Aucune écoute à exporter pour l’instant')),
      );
      return;
    }
    if (!mounted) return;

    final format = await showModalBottomSheet<ExportFormat>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.data_object),
              title: const Text('JSON — sauvegarde complète'),
              subtitle: const Text('Tous les morceaux et toutes les écoutes'),
              onTap: () => Navigator.pop(ctx, ExportFormat.json),
            ),
            ListTile(
              leading: const Icon(Icons.table_chart_outlined),
              title: const Text('CSV — pour un tableur'),
              subtitle: const Text('Une ligne par écoute (date, titre, artiste, album)'),
              onTap: () => Navigator.pop(ctx, ExportFormat.csv),
            ),
          ],
        ),
      ),
    );
    if (format == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final file = await HistoryExport.create(widget.history, format);
      await HistoryExport.share(file);
    } catch (e, st) {
      CrashLog.write('Export', e, st);
      messenger.showSnackBar(SnackBar(content: Text('Export impossible : $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.ios_share),
      title: const Text('Exporter l’historique'),
      subtitle: const Text('JSON (sauvegarde) ou CSV (tableur)'),
      trailing: _busy
          ? const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      )
          : const Icon(Icons.chevron_right),
      onTap: _busy ? null : _export,
    );
  }
}