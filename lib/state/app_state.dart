import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';

import '../models/models.dart';
import '../services/audio_handler.dart';
import '../services/cover_cache.dart';
import '../services/crash_log.dart';
import '../services/history_db.dart';
import '../services/library_repository.dart';
import '../services/local_db.dart';
import '../services/settings_service.dart';
import '../services/subsonic_api.dart';

class AppState extends ChangeNotifier {
  AppState(this.handler) {
    handler.onListened = _onListened; // audit : 30 s de lecture effective
  }

  final MusicHandler handler;
  final _settings = SettingsService();

  SubsonicApi? api;
  LibraryRepository? library; // toujours non null quand api l'est
  HistoryDb? history; // base séparée : jamais touchée par la synchro
  ServerSettings? current;
  bool loaded = false;
  String? initError; // affiché dans les Réglages si le démarrage a échoué

  LocalDb? _db;

  void _onListened(MediaItem item) {
    final h = history;
    if (h != null) unawaited(h.recordPlay(item));
  }

  Future<LibraryRepository> _buildLibrary(SubsonicApi a) async {
    _db ??= await LocalDb.open();
    final lib = LibraryRepository(api: a, db: _db!);
    await lib.prepare();
    return lib;
  }

  Future<void> init() async {
    // Historique d'écoute : en cas d'échec, l'app fonctionne sans (jamais supprimé)
    try {
      history = await HistoryDb.open().timeout(const Duration(seconds: 10));
    } catch (e, st) {
      CrashLog.write('Historique', e, st);
    }

    try {
      final s = await _settings.load().timeout(const Duration(seconds: 10));
      if (s != null) {
        current = s;
        final a = SubsonicApi(baseUrl: s.url, username: s.user, password: s.pass);
        try {
          library = await _buildLibrary(a).timeout(const Duration(seconds: 15));
          api = a;
        } catch (e, st) {
          a.close();
          initError = 'Base locale inutilisable : $e';
          CrashLog.write('Base locale', e, st);
        }
      }
    } catch (e, st) {
      initError = 'Lecture des réglages impossible : $e';
      CrashLog.write('Réglages', e, st);
    } finally {
      loaded = true;
      notifyListeners();
    }
  }

  /// Retourne null si OK, sinon un message d'erreur.
  Future<String?> saveAndTest(String url, String user, String pass) async {
    final candidate = SubsonicApi(baseUrl: url, username: user, password: pass);
    try {
      await candidate.ping();
    } on SubsonicException catch (e) {
      candidate.close();
      return e.message;
    } catch (_) {
      candidate.close();
      return "Connexion impossible : vérifiez l'URL, le réseau et vos identifiants.";
    }

    final LibraryRepository newLib;
    try {
      newLib = await _buildLibrary(candidate);
    } catch (e) {
      candidate.close();
      return "Impossible d'ouvrir la base locale : $e";
    }
    await _settings.save(url.trim(), user.trim(), pass);

    final oldApi = api;
    final oldLib = library;
    await handler.stop(); // la file en cours pointe vers l'ancien serveur
    current = ServerSettings(url.trim(), user.trim(), pass);
    api = candidate;
    library = newLib;
    initError = null;
    notifyListeners();
    oldLib?.dispose(); // annule une synchro éventuelle de l'ancien serveur
    oldApi?.close();
    return null;
  }

  MediaItem _toItem(SubsonicApi a, Song s) {
    final cover = s.coverArt;
    final file = cover == null ? null : CoverCache.instance.fileIfCached(cover);
    return MediaItem(
      id: s.id,
      title: s.title,
      artist: s.artist,
      album: s.album,
      duration: Duration(seconds: s.duration),
      artUri: file == null ? null : Uri.file(file.path), // fichier local
      extras: {
        'url': a.streamUrl(s.id),
        if (s.albumId != null) 'albumId': s.albumId,
        if (s.artistId != null) 'artistId': s.artistId,
        if (s.coverArt != null) 'coverArt': s.coverArt,
      },
    );
  }

  Future<void> playSongs(List<Song> songs, int index,
      {bool shuffle = false}) async {
    final a = api;
    if (a == null || songs.isEmpty) return;
    await handler.playQueue(
      songs.map((s) => _toItem(a, s)).toList(),
      index,
      shuffle: shuffle,
    );
  }

  Future<void> enqueueSongs(List<Song> songs, {bool next = false}) async {
    final a = api;
    if (a == null || songs.isEmpty) return;
    await handler.enqueue(songs.map((s) => _toItem(a, s)).toList(), next: next);
  }

  /// Lecture aléatoire par lots, selon le mode choisi dans les Réglages :
  /// - « random »    : tirage au hasard ;
  /// - « attentive » : privilégie les morceaux les moins écoutés (historique).
  /// Avec [artistId], le tirage est limité aux morceaux de cet artiste.
  /// Dans tous les cas, un titre n'est jamais rejoué pendant la session.
  Future<void> playRandomAll({String? artistId}) async {
    final a = api;
    final lib = library;
    if (a == null || lib == null) return;

    final n = lib.randomBatch;
    final HistoryDb? h = lib.randomMode == 'attentive' ? history : null;
    final seen = <String>{}; // titres déjà mis en file pendant cette session

    Future<List<Song>> pickRandom() async {
      final out = <Song>[];
      for (var attempt = 0; attempt < 6 && out.length < n; attempt++) {
        final candidates = await lib.randomSongs(n * 2, artistId: artistId);
        if (candidates.isEmpty) break;
        final before = out.length;
        for (final s in candidates) {
          if (out.length >= n) break;
          if (seen.add(s.id)) out.add(s);
        }
        // Rien de nouveau alors qu'on a reçu tout le catalogue : il est épuisé
        if (out.length == before && candidates.length < n * 2) break;
      }
      return out;
    }

    Future<List<Song>> pickAttentive(HistoryDb hist) async {
      // Échantillon aléatoire, classé du moins écouté au plus écouté
      final sampleSize = math.min(math.max(n * 8, 2000), 6000);
      final sample = await lib.randomSongs(sampleSize, artistId: artistId);
      final fresh = sample.where((s) => !seen.contains(s.id)).toList();
      if (fresh.isEmpty) return [];

      final stats = await hist.playStats(fresh.map((s) => s.id));
      final order = List<int>.generate(fresh.length, (i) => i);
      order.sort((x, y) {
        final sx = stats[fresh[x].id];
        final sy = stats[fresh[y].id];
        final byPlays = (sx?.plays ?? 0).compareTo(sy?.plays ?? 0);
        if (byPlays != 0) return byPlays; // moins écouté d'abord
        final byLast = (sx?.lastTs ?? 0).compareTo(sy?.lastTs ?? 0);
        if (byLast != 0) return byLast; // à égalité : écouté le moins récemment
        return x.compareTo(y); // sinon : ordre aléatoire de l'échantillon
      });
      final out = [for (final i in order.take(n)) fresh[i]];
      seen.addAll(out.map((s) => s.id));
      return out;
    }

    Future<List<MediaItem>> nextBatch() async {
      final songs = h != null ? await pickAttentive(h) : await pickRandom();
      return songs.map((s) => _toItem(a, s)).toList();
    }

    final first = await nextBatch();
    if (first.isEmpty) {
      throw SubsonicException(artistId == null
          ? 'Bibliothèque locale vide : synchronisez-la depuis les Réglages.'
          : 'Aucun morceau de cet artiste dans la bibliothèque locale.');
    }
    await handler.playEndless(first, nextBatch);
  }

  @override
  void dispose() {
    handler.onListened = null;
    library?.dispose();
    api?.close();
    final db = _db;
    _db = null;
    if (db != null) unawaited(db.close());
    unawaited(history?.close());
    history = null;
    super.dispose();
  }
}