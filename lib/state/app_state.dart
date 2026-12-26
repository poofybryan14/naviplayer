import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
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

/// Adresse actuellement utilisée pour joindre le serveur.
class AddressState {
  const AddressState(this.kind, this.text);
  final String? kind; // 'locale', 'publique' ou null (aucune ne répond)
  final String text;
}

class AppState extends ChangeNotifier {
  AppState(this.handler) {
    handler.onListened = _onListened; // audit : écoute comptée après 1 minute
    handler.onPlaybackError = _diagnose; // diagnostic des coupures de lecture
    // Si l'adresse active change (locale ↔ publique), les flux déjà en file suivent
    handler.urlRewriter = (url) => api?.rebase(url) ?? url;
    handler.beforeRecover = resolveAddress;
  }

  final MusicHandler handler;
  final _settings = SettingsService();

  SubsonicApi? api;
  LibraryRepository? library; // toujours non null quand api l'est
  HistoryDb? history; // base séparée : jamais touchée par la synchro
  ServerSettings? current;
  bool loaded = false;
  String? initError; // affiché dans les Réglages si le démarrage a échoué
  String? testReport; // résultat du dernier test des adresses (Réglages)

  /// Adresse utilisée en ce moment (écoutée par les Réglages uniquement :
  /// un changement n'oblige pas toute l'application à se redessiner).
  final ValueNotifier<AddressState> address =
      ValueNotifier<AddressState>(const AddressState(null, 'Non testée'));

  LocalDb? _db;
  StreamSubscription<List<ConnectivityResult>>? _netSub;
  Timer? _netDebounce;
  Future<void>? _resolveFuture;
  bool _gone = false;

  void _onListened(MediaItem item) {
    final h = history;
    if (h != null) unawaited(h.recordPlay(item));
  }

  static String _serverKey(String? local, String? pub, String user) =>
      '${local ?? ''}|${pub ?? ''}|$user';

  Future<LibraryRepository> _buildLibrary(SubsonicApi a, String key) async {
    _db ??= await LocalDb.open();
    final lib = LibraryRepository(api: a, db: _db!, serverKey: key);
    await lib.prepare();
    return lib;
  }

  /// Adresse de départ : la dernière qui a répondu, sinon la locale, sinon la publique.
  String _initialBase(ServerSettings s, String? last) {
    if (last != null && (last == s.localUrl || last == s.publicUrl)) return last;
    return s.localUrl ?? s.publicUrl!;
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
        final last = await _settings.loadLastBase();
        final a = SubsonicApi(
          baseUrl: _initialBase(s, last),
          username: s.user,
          password: s.pass,
        );
        a.registerBases([
          if (s.localUrl != null) s.localUrl!,
          if (s.publicUrl != null) s.publicUrl!,
        ]);
        try {
          library = await _buildLibrary(a, _serverKey(s.localUrl, s.publicUrl, s.user))
              .timeout(const Duration(seconds: 15));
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

    // L'interface est déjà affichée (tout vient de la base locale) : le choix de
    // l'adresse se fait en arrière-plan, sans rien bloquer.
    if (api != null && !_gone) {
      _listenNetwork();
      unawaited(resolveAddress());
    }
  }

  // ---------- Choix de l'adresse : locale d'abord, puis publique ----------

  /// Teste d'abord l'adresse locale, puis la publique, et retient la première qui répond.
  /// Appelé au démarrage, à chaque changement de réseau et avant chaque reprise de lecture.
  /// Les appels simultanés partagent la même exécution.
  Future<void> resolveAddress() {
    final running = _resolveFuture;
    if (running != null) return running;
    final f = _resolveAddress().whenComplete(() => _resolveFuture = null);
    _resolveFuture = f;
    return f;
  }

  /// Permet d'attendre le choix de l'adresse avant un travail réseau (ex. hors ligne).
  Future<void> waitForAddress() => _resolveFuture ?? Future<void>.value();

  void _setAddress(String? kind, String text) {
    if (_gone) return;
    address.value = AddressState(kind, text);
  }

  Future<void> _resolveAddress() async {
    final s = current;
    final a = api;
    if (s == null || a == null || _gone) return;

    final net = await Connectivity().checkConnectivity();
    if (net.every((r) => r == ConnectivityResult.none)) {
      // Aucun réseau : rien à tester (économise batterie et délais)
      _setAddress(address.value.kind, 'Hors connexion');
      return;
    }
    final onLan = net.contains(ConnectivityResult.wifi) ||
        net.contains(ConnectivityResult.ethernet) ||
        net.contains(ConnectivityResult.vpn);

    // 1) Locale, mais seulement sur un réseau local : inutile de la tester en 5G
    if (s.localUrl != null && onLan) {
      final r = await SubsonicApi.probeAddress(
          s.localUrl!, s.user, s.pass, const Duration(seconds: 2));
      if (r.reachable) {
        await _useBase(a, s.localUrl!, 'locale', r);
        return;
      }
    }

    // 2) Publique
    if (s.publicUrl != null) {
      final r = await SubsonicApi.probeAddress(
          s.publicUrl!, s.user, s.pass, const Duration(seconds: 6));
      if (r.reachable) {
        await _useBase(a, s.publicUrl!, 'publique', r);
        return;
      }
    }

    _setAddress(null, 'Serveur injoignable (nouveau test au prochain changement de réseau)');
  }

  Future<void> _useBase(
      SubsonicApi a, String base, String kind, AddressProbe probe) async {
    final changed = SubsonicApi.normalizeBase(base) != a.baseUrl;
    a.useBase(base);
    final label = kind == 'locale' ? 'Locale' : 'Publique';
    _setAddress(
      kind,
      '$label · ${probe.ms} ms${probe.authOk ? '' : ' · identifiants refusés'}',
    );
    if (changed) {
      try {
        await _settings.saveLastBase(a.baseUrl);
      } catch (_) {}
    }
  }

  /// Nouveau test seulement quand Android signale un changement de réseau
  /// (aucun sondage périodique).
  void _listenNetwork() {
    _netSub?.cancel();
    _netSub = Connectivity().onConnectivityChanged.listen((_) {
      _netDebounce?.cancel();
      _netDebounce =
          Timer(const Duration(seconds: 3), () => unawaited(resolveAddress()));
    });
  }

  // ---------- Enregistrement des réglages ----------

  /// Teste les adresses saisies, puis enregistre. Retourne null si OK,
  /// sinon un message d'erreur. Le détail par adresse est dans [testReport].
  Future<String?> saveAndTest({
    String? localUrl,
    String? publicUrl,
    required String user,
    required String pass,
  }) async {
    String? clean(String? v) {
      final t = (v ?? '').trim();
      return t.isEmpty ? null : SubsonicApi.normalizeBase(t);
    }

    final local = clean(localUrl);
    final pub = clean(publicUrl);
    final username = user.trim();
    if (local == null && pub == null) {
      return 'Saisissez au moins une adresse (locale ou publique).';
    }
    if (username.isEmpty) return "Saisissez le nom d'utilisateur.";

    // Les adresses sont testées en même temps, avec des délais courts
    final results = await Future.wait([
      if (local != null)
        SubsonicApi.probeAddress(local, username, pass, const Duration(seconds: 3)),
      if (pub != null)
        SubsonicApi.probeAddress(pub, username, pass, const Duration(seconds: 8)),
    ]);
    var i = 0;
    final rl = local != null ? results[i++] : null;
    final rp = pub != null ? results[i++] : null;

    testReport = [
      if (rl != null) 'Locale : ${rl.describe()}',
      if (rp != null) 'Publique : ${rp.describe()}',
    ].join('\n');

    final String base;
    final String kind;
    final int ms;
    if (rl != null && rl.authOk) {
      base = local!;
      kind = 'locale';
      ms = rl.ms;
    } else if (rp != null && rp.authOk) {
      base = pub!;
      kind = 'publique';
      ms = rp.ms;
    } else {
      final anyReachable = (rl?.reachable ?? false) || (rp?.reachable ?? false);
      return anyReachable
          ? 'Identifiants refusés par le serveur.\n$testReport'
          : 'Aucune adresse ne répond.\n$testReport';
    }

    final candidate =
        SubsonicApi(baseUrl: base, username: username, password: pass);
    candidate.registerBases([
      if (local != null) local,
      if (pub != null) pub,
    ]);

    final LibraryRepository newLib;
    try {
      newLib = await _buildLibrary(candidate, _serverKey(local, pub, username));
    } catch (e) {
      candidate.close();
      return "Impossible d'ouvrir la base locale : $e";
    }

    await _settings.save(
        localUrl: local, publicUrl: pub, user: username, pass: pass);
    await _settings.saveLastBase(base);

    final oldApi = api;
    final oldLib = library;
    await handler.stop(); // la file en cours pointe vers l'ancienne configuration
    current = ServerSettings(
        localUrl: local, publicUrl: pub, user: username, pass: pass);
    api = candidate;
    library = newLib;
    initError = null;
    _setAddress(
        kind, '${kind == 'locale' ? 'Locale' : 'Publique'} · $ms ms');
    notifyListeners();
    oldLib?.dispose(); // annule une synchro éventuelle
    oldApi?.close();
    _listenNetwork();
    return null;
  }

  // ---------- Lecture ----------

  MediaItem _toItem(SubsonicApi a, Song s, [String? localPath]) {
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
        // Fichier hors ligne s'il existe, sinon streaming (adresse active)
        'url': localPath != null ? Uri.file(localPath).toString() : a.streamUrl(s.id),
        if (s.albumId != null) 'albumId': s.albumId,
        if (s.artistId != null) 'artistId': s.artistId,
        if (s.coverArt != null) 'coverArt': s.coverArt,
      },
    );
  }

  Future<List<MediaItem>> _toItems(SubsonicApi a, List<Song> songs) async {
    final local = await library?.offline.localFiles(songs.map((s) => s.id)) ??
        const <String, String>{};
    return [for (final s in songs) _toItem(a, s, local[s.id])];
  }

  Future<void> playSongs(List<Song> songs, int index,
      {bool shuffle = false}) async {
    final a = api;
    if (a == null || songs.isEmpty) return;
    await handler.playQueue(await _toItems(a, songs), index, shuffle: shuffle);
  }

  Future<void> enqueueSongs(List<Song> songs, {bool next = false}) async {
    final a = api;
    if (a == null || songs.isEmpty) return;
    await handler.enqueue(await _toItems(a, songs), next: next);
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
      return _toItems(a, songs);
    }

    final first = await nextBatch();
    if (first.isEmpty) {
      throw SubsonicException(artistId == null
          ? 'Bibliothèque locale vide : synchronisez-la depuis les Réglages.'
          : 'Aucun morceau de cet artiste dans la bibliothèque locale.');
    }
    await handler.playEndless(first, nextBatch);
  }

  /// Appelée une fois par incident de lecture : teste le serveur et le flux,
  /// puis note le résultat dans le journal (Réglages → Diagnostic).
  Future<void> _diagnose(MediaItem? item, Object error) async {
    final a = api;
    if (a == null) return;
    final sw = Stopwatch()..start();
    String report;
    try {
      await a.ping().timeout(const Duration(seconds: 6));
      report = 'serveur joignable (ping ${sw.elapsedMilliseconds} ms)';
      if (item != null) {
        final probe =
            await a.probeStream(item.id).timeout(const Duration(seconds: 8));
        report += ' · flux « ${item.title} » : $probe';
      }
    } catch (err) {
      report =
          'serveur injoignable après ${sw.elapsedMilliseconds} ms : ${describeError(err)}';
    }
    CrashLog.write('Diagnostic', report);
  }

  @override
  void dispose() {
    _gone = true;
    _netDebounce?.cancel();
    _netSub?.cancel();
    handler.onListened = null;
    handler.onPlaybackError = null;
    handler.urlRewriter = null;
    handler.beforeRecover = null;
    library?.dispose();
    api?.close();
    final db = _db;
    _db = null;
    if (db != null) unawaited(db.close());
    unawaited(history?.close());
    history = null;
    address.dispose();
    super.dispose();
  }
}
