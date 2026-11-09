import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../models/models.dart';

class SubsonicException implements Exception {
  final String message;
  SubsonicException(this.message);
  @override
  String toString() => message;
}

class ScanStatus {
  final int? count; // Nombre d'éléments connus du serveur (sert à la progression)
  final String? lastScan; // Date du dernier scan : détecte si rien n'a changé
  const ScanStatus(this.count, this.lastScan);
}

class SubsonicApi {
  SubsonicApi({
    required String baseUrl,
    required this.username,
    required this.password,
  })  : baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        _salt = _randomSalt(),
        _dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 20),
        ));

  final String baseUrl;
  final String username;
  final String password;
  final String _salt; // Fixe pour la session : garde des URLs de pochettes stables
  final Dio _dio;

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
      throw SubsonicException(data['error']?['message'] ?? 'Erreur inconnue');
    }
    return data;
  }

  // ---------- URLs médias ----------
  String coverArtUrl(String id, {int size = 300}) =>
      _uri('getCoverArt', {'id': id, 'size': '$size'}).toString();

  String streamUrl(String id) =>
      _uri('stream', {'id': id, 'estimateContentLength': 'true'}).toString();

  // ---------- Endpoints ----------
  Future<void> ping() => _get('ping');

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
}