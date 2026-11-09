import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'history_db.dart';

enum ExportFormat { json, csv }

class HistoryExport {
  /// Écrit l'export dans le dossier temporaire et retourne le fichier.
  static Future<File> create(HistoryDb db, ExportFormat format) async {
    final dir = await getTemporaryDirectory();

    // Supprime les anciens exports pour ne rien laisser traîner
    await for (final e in dir.list()) {
      if (e is File && p.basename(e.path).startsWith('navi-ecoutes-')) {
        try {
          await e.delete();
        } catch (_) {}
      }
    }

    String two(int n) => n.toString().padLeft(2, '0');
    final d = DateTime.now();
    final stamp = '${d.year}-${two(d.month)}-${two(d.day)}';
    final ext = format == ExportFormat.json ? 'json' : 'csv';
    final file = File(p.join(dir.path, 'navi-ecoutes-$stamp.$ext'));

    final sink = file.openWrite(encoding: utf8);
    try {
      if (format == ExportFormat.json) {
        await db.writeJson(sink);
      } else {
        await db.writeCsv(sink);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    return file;
  }

  /// Ouvre le menu de partage Android (Drive, Fichiers, mail...).
  static Future<void> share(File file) async {
    final isJson = file.path.endsWith('.json');
    await Share.shareXFiles(
      [XFile(file.path, mimeType: isJson ? 'application/json' : 'text/csv')],
      subject: 'Historique d’écoute NaviPlayer',
    );
    // share_plus 11 et plus : remplacez l'appel ci-dessus par
    // await SharePlus.instance.share(ShareParams(
    //   files: [XFile(file.path)],
    //   subject: 'Historique d’écoute NaviPlayer',
    // ));
  }
}