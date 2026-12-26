import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import 'crash_log.dart';
import 'local_db.dart';
import 'subsonic_api.dart';

class OfflineException implements Exception {
  OfflineException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Mode hors ligne : enregistre les morceaux dans Music/NaviPlayer, tels quels
/// (ni chiffrés ni cachés), vérifie leur présence et télécharge les manquants.
class OfflineManager extends ChangeNotifier {
  OfflineManager({required this.api, required this.db});

  final SubsonicApi api;
  final LocalDb db;

  /// Dossier visible dans le gestionnaire de fichiers du téléphone.
  static const rootPath = '/storage/emulated/0/Music/NaviPlayer';

  bool enabled = false;
  bool wifiOnly = true;

  // État du travail en cours (pour l'affichage)
  bool running = false;
  String phase = '';
  int total = 0;
  int done = 0;
  int failed = 0;
  int bytesDone = 0;
  String? lastError;
  OfflineStats? stats;

  CancelToken? _token;
  bool _disposed = false;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _progress() {
    final now = DateTime.now();
    if (now.difference(_lastNotify) < const Duration(milliseconds: 300)) return;
    _lastNotify = now;
    _notify();
  }

  void _setPhase(String text) {
    phase = text;
    _notify();
  }

  // ---------- Réglages ----------

  Future<void> init() async {
    enabled = await db.meta('offline_enabled') == '1';
    wifiOnly = (await db.meta('offline_wifi_only')) != '0';
    await _safeRefresh();
  }

  Future<void> setEnabled(bool value) async {
    enabled = value;
    await db.setMeta('offline_enabled', value ? '1' : '0');
    if (!value) cancel();
    _notify();
  }

  Future<void> setWifiOnly(bool value) async {
    wifiOnly = value;
    await db.setMeta('offline_wifi_only', value ? '1' : '0');
    _notify();
  }

  void cancel() => _token?.cancel('arrêté');

  Future<bool> hasPermission() => Permission.manageExternalStorage.isGranted;

  Future<bool> requestPermission() async =>
      (await Permission.manageExternalStorage.request()).isGranted;

  Future<OfflineStats> estimate() => db.offlineStats();

  Future<void> _safeRefresh() async {
    try {
      stats = await db.offlineStats();
    } catch (_) {}
    _notify();
  }

  // ---------- Lecture : chemin local d'un morceau ----------

  /// Chemins absolus des morceaux téléchargés qui existent encore sur le disque.
  /// Un morceau absent de la liste sera simplement lu en streaming.
  Future<Map<String, String>> localFiles(Iterable<String> ids) async {
    final rel = await db.downloadPaths(ids);
    if (rel.isEmpty) return const <String, String>{};
    final out = <String, String>{};
    for (final e in rel.entries) {
      final path = '$rootPath/${e.value}';
      if (File(path).existsSync()) out[e.key] = path;
    }
    return out;
  }

  // ---------- Vérification + téléchargement ----------

  bool _stopped(CancelToken t) => _disposed || t.isCancelled || !enabled;

  /// Lancé à chaque démarrage (si l'option est active) et après une synchronisation.
  Future<void> start() async {
    if (!enabled || running || _disposed) return;
    running = true;
    lastError = null;
    total = 0;
    done = 0;
    failed = 0;
    bytesDone = 0;
    final token = _token = CancelToken();
    _setPhase('Vérification des fichiers…');
    try {
      if (!await hasPermission()) {
        throw OfflineException(
            'Accès aux fichiers non autorisé (Réglages Android → Accès à tous les fichiers)');
      }
      final root = Directory(rootPath);
      await root.create(recursive: true);

      await _verifyFiles(root);
      await _removeOrphans();
      if (_stopped(token)) return;

      final ids = await db.missingOfflineIds();
      total = ids.length;
      if (ids.isEmpty) return;

      if (!await _networkAllowed()) {
        lastError = wifiOnly
            ? 'En attente du Wi‑Fi : ${ids.length} morceaux à télécharger'
            : 'Pas de connexion : ${ids.length} morceaux à télécharger';
        return;
      }
      await _downloadAll(root, ids, token);
    } catch (e, st) {
      if (!(e is DioException && CancelToken.isCancel(e))) {
        lastError = _why(e);
        CrashLog.write('Hors ligne', e, st);
      }
    } finally {
      running = false;
      phase = '';
      _token = null;
      await _safeRefresh();
    }
  }

  /// Compare les fichiers présents sur le disque au suivi de la base :
  /// ceux qui ont disparu seront retéléchargés ; les .part orphelins sont supprimés.
  Future<void> _verifyFiles(Directory root) async {
    final prefix = '${root.path}/';
    final existing = <String>{};
    await for (final e in root.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      if (e.path.endsWith('.part')) {
        try {
          await e.delete();
        } catch (_) {}
        continue;
      }
      if (e.path.startsWith(prefix)) existing.add(e.path.substring(prefix.length));
    }
    final rows = await db.allDownloads();
    final lost = [for (final r in rows) if (!existing.contains(r.path)) r.songId];
    if (lost.isNotEmpty) await db.removeDownloads(lost);
  }

  /// Supprime les fichiers des morceaux retirés du serveur (après une synchronisation).
  Future<void> _removeOrphans() async {
    // Garde-fou : bibliothèque vide = on ne touche à rien
    if ((await db.counts()).songs == 0) return;
    final orphans = await db.orphanDownloads();
    for (final o in orphans) {
      try {
        await File('$rootPath/${o.path}').delete();
      } catch (_) {}
    }
    if (orphans.isNotEmpty) await db.removeDownloads(orphans.map((o) => o.songId));
  }

  Future<bool> _networkAllowed() async {
    final r = await Connectivity().checkConnectivity();
    if (r.contains(ConnectivityResult.none) && r.length == 1) return false;
    if (!wifiOnly) return true;
    return r.contains(ConnectivityResult.wifi) || r.contains(ConnectivityResult.ethernet);
  }

  Future<void> _downloadAll(Directory root, List<String> ids, CancelToken token) async {
    _setPhase('Téléchargement…');
    var streak = 0;
    var abort = false;

    for (var i = 0; i < ids.length && !abort && !_stopped(token); i += 40) {
      final chunk = ids.sublist(i, math.min(i + 40, ids.length));
      final songs = await db.offlineSongs(chunk);
      done += chunk.length - songs.length; // retirés de la bibliothèque entre-temps

      var next = 0;
      Future<void> worker() async {
        while (!abort && !_stopped(token)) {
          final k = next++;
          if (k >= songs.length) return;
          try {
            if (!await _networkAllowed()) {
              lastError = 'Réseau perdu : reprise au prochain démarrage';
              abort = true;
              return;
            }
            await _downloadOne(root, songs[k], token);
            streak = 0;
          } on DioException catch (e) {
            if (CancelToken.isCancel(e)) return;
            final inner = e.error;
            if (inner is FileSystemException && _isDiskFull(inner)) {
              lastError = 'Stockage plein : téléchargement arrêté';
              abort = true;
              return;
            }
            failed++;
            if (++streak >= 6) {
              lastError = 'Serveur injoignable : ${_why(e)}';
              abort = true;
            }
          } on FileSystemException catch (e) {
            if (_isDiskFull(e)) {
              lastError = 'Stockage plein : téléchargement arrêté';
              abort = true;
              return;
            }
            failed++;
            CrashLog.write('Hors ligne', e);
          } catch (e, st) {
            failed++;
            CrashLog.write('Hors ligne', e, st);
          }
          done++;
          _progress();
        }
      }

      await Future.wait([worker(), worker()]); // 2 téléchargements en parallèle
    }
  }

  bool _isDiskFull(FileSystemException e) =>
      e.osError?.errorCode == 28 || e.message.contains('No space left');

  Future<void> _downloadOne(Directory root, OfflineSong s, CancelToken token) async {
    final folder = '${_clean(s.artist, 'Artiste inconnu')}/${_clean(s.album, 'Album inconnu')}';
    final base = _baseName(s);
    final suffix = (s.suffix ?? '').toLowerCase();

    // Fichier déjà présent (réinstallation, suivi perdu) : on l'adopte sans retélécharger
    if (suffix.isNotEmpty) {
      final rel = '$folder/$base.$suffix';
      final f = File('${root.path}/$rel');
      if (await f.exists()) {
        final len = await f.length();
        if (s.size == null || s.size == len) {
          await db.addDownload(s.id, rel, len);
          bytesDone += len;
          return;
        }
      }
    }

    String? finalRel;
    final saved = await api.downloadSong(
      s.id,
      cancelToken: token,
      partPath: (headerExt) async {
        final ext = suffix.isNotEmpty ? suffix : (headerExt.isNotEmpty ? headerExt : 'mp3');
        var rel = '$folder/$base.$ext';
        if (await File('${root.path}/$rel').exists()) {
          // Même nom pour un autre morceau : on distingue par un bout d'identifiant
          final short = s.id.substring(0, math.min(6, s.id.length));
          rel = '$folder/$base [$short].$ext';
        }
        finalRel = rel;
        final full = '${root.path}/$rel';
        await Directory(File(full).parent.path).create(recursive: true);
        return '$full.part';
      },
    );

    final rel = finalRel!;
    if (saved.bytes == 0) {
      try {
        await File(saved.partPath).delete();
      } catch (_) {}
      throw OfflineException('Fichier vide reçu pour « ${s.title} »');
    }
    // Le .part n'est renommé qu'une fois complet : un fichier au nom définitif est entier
    await File(saved.partPath).rename('${root.path}/$rel');
    await db.addDownload(s.id, rel, saved.bytes);
    bytesDone += saved.bytes;
  }

  // ---------- Noms de fichiers lisibles ----------

  String _clean(String name, String fallback) {
    var s = name
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    s = s.replaceAll(RegExp(r'[. ]+$'), ''); // pas de point ni d'espace final
    if (s.length > 80) s = s.substring(0, 80).trimRight();
    return s.isEmpty ? fallback : s;
  }

  String _baseName(OfflineSong s) {
    final title = _clean(s.title, 'Sans titre');
    final t = s.track;
    if (t == null || t <= 0) return title;
    final disc = (s.disc != null && s.disc! > 1) ? '${s.disc}-' : '';
    return '$disc${t.toString().padLeft(2, '0')} - $title';
  }

  String _why(Object e) {
    if (e is OfflineException) return e.message;
    if (e is DioException) {
      switch (e.type) {
        case DioExceptionType.connectionError:
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.sendTimeout:
          return 'serveur injoignable';
        default:
          final inner = e.error;
          return inner != null ? inner.toString() : (e.message ?? 'erreur réseau');
      }
    }
    return e.toString();
  }

  // ---------- Suppression ----------

  /// Supprime tout le dossier Music/NaviPlayer et désactive l'option.
  /// Retourne le nombre de morceaux qui étaient téléchargés.
  Future<int> deleteAll() async {
    cancel();
    for (var i = 0; i < 50 && running; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final before = stats?.downloaded ?? 0;
    final root = Directory(rootPath);
    if (await root.exists()) await root.delete(recursive: true);
    await db.clearDownloads();
    await setEnabled(false);
    await _safeRefresh();
    return before;
  }

  /// Utilisé lors d'un changement de serveur. Ne lève jamais d'erreur.
  static Future<void> deleteRootFolder() async {
    try {
      final root = Directory(rootPath);
      if (await root.exists()) await root.delete(recursive: true);
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _token?.cancel('fermeture');
    super.dispose();
  }
}