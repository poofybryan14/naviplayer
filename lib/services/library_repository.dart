import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/models.dart';
import 'cover_cache.dart';
import 'local_db.dart';
import 'offline_manager.dart';
import 'subsonic_api.dart';

String describeError(Object e) {
  if (e is SubsonicException) return e.message;
  if (e is DioException) {
    switch (e.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return 'serveur injoignable (hors connexion ?)';
      default:
        return e.message ?? 'erreur réseau';
    }
  }
  return e.toString();
}

class SyncReport {
  const SyncReport({this.coversDownloaded = 0, this.coversFailed = 0});
  final int coversDownloaded;
  final int coversFailed;
}

class _CoverResult {
  const _CoverResult(this.ok, this.failed);
  final int ok, failed;
}

class LibraryRepository extends ChangeNotifier {
  LibraryRepository({
    required this.api,
    required this.db,
    required this.serverKey,
  });

  final SubsonicApi api;
  final LocalDb db;

  /// Identité du serveur : ne dépend pas de l'adresse active (locale ou publique)
  /// mais des adresses saisies et du compte. Elle ne change que si on modifie les Réglages.
  final String serverKey;

  late final OfflineManager offline = OfflineManager(api: api, db: db);

  final CancelToken _cancel = CancelToken();
  bool _disposed = false;
  Future<SyncReport>? _running;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  // État observable
  bool hasData = false;
  bool syncing = false;
  String progressText = '';
  double? progress; // 0..1, null = indéterminé
  Object? lastError;
  DateTime? lastSync;
  bool syncCovers = true; // télécharger aussi les pochettes manquantes
  int randomBatch = 100; // morceaux chargés par lot en lecture aléatoire
  String randomMode = 'random'; // 'random' ou 'attentive' (un seul à la fois)
  int artistCount = 0;
  int albumCount = 0;
  int songCount = 0;
  int dataVersion = 0;

  static const _pageSize = 500;
  static const _coverWorkers = 4;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// À appeler avant usage. Si les adresses ou le compte ont changé, on vérifie d'abord
  /// qu'il s'agit bien d'un AUTRE serveur avant de supprimer quoi que ce soit :
  /// le même serveur joint par une autre adresse (locale, publique...) garde sa
  /// bibliothèque, ses pochettes et ses fichiers hors ligne.
  Future<void> prepare() async {
    final key = serverKey;
    final previous = await db.meta('server_key');
    if (previous != key) {
      final bool? same = previous == null ? null : await _sameLibrary();
      if (previous != null && same != false) {
        // Même bibliothèque (ou doute) : on ne détruit rien, on retient la nouvelle adresse
        await db.setMeta('server_key', key);
      } else {
        await db.clearAll();
        await db.setMeta('server_key', key);
        await CoverCache.clear();
        // Autre serveur établi : les fichiers de l'ancien serveur sont supprimés
        if (previous != null) await OfflineManager.deleteRootFolder();
      }
    }
    await _refreshStats();
    await offline.init();
  }

  /// true = même bibliothèque ; false = autre serveur (établi) ;
  /// null = impossible de le dire (rien à comparer, réseau...) : on ne détruit alors rien.
  /// Les identifiants Navidrome sont identiques quelle que soit l'adresse utilisée.
  Future<bool?> _sameLibrary() async {
    try {
      final ids = await db.sampleSongIds(5);
      if (ids.isEmpty) return null;
      for (final id in ids) {
        if (await api.songExists(id)) return true;
      }
      return false;
    } catch (_) {
      return null;
    }
  }

  Future<void> _refreshStats() async {
    final c = await db.counts();
    artistCount = c.artists;
    albumCount = c.albums;
    songCount = c.songs;
    hasData = c.artists + c.albums + c.songs > 0;
    final ms = int.tryParse(await db.meta('last_sync_ms') ?? '');
    lastSync = ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    syncCovers = (await db.meta('sync_covers')) != '0';
    randomBatch = int.tryParse(await db.meta('random_batch') ?? '') ?? 100;
    randomMode =
        (await db.meta('random_mode')) == 'attentive' ? 'attentive' : 'random';
  }

  Future<void> _publish() async {
    if (_disposed) return;
    await _refreshStats();
    dataVersion++;
    _notify();
  }

  /// Force les écrans à se redessiner (ex. après avoir vidé les pochettes).
  void markChanged() {
    dataVersion++;
    _notify();
  }

  Future<void> setSyncCovers(bool value) async {
    syncCovers = value;
    await db.setMeta('sync_covers', value ? '1' : '0');
    _notify();
  }

  Future<void> setRandomBatch(int value) async {
    randomBatch = value;
    await db.setMeta('random_batch', '$value');
    _notify();
  }

  Future<void> setRandomMode(String mode) async {
    randomMode = mode == 'attentive' ? 'attentive' : 'random';
    await db.setMeta('random_mode', randomMode);
    _notify();
  }

  void _setProgress(String text, double? value) {
    progressText = text;
    progress = value;
    _notify();
  }

  void _setProgressThrottled(String text, double? value) {
    progressText = text;
    progress = value;
    final now = DateTime.now();
    if (now.difference(_lastNotify) < const Duration(milliseconds: 200)) return;
    _lastNotify = now;
    _notify();
  }

  // ---------- Lecture : 100 % locale, jamais de réseau ----------

  Future<List<Artist>> artists() => db.artists();
  Future<List<Album>> albums() => db.albums();
  Future<List<Album>> artistAlbums(String artistId) => db.artistAlbums(artistId);
  Future<List<Song>> albumSongs(String albumId) => db.albumSongs(albumId);
  Future<List<Song>> artistSongs(String artistId) => db.artistSongs(artistId);
  Future<List<Song>> randomSongs(int n, {String? artistId}) =>
      db.randomSongs(n, artistId: artistId);

  Future<List<Song>> songsPage({required int offset, required int limit}) =>
      db.songsPage(offset, limit);

  Future<SearchResult> search(String query, {CancelToken? cancelToken}) async {
    if (!hasData) return SearchResult(const [], const [], const []);
    return db.search(query);
  }

  // ---------- Synchronisation (uniquement sur action de l'utilisateur) ----------

  /// Les appels simultanés partagent la même exécution.
  Future<SyncReport> syncAll() {
    final running = _running;
    if (running != null) return running;
    final f = _doSync();
    _running = f;
    f.then((_) => _running = null, onError: (_) => _running = null);
    return f;
  }

  Future<SyncReport> _doSync() async {
    final previousSongs = songCount;
    syncing = true;
    lastError = null;
    _setProgress('Connexion au serveur…', null);
    try {
      final gen = await db.nextGeneration();

      // 1) Artistes
      _setProgress('Artistes…', null);
      final artists = await api.getArtists(cancelToken: _cancel);
      if (_disposed) return const SyncReport();
      await db.upsertArtists(artists, gen);

      ScanStatus? scan;
      try {
        scan = await api.getScanStatus(cancelToken: _cancel);
      } catch (_) {
        // Serveur ancien : pas de total ni de date de scan
      }

      // 2) Albums
      var albums = 0;
      while (!_disposed) {
        final page = await api.getAlbumsPage(
            offset: albums, size: _pageSize, cancelToken: _cancel);
        if (page.isEmpty) break;
        await db.upsertAlbums(page, gen);
        albums += page.length;
        _setProgress('Albums : $albums', null);
      }
      if (_disposed) return const SyncReport();

      // Première synchro : artistes et albums s'affichent pendant les morceaux
      if (!hasData) await _publish();

      // 3) Morceaux
      final total = scan?.count ?? 0;
      var songs = 0;
      while (!_disposed) {
        final page = await api.getSongsPage(
            offset: songs, size: _pageSize, cancelToken: _cancel);
        if (page.isEmpty) break;
        await db.upsertSongs(page, gen);
        songs += page.length;
        _setProgress(
          total > 0 ? 'Morceaux : $songs / $total' : 'Morceaux : $songs',
          total > 0 ? (songs / total).clamp(0.0, 1.0).toDouble() : null,
        );
      }
      if (_disposed) return const SyncReport();

      // 4) Nettoyage de ce qui a disparu du serveur (garde-fou : 0 morceau = on ne touche à rien)
      final suspicious = songs == 0 && previousSongs > 0;
      if (!suspicious) await db.deleteStale(gen);

      await db.setMeta('last_sync_ms', '${DateTime.now().millisecondsSinceEpoch}');
      final lastScan = scan?.lastScan;
      if (lastScan != null) await db.setMeta('server_last_scan', lastScan);

      // 5) Pochettes manquantes (optionnel, désactivable dans les Réglages)
      var covers = const _CoverResult(0, 0);
      if (syncCovers && !_disposed) covers = await _syncCovers();

      await _publish();

      // Mode hors ligne actif : on complète les téléchargements avec la nouvelle bibliothèque
      if (offline.enabled && !_disposed) unawaited(offline.start());

      return SyncReport(coversDownloaded: covers.ok, coversFailed: covers.failed);
    } catch (e) {
      if (!(e is DioException && CancelToken.isCancel(e))) lastError = e;
      rethrow;
    } finally {
      syncing = false;
      progress = null;
      progressText = '';
      _notify();
    }
  }

  Future<_CoverResult> _syncCovers() async {
    final cache = CoverCache.instance;
    final ids = await db.coverIds();
    final todo =
        ids.where((id) => !cache.has(id) && !cache.isMissing(id)).toList();

    var done = 0, ok = 0, failed = 0, streak = 0, next = 0;
    var abort = false;

    Future<void> worker() async {
      while (!_disposed && !abort) {
        final i = next++;
        if (i >= todo.length) return;
        try {
          if (await cache.download(api, todo[i], cancelToken: _cancel)) ok++;
          streak = 0; // le serveur a répondu (image ou « pas d'image »)
        } catch (e) {
          if (e is DioException && CancelToken.isCancel(e)) return;
          failed++;
          if (++streak >= 8) abort = true; // réseau tombé : on s'arrête
        }
        done++;
        _setProgressThrottled(
            'Pochettes : $done / ${todo.length}', done / todo.length);
      }
    }

    if (todo.isNotEmpty) {
      _setProgress('Pochettes : 0 / ${todo.length}', 0);
      await Future.wait(List.generate(_coverWorkers, (_) => worker()));
    }
    // Libère le stockage des pochettes qui ne servent plus
    if (!_disposed && !abort) await cache.retainOnly(ids);
    return _CoverResult(ok, failed);
  }

  @override
  void dispose() {
    _disposed = true;
    _cancel.cancel(); // interrompt les requêtes de synchro en cours
    offline.dispose();
    super.dispose();
  }
}
