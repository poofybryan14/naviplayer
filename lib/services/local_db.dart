import 'dart:math' as math;

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/models.dart';

const _fold = <String, String>{
  'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a',
  'ç': 'c',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i',
  'ñ': 'n',
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ø': 'o',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u',
  'ý': 'y', 'ÿ': 'y',
  'œ': 'oe', 'æ': 'ae', 'ß': 'ss',
};

/// Minuscules + sans accents : sert au tri et à la recherche.
String normalize(String s) {
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    b.write(_fold[c] ?? c);
  }
  return b.toString();
}

String _escapeLike(String s) => s
    .replaceAll('\\', '\\\\')
    .replaceAll('%', '\\%')
    .replaceAll('_', '\\_');

class LibraryCounts {
  final int artists, albums, songs;
  const LibraryCounts(this.artists, this.albums, this.songs);
}

class OfflineSong {
  const OfflineSong({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    this.track,
    this.disc,
    this.suffix,
    this.size,
  });
  final String id;
  final String title;
  final String artist; // artiste de l'album (dossier), à défaut celui du titre
  final String album;
  final int? track;
  final int? disc;
  final String? suffix;
  final int? size;
}

class DownloadRow {
  const DownloadRow(this.songId, this.path);
  final String songId;
  final String path; // relatif au dossier Music/NaviPlayer
}

class OfflineStats {
  const OfflineStats({
    required this.downloaded,
    required this.downloadedBytes,
    required this.missing,
    required this.missingBytes,
    required this.missingUnknownSize,
  });
  final int downloaded;
  final int downloadedBytes;
  final int missing;
  final int missingBytes;
  final int missingUnknownSize; // morceaux dont la taille n'est pas encore connue
}

class LocalDb {
  LocalDb._(this._db);
  final Database _db;

  // Le morceau reprend la pochette de son album : une seule image par album
  // (au lieu d'une image par morceau côté Navidrome).
  static const _songSelect = '''
    SELECT s.id, s.title, s.artist, s.album, s.album_id, s.artist_id,
           s.duration, s.track, s.disc,
           COALESCE(a.cover_art, s.cover_art) AS cover_art
    FROM songs s LEFT JOIN albums a ON a.id = s.album_id''';

  static Future<LocalDb> open() async {
    final path = p.join(await getDatabasesPath(), 'navi_library.db');
    try {
      return LocalDb._(await _openAt(path));
    } catch (_) {
      // Fichier corrompu : on le recrée (la base n'est qu'un cache du serveur)
      await deleteDatabase(path);
      return LocalDb._(await _openAt(path));
    }
  }

  static Future<Database> _openAt(String path) => openDatabase(
        path,
        version: 2,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      );

  static Future<void> _onUpgrade(
      Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE songs ADD COLUMN suffix TEXT');
      await db.execute('ALTER TABLE songs ADD COLUMN size INTEGER');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS downloads (
          song_id TEXT PRIMARY KEY,
          path TEXT NOT NULL,
          size INTEGER NOT NULL DEFAULT 0,
          ts INTEGER NOT NULL
        )''');
    }
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE artists (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        album_count INTEGER NOT NULL DEFAULT 0,
        cover_art TEXT,
        sort TEXT NOT NULL,
        gen INTEGER NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE albums (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        artist TEXT NOT NULL,
        artist_id TEXT,
        cover_art TEXT,
        song_count INTEGER NOT NULL DEFAULT 0,
        year INTEGER,
        sort TEXT NOT NULL,
        norm TEXT NOT NULL,
        gen INTEGER NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE songs (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        artist TEXT NOT NULL,
        album TEXT NOT NULL,
        album_id TEXT,
        artist_id TEXT,
        cover_art TEXT,
        duration INTEGER NOT NULL DEFAULT 0,
        track INTEGER,
        disc INTEGER,
        suffix TEXT,
        size INTEGER,
        sort TEXT NOT NULL,
        norm TEXT NOT NULL,
        gen INTEGER NOT NULL
      )''');
    await db.execute('CREATE TABLE meta (k TEXT PRIMARY KEY, v TEXT)');
    await db.execute('CREATE INDEX idx_artists_sort ON artists(sort)');
    await db.execute('CREATE INDEX idx_albums_sort ON albums(sort, id)');
    await db.execute('CREATE INDEX idx_albums_artist ON albums(artist_id, year)');
    await db.execute('CREATE INDEX idx_songs_sort ON songs(sort, id)');
    await db.execute('CREATE INDEX idx_songs_album ON songs(album_id, disc, track)');
    await db.execute('''
      CREATE TABLE downloads (
        song_id TEXT PRIMARY KEY,
        path TEXT NOT NULL,
        size INTEGER NOT NULL DEFAULT 0,
        ts INTEGER NOT NULL
      )''');
  }

  Future<void> close() => _db.close();

  // ---------- meta ----------

  Future<String?> meta(String key) async {
    final rows = await _db.query('meta',
        columns: ['v'], where: 'k = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['v'] as String?;
  }

  Future<void> setMeta(String key, String value) => _db.insert(
        'meta',
        {'k': key, 'v': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<int> nextGeneration() async {
    final cur = int.tryParse(await meta('gen') ?? '') ?? 0;
    await setMeta('gen', '${cur + 1}');
    return cur + 1;
  }

  Future<void> clearAll() => _db.transaction((txn) async {
        for (final t in const ['songs', 'albums', 'artists', 'downloads']) {
          await txn.delete(t);
        }
        // On garde les préférences de l'utilisateur
        await txn.delete('meta',
            where:
                "k NOT IN ('sync_covers', 'random_batch', 'random_mode', 'offline_wifi_only')");
      });

  Future<LibraryCounts> counts() async {
    Future<int> count(String t) async =>
        Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM $t')) ?? 0;
    return LibraryCounts(
        await count('artists'), await count('albums'), await count('songs'));
  }

  // ---------- écriture (synchro) ----------

  Future<void> upsertArtists(List<Artist> list, int gen) async {
    final b = _db.batch();
    for (final a in list) {
      b.insert(
        'artists',
        {
          'id': a.id,
          'name': a.name,
          'album_count': a.albumCount,
          'cover_art': a.coverArt,
          'sort': normalize(a.name),
          'gen': gen,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await b.commit(noResult: true);
  }

  Future<void> upsertAlbums(List<Album> list, int gen) async {
    final b = _db.batch();
    for (final a in list) {
      b.insert(
        'albums',
        {
          'id': a.id,
          'name': a.name,
          'artist': a.artist,
          'artist_id': a.artistId,
          'cover_art': a.coverArt,
          'song_count': a.songCount,
          'year': a.year,
          'sort': normalize(a.name),
          'norm': normalize('${a.name} ${a.artist}'),
          'gen': gen,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await b.commit(noResult: true);
  }

  Future<void> upsertSongs(List<Song> list, int gen) async {
    final b = _db.batch();
    for (final s in list) {
      b.insert(
        'songs',
        {
          'id': s.id,
          'title': s.title,
          'artist': s.artist,
          'album': s.album,
          'album_id': s.albumId,
          'artist_id': s.artistId,
          'cover_art': s.coverArt,
          'duration': s.duration,
          'track': s.track,
          'disc': s.disc,
          'suffix': s.suffix,
          'size': s.size,
          'sort': normalize(s.title),
          'norm': normalize('${s.title} ${s.artist} ${s.album}'),
          'gen': gen,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await b.commit(noResult: true);
  }

  /// Supprime ce qui n'a pas été revu pendant la synchro (disparu du serveur).
  Future<void> deleteStale(int gen) => _db.transaction((txn) async {
        for (final t in const ['songs', 'albums', 'artists']) {
          await txn.delete(t, where: 'gen <> ?', whereArgs: [gen]);
        }
      });

  // ---------- lecture ----------

  Artist _artist(Map<String, Object?> r) => Artist(
        id: r['id'] as String,
        name: r['name'] as String,
        albumCount: (r['album_count'] as int?) ?? 0,
        coverArt: r['cover_art'] as String?,
      );

  Album _album(Map<String, Object?> r) => Album(
        id: r['id'] as String,
        name: r['name'] as String,
        artist: r['artist'] as String,
        artistId: r['artist_id'] as String?,
        coverArt: r['cover_art'] as String?,
        songCount: (r['song_count'] as int?) ?? 0,
        year: r['year'] as int?,
      );

  Song _song(Map<String, Object?> r) => Song(
        id: r['id'] as String,
        title: r['title'] as String,
        artist: r['artist'] as String,
        album: r['album'] as String,
        albumId: r['album_id'] as String?,
        artistId: r['artist_id'] as String?,
        coverArt: r['cover_art'] as String?,
        duration: (r['duration'] as int?) ?? 0,
        track: r['track'] as int?,
        disc: r['disc'] as int?,
      );

  Future<List<Artist>> artists() async =>
      (await _db.query('artists', orderBy: 'sort')).map(_artist).toList();

  Future<List<Album>> albums() async =>
      (await _db.query('albums', orderBy: 'sort, id')).map(_album).toList();

  Future<List<Album>> artistAlbums(String artistId) async => (await _db.query(
        'albums',
        where: 'artist_id = ?',
        whereArgs: [artistId],
        orderBy: 'year, sort',
      ))
          .map(_album)
          .toList();

  Future<List<Song>> albumSongs(String albumId) async => (await _db.rawQuery(
        '$_songSelect WHERE s.album_id = ? ORDER BY s.disc, s.track, s.sort',
        [albumId],
      ))
          .map(_song)
          .toList();

  Future<List<Song>> songsPage(int offset, int limit) async => (await _db.rawQuery(
        '$_songSelect ORDER BY s.sort, s.id LIMIT ? OFFSET ?',
        [limit, offset],
      ))
          .map(_song)
          .toList();

  /// Tous les morceaux d'un artiste (ou de ses albums), par album puis par piste.
  Future<List<Song>> artistSongs(String artistId) async => (await _db.rawQuery(
        '$_songSelect WHERE (s.artist_id = ? OR s.album_id IN '
        '(SELECT id FROM albums WHERE artist_id = ?)) '
        'ORDER BY a.year, s.album_id, s.disc, s.track, s.sort',
        [artistId, artistId],
      ))
          .map(_song)
          .toList();

  /// Morceaux aléatoires tirés localement (aucun appel réseau).
  /// Avec [artistId] : seulement les morceaux de cet artiste ou de ses albums.
  Future<List<Song>> randomSongs(int limit, {String? artistId}) async {
    if (artistId == null) {
      return (await _db.rawQuery(
        '$_songSelect ORDER BY RANDOM() LIMIT ?',
        [limit],
      ))
          .map(_song)
          .toList();
    }
    return (await _db.rawQuery(
      '$_songSelect WHERE (s.artist_id = ? OR s.album_id IN '
      '(SELECT id FROM albums WHERE artist_id = ?)) '
      'ORDER BY RANDOM() LIMIT ?',
      [artistId, artistId, limit],
    ))
        .map(_song)
        .toList();
  }

  /// Quelques identifiants de morceaux au hasard (sert à reconnaître un serveur).
  Future<List<String>> sampleSongIds(int n) async {
    final rows = await _db.rawQuery(
      'SELECT id FROM songs ORDER BY RANDOM() LIMIT ?',
      [n],
    );
    return [for (final r in rows) r['id'] as String];
  }

  /// Pochettes utiles : albums + artistes (les morceaux réutilisent celles des albums).
  Future<Set<String>> coverIds() async {
    final rows = await _db.rawQuery('''
      SELECT cover_art FROM albums WHERE cover_art IS NOT NULL
      UNION
      SELECT cover_art FROM artists WHERE cover_art IS NOT NULL''');
    return {for (final r in rows) r['cover_art'] as String};
  }

  /// Recherche locale : tous les mots doivent apparaître (sans accents ni casse).
  Future<SearchResult> search(String query) async {
    final tokens = normalize(query)
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return SearchResult(const [], const [], const []);

    String where(String col) =>
        tokens.map((_) => "$col LIKE ? ESCAPE '\\'").join(' AND ');
    final args = tokens.map((t) => '%${_escapeLike(t)}%').toList();

    final artists = await _db.query('artists',
        where: where('sort'), whereArgs: args, orderBy: 'sort', limit: 10);
    final albums = await _db.query('albums',
        where: where('norm'), whereArgs: args, orderBy: 'sort', limit: 20);
    final songs = await _db.rawQuery(
      '$_songSelect WHERE ${where('s.norm')} ORDER BY s.sort, s.id LIMIT 40',
      args,
    );

    return SearchResult(
      artists.map(_artist).toList(),
      albums.map(_album).toList(),
      songs.map(_song).toList(),
    );
  }

  // ---------- Hors ligne ----------

  /// Morceaux pas encore téléchargés, regroupés par album et dans l'ordre des pistes.
  Future<List<String>> missingOfflineIds() async {
    final rows = await _db.rawQuery(
      'SELECT s.id AS id FROM songs s LEFT JOIN downloads d ON d.song_id = s.id '
      'WHERE d.song_id IS NULL ORDER BY s.album_id, s.disc, s.track, s.sort',
    );
    return [for (final r in rows) r['id'] as String];
  }

  Future<List<OfflineSong>> offlineSongs(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final marks = List.filled(ids.length, '?').join(',');
    final rows = await _db.rawQuery(
      'SELECT s.id AS id, s.title AS title, s.album AS album, s.track AS track, '
      's.disc AS disc, s.suffix AS suffix, s.size AS size, '
      'COALESCE(a.artist, s.artist) AS artist '
      'FROM songs s LEFT JOIN albums a ON a.id = s.album_id WHERE s.id IN ($marks)',
      ids,
    );
    final byId = {
      for (final r in rows)
        r['id'] as String: OfflineSong(
          id: r['id'] as String,
          title: (r['title'] as String?) ?? '',
          artist: (r['artist'] as String?) ?? '',
          album: (r['album'] as String?) ?? '',
          track: r['track'] as int?,
          disc: r['disc'] as int?,
          suffix: r['suffix'] as String?,
          size: r['size'] as int?,
        ),
    };
    return [for (final id in ids) if (byId[id] != null) byId[id]!];
  }

  Future<void> addDownload(String songId, String relPath, int size) => _db.insert(
        'downloads',
        {
          'song_id': songId,
          'path': relPath,
          'size': size,
          'ts': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<Map<String, String>> downloadPaths(Iterable<String> songIds) async {
    final ids = songIds.toList();
    final out = <String, String>{};
    for (var i = 0; i < ids.length; i += 400) {
      final chunk = ids.sublist(i, math.min(i + 400, ids.length));
      final marks = List.filled(chunk.length, '?').join(',');
      final rows = await _db.rawQuery(
        'SELECT song_id, path FROM downloads WHERE song_id IN ($marks)',
        chunk,
      );
      for (final r in rows) {
        out[r['song_id'] as String] = r['path'] as String;
      }
    }
    return out;
  }

  Future<List<DownloadRow>> allDownloads() async => [
        for (final r in await _db.rawQuery('SELECT song_id, path FROM downloads'))
          DownloadRow(r['song_id'] as String, r['path'] as String)
      ];

  /// Fichiers téléchargés dont le morceau n'existe plus dans la bibliothèque.
  Future<List<DownloadRow>> orphanDownloads() async => [
        for (final r in await _db.rawQuery(
          'SELECT d.song_id AS song_id, d.path AS path FROM downloads d '
          'LEFT JOIN songs s ON s.id = d.song_id WHERE s.id IS NULL',
        ))
          DownloadRow(r['song_id'] as String, r['path'] as String)
      ];

  Future<void> removeDownloads(Iterable<String> ids) async {
    final b = _db.batch();
    for (final id in ids) {
      b.delete('downloads', where: 'song_id = ?', whereArgs: [id]);
    }
    await b.commit(noResult: true);
  }

  Future<void> clearDownloads() => _db.delete('downloads');

  Future<OfflineStats> offlineStats() async {
    final d = (await _db.rawQuery(
      'SELECT COUNT(*) AS n, COALESCE(SUM(size), 0) AS b FROM downloads',
    ))
        .first;
    final m = (await _db.rawQuery(
      'SELECT COUNT(*) AS n, COALESCE(SUM(s.size), 0) AS b, '
      'COALESCE(SUM(CASE WHEN s.size IS NULL THEN 1 ELSE 0 END), 0) AS u '
      'FROM songs s LEFT JOIN downloads d ON d.song_id = s.id WHERE d.song_id IS NULL',
    ))
        .first;
    return OfflineStats(
      downloaded: (d['n'] as int?) ?? 0,
      downloadedBytes: (d['b'] as int?) ?? 0,
      missing: (m['n'] as int?) ?? 0,
      missingBytes: (m['b'] as int?) ?? 0,
      missingUnknownSize: (m['u'] as int?) ?? 0,
    );
  }
}
