import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../models/models.dart';

class SubsonicException implements Exception {
  final String message;
  final int? code; // Code d'erreur Subsonic (70 = donnée introuvable)
  SubsonicException(this.message, [this.code]);
  @override
  String toString() => message;
}

class ScanStatus {
  final int? count; // Nombre d'éléments connus du serveur (sert à la progression)
  final String? lastScan; // Date du dernier scan : détecte si rien n'a changé
  const ScanStatus(this.count, this.lastScan);
}

class DownloadedFile {
  const DownloadedFile(this.partPath, this.bytes);
  final String partPath; // fichier temporaire (.part) à renommer
  final int bytes;
}

/// Résultat du test d'une adresse de serveur.
class AddressProbe {
  const AddressProbe({
    required this.reachable,
    required this.authOk,
    required this.ms,
    this.error,
  });
  final bool reachable; // le serveur a répondu comme un serveur Subsonic
  final bool authOk; // et il accepte l'identifiant et le mot de passe
  final int ms;
  final String? error;

  String describe() {
    if (authOk) return 'OK ($ms ms)';
    if (reachable) return 'joignable, mais ${error ?? 'identifiants refusés'}';
    return 'injoignable (${error ?? 'erreur'})';
  }
}

class SubsonicApi {
  SubsonicApi({
    required String baseUrl,
    required this.username,
    required this.password,
  })  : baseUrl = normalizeBase(baseUrl),
        _salt = _randomSalt(),
        _dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 20),
        )) {
    _bases.add(this.baseUrl);
  }

  /// Adresse active du serveur. Elle peut changer en cours de session
  /// (locale ou publique) : toutes les URLs sont construites à l'appel.
  String baseUrl;
  final String username;
  final String password;
  final String _salt; // Fixe pour la session : garde des URLs de pochettes stables
  final Dio _dio;
  final Set<String> _bases = {}; // toutes les adresses connues de ce serveur

  /// Nettoie une adresse saisie : espaces, « / » final, et schéma par défaut
  /// (http pour une adresse du réseau local, https sinon).
  static String normalizeBase(String input) {
    var u = input.trim().replaceAll(RegExp(r'/+$'), '');
    if (u.isNotEmpty && !u.contains('://')) {
      u = '${isPrivateHost(u) ? 'http' : 'https'}://$u';
    }
    return u;
  }

  /// Vrai pour une adresse de réseau local (192.168.x.x, 10.x.x.x, .local, nom court...).
  static bool isPrivateHost(String urlOrHost) {
    var h = urlOrHost.toLowerCase().replaceFirst(RegExp(r'^[a-z]+://'), '');
    h = h.split('/').first.split(':').first;
    if (h.isEmpty) return false;
    if (h == 'localhost' ||
        h.endsWith('.local') ||
        h.endsWith('.lan') ||
        !h.contains('.')) {
      return true;
    }
    return RegExp(r'^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)').hasMatch(h);
  }

  /// Bascule sur une autre adresse du même serveur (locale ↔ publique).
  void useBase(String base) {
    baseUrl = normalizeBase(base);
    _bases.add(baseUrl);
  }

  /// Déclare les adresses connues, pour pouvoir réécrire d'anciennes URLs.
  void registerBases(Iterable<String> bases) {
    _bases.addAll(bases.map(normalizeBase).where((b) => b.isNotEmpty));
  }

  /// Remplace l'adresse d'une URL de flux par l'adresse active (même serveur).
  /// Les URLs de fichiers locaux ou inconnues sont rendues telles quelles.
  String rebase(String url) {
    if (url.startsWith(baseUrl)) return url;
    final known = _bases.where(url.startsWith).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    if (known.isEmpty) return url;
    return baseUrl + url.substring(known.first.length);
  }

  /// Teste une adresse avec des délais courts (ping). N'ouvre aucune session et
  /// n'écrit rien : sert à choisir entre l'adresse locale et l'adresse publique.
  static Future<AddressProbe> probeAddress(
    String address,
    String user,
    String pass,
    Duration timeout,
  ) async {
    final base = normalizeBase(address);
    final salt = _randomSalt();
    final token = md5.convert(utf8.encode(pass + salt)).toString();
    final dio = Dio(BaseOptions(
      connectTimeout: timeout,
      receiveTimeout: timeout,
      sendTimeout: timeout,
    ));
    final sw = Stopwatch()..start();
    try {
      final res = await dio.getUri(
        Uri.parse('$base/rest/ping').replace(queryParameters: {
          'u': user,
          't': token,
          's': salt,
          'v': '1.16.1',
          'c': 'flutter_app',
          'f': 'json',
        }),
      );
      final body = res.data;
      final data = body is Map ? body['subsonic-response'] : null;
      if (data is! Map) {
        return AddressProbe(
          reachable: false,
          authOk: false,
          ms: sw.elapsedMilliseconds,
          error: 'réponse inattendue (proxy ou page de connexion ?)',
        );
      }
      final ok = data['status'] == 'ok';
      final err = data['error'];
      return AddressProbe(
        reachable: true,
        authOk: ok,
        ms: sw.elapsedMilliseconds,
        error: ok ? null : ((err is Map ? err['message']?.toString() : null) ?? 'identifiants refusés'),
      );
    } on DioException catch (e) {
      final t = e.type;
      final why = (t == DioExceptionType.connectionTimeout ||
              t == DioExceptionType.receiveTimeout ||
              t == DioExceptionType.sendTimeout)
          ? 'délai dépassé'
          : (t == DioExceptionType.connectionError
              ? 'inaccessible'
              : (e.message ?? 'erreur réseau'));
      return AddressProbe(
        reachable: false,
        authOk: false,
        ms: sw.elapsedMilliseconds,
        error: why,
      );
    } catch (_) {
      return AddressProbe(
        reachable: false,
        authOk: false,
        ms: sw.elapsedMilliseconds,
        error: 'adresse invalide',
      );
    } finally {
      dio.close(force: true);
    }
  }

  late final String _token =
      md5.convert(utf8.encode(password + _salt)).toString();

  static String _randomSalt() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final r = Random.secure();
    return List.generate(12, (_) => chars[r.nextInt(chars.length)]).join();
  }

  Map<String, String> _auth() => {
        'u': username,
        't': _token,
        's': _salt,
        'v': '1.16.1',
        'c': 'flutter_app',
        'f': 'json',
      };

  Uri _uri(String method, [Map<String, String>? params]) =>
      Uri.parse('$baseUrl/rest/$method')
          .replace(queryParameters: {..._auth(), ...?params});

  /// Libère les connexions HTTP (à appeler quand l'instance n'est plus utilisée).
  void close() => _dio.close();

  Future<Map<String, dynamic>> _get(String method,
      [Map<String, String>? params, CancelToken? cancelToken]) async {
    final res = await _dio.getUri(_uri(method, params), cancelToken: cancelToken);
    final body = res.data as Map<String, dynamic>;
    final data = body['subsonic-response'] as Map<String, dynamic>;
    if (data['status'] != 'ok') {
      final err = data['error'];
      throw SubsonicException(
        err?['message'] ?? 'Erreur inconnue',
        (err?['code'] as num?)?.toInt(),
      );
    }
    return data;
  }

  /// Diagnostic : demande 1 octet du flux et décrit la réponse du serveur
  /// (code HTTP, type de contenu, début du corps si ce n'est pas de l'audio).
  Future<String> probeStream(String songId) async {
    final res = await _dio.getUri<List<int>>(
      _uri('stream', {'id': songId}),
      options: Options(
        responseType: ResponseType.bytes,
        headers: {'Range': 'bytes=0-0'},
        validateStatus: (_) => true,
        receiveTimeout: const Duration(seconds: 8),
      ),
    );
    final type = res.headers.value('content-type') ?? '?';
    final status = res.statusCode;
    if (type.startsWith('audio/') || type == 'application/octet-stream') {
      return 'HTTP $status, $type';
    }
    final body = utf8.decode(res.data ?? const <int>[], allowMalformed: true);
    final snippet = (body.length > 160 ? body.substring(0, 160) : body)
        .replaceAll(RegExp(r'\s+'), ' ');
    return 'HTTP $status, $type : $snippet';
  }

  // ---------- URLs médias ----------

  String coverArtUrl(String id, {int size = 300}) =>
      _uri('getCoverArt', {'id': id, 'size': '$size'}).toString();

  String streamUrl(String id) =>
      _uri('stream', {'id': id, 'estimateContentLength': 'true'}).toString();

  // ---------- Téléchargement ----------

  /// Télécharge le fichier d'origine (endpoint « download » : sans transcodage).
  /// [partPath] reçoit l'extension déduite des en-têtes et retourne le chemin du
  /// fichier temporaire à écrire. Le fichier est écrit en flux, pas en mémoire.
  Future<DownloadedFile> downloadSong(
    String songId, {
    required Future<String> Function(String ext) partPath,
    CancelToken? cancelToken,
  }) async {
    String? part;
    await _dio.downloadUri(
      _uri('download', {'id': songId}),
      (Headers headers) async {
        final type = (headers.value('content-type') ?? '').toLowerCase();
        if (type.startsWith('text/') ||
            type.contains('json') ||
            type.contains('xml')) {
          // Le serveur a répondu par une erreur au lieu d'un fichier audio
          throw SubsonicException('Réponse inattendue du serveur ($type)');
        }
        part = await partPath(_audioExtension(headers));
        return part!;
      },
      cancelToken: cancelToken,
      options: Options(receiveTimeout: const Duration(seconds: 60)),
    );
    final p = part;
    if (p == null) throw SubsonicException('Téléchargement vide');
    return DownloadedFile(p, await File(p).length());
  }

  static String _audioExtension(Headers h) {
    final disp = h.value('content-disposition') ?? '';
    final m = RegExp(r'''filename\*?=(?:UTF-8'')?"?([^";]+)"?''',
            caseSensitive: false)
        .firstMatch(disp);
    if (m != null) {
      var name = m.group(1)!.trim();
      try {
        name = Uri.decodeComponent(name);
      } catch (_) {}
      final dot = name.lastIndexOf('.');
      if (dot >= 0 && dot < name.length - 1) {
        final ext = name.substring(dot + 1).toLowerCase();
        if (RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext)) return ext;
      }
    }
    final type =
        (h.value('content-type') ?? '').toLowerCase().split(';').first.trim();
    return const {
          'audio/mpeg': 'mp3',
          'audio/mp3': 'mp3',
          'audio/flac': 'flac',
          'audio/x-flac': 'flac',
          'audio/mp4': 'm4a',
          'audio/x-m4a': 'm4a',
          'audio/m4a': 'm4a',
          'audio/aac': 'aac',
          'audio/ogg': 'ogg',
          'application/ogg': 'ogg',
          'audio/opus': 'opus',
          'audio/wav': 'wav',
          'audio/x-wav': 'wav',
          'audio/wave': 'wav',
          'audio/x-ms-wma': 'wma',
        }[type] ??
        '';
  }

  // ---------- Endpoints ----------

  Future<void> ping() => _get('ping');

  /// Vrai si ce morceau existe sur ce serveur. Les identifiants Navidrome sont les
  /// mêmes quelle que soit l'adresse (locale ou publique) utilisée pour le joindre.
  Future<bool> songExists(String id) async {
    try {
      await _get('getSong', {'id': id});
      return true;
    } on SubsonicException catch (e) {
      if (e.code == 70) return false; // « donnée introuvable »
      rethrow;
    }
  }

  Future<List<Artist>> getArtists({CancelToken? cancelToken}) async {
    final d = await _get('getArtists', null, cancelToken);
    final indexes = (d['artists']?['index'] as List?) ?? const [];
    return [
      for (final i in indexes)
        for (final a in (i['artist'] as List? ?? const []))
          Artist.fromJson(a as Map<String, dynamic>)
    ];
  }

  Future<List<Album>> getAlbums() async {
    const page = 500;
    final all = <Album>[];
    var offset = 0;
    while (true) {
      final d = await _get('getAlbumList2', {
        'type': 'alphabeticalByName',
        'size': '$page',
        'offset': '$offset',
      });
      final list = (d['albumList2']?['album'] as List?) ?? const [];
      all.addAll(list.map((e) => Album.fromJson(e as Map<String, dynamic>)));
      if (list.length < page) break;
      offset += page;
    }
    return all;
  }

  Future<List<Album>> getAlbumsPage({
    required int offset,
    int size = 500,
    CancelToken? cancelToken,
  }) async {
    final d = await _get('getAlbumList2', {
      'type': 'alphabeticalByName',
      'size': '$size',
      'offset': '$offset',
    }, cancelToken);
    final list = (d['albumList2']?['album'] as List?) ?? const [];
    return list.map((e) => Album.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<Album>> getArtistAlbums(String artistId) async {
    final d = await _get('getArtist', {'id': artistId});
    final list = (d['artist']?['album'] as List?) ?? const [];
    return list.map((e) => Album.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<Song>> getAlbumSongs(String albumId) async {
    final d = await _get('getAlbum', {'id': albumId});
    final list = (d['album']?['song'] as List?) ?? const [];
    return list.map((e) => Song.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<Song>> getRandomSongs({int size = 100}) async {
    final d = await _get('getRandomSongs', {'size': '$size'});
    final list = (d['randomSongs']?['song'] as List?) ?? const [];
    return list.map((e) => Song.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Page de morceaux de toute la bibliothèque (search3 avec requête vide).
  Future<List<Song>> getSongsPage({
    required int offset,
    int size = 150,
    CancelToken? cancelToken,
  }) async {
    final d = await _get('search3', {
      'query': '',
      'artistCount': '0',
      'albumCount': '0',
      'songCount': '$size',
      'songOffset': '$offset',
    }, cancelToken);
    final list = (d['searchResult3']?['song'] as List?) ?? const [];
    return list.map((e) => Song.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<SearchResult> search(String query, {CancelToken? cancelToken}) async {
    final d = await _get('search3', {
      'query': query,
      'artistCount': '10',
      'albumCount': '20',
      'songCount': '40',
    }, cancelToken);
    final r = (d['searchResult3'] as Map<String, dynamic>?) ?? const {};
    List<T> parse<T>(String key, T Function(Map<String, dynamic>) f) =>
        ((r[key] as List?) ?? const [])
            .map((e) => f(e as Map<String, dynamic>))
            .toList();
    return SearchResult(
      parse('artist', Artist.fromJson),
      parse('album', Album.fromJson),
      parse('song', Song.fromJson),
    );
  }

  Future<ScanStatus> getScanStatus({CancelToken? cancelToken}) async {
    final d = await _get('getScanStatus', null, cancelToken);
    final s = (d['scanStatus'] as Map<String, dynamic>?) ?? const {};
    return ScanStatus((s['count'] as num?)?.toInt(), s['lastScan']?.toString());
  }

  /// Télécharge une pochette. Retourne null si le serveur n'a pas d'image.
  Future<List<int>?> fetchCover(String id,
      {int size = 500, CancelToken? cancelToken}) async {
    try {
      final res = await _dio.getUri<List<int>>(
        _uri('getCoverArt', {'id': id, 'size': '$size'}),
        options: Options(responseType: ResponseType.bytes),
        cancelToken: cancelToken,
      );
      final type = res.headers.value('content-type') ?? '';
      if (!type.startsWith('image/')) return null;
      return res.data;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      rethrow;
    }
  }
}
