import 'dart:math' as math;
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'crash_log.dart';

/// Compteurs d'écoute d'un morceau sur tout l'historique.
class PlayStat {
  const PlayStat(this.plays, this.lastTs);
  final int plays;
  final int lastTs; // secondes depuis 1970 ; 0 = jamais écouté
}

class RecapEntry {
  const RecapEntry({
    required this.title,
    required this.subtitle,
    required this.coverArt,
    required this.plays,
    required this.seconds,
  });
  final String title;
  final String subtitle;
  final String? coverArt;
  final int plays;
  final int seconds; // estimation : durée des morceaux × écoutes
}

class YearRecap {
  const YearRecap({
    required this.year,
    required this.plays,
    required this.seconds,
    required this.distinctSongs,
    required this.distinctArtists,
    required this.discoveries,
    required this.topSongs,
    required this.topArtists,
    required this.topAlbums,
    required this.secondsByMonth,
    this.topHour,
    this.topWeekday,
    this.topDay,
    this.topDayPlays = 0,
    this.topDaySeconds = 0,
  });

  final int year;
  final int plays;
  final int seconds;
  final int distinctSongs;
  final int distinctArtists;
  final int discoveries; // morceaux écoutés pour la première fois cette année
  final List<RecapEntry> topSongs;
  final List<RecapEntry> topArtists;
  final List<RecapEntry> topAlbums;
  final List<int> secondsByMonth; // 12 valeurs, janvier en premier
  final int? topHour; // 0..23
  final int? topWeekday; // 0 = dimanche
  final String? topDay; // AAAA-MM-JJ
  final int topDayPlays;
  final int topDaySeconds;
}

/// Historique d'écoute. Base indépendante de la bibliothèque : jamais effacée
/// par la synchronisation ni par un changement de serveur.
class HistoryDb {
  HistoryDb._(this._db);
  final Database _db;
  bool _closed = false;

  /// Incrémenté à chaque écoute enregistrée (rafraîchit les compteurs affichés).
  final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static Future<HistoryDb> open() async {
    final path = p.join(await getDatabasesPath(), 'navi_history.db');
    final db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        // Les textes d'un morceau sont stockés une seule fois ici ;
        // chaque écoute n'est qu'une ligne de deux entiers.
        await db.execute('''
          CREATE TABLE tracks (
            sid INTEGER PRIMARY KEY AUTOINCREMENT,
            song_id TEXT NOT NULL UNIQUE,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            album TEXT NOT NULL,
            artist_id TEXT,
            album_id TEXT,
            cover_art TEXT,
            duration INTEGER NOT NULL DEFAULT 0,
            plays INTEGER NOT NULL DEFAULT 0,
            first_ts INTEGER NOT NULL,
            last_ts INTEGER NOT NULL
          )''');
        await db.execute(
            'CREATE TABLE plays (ts INTEGER NOT NULL, sid INTEGER NOT NULL)');
        await db.execute('CREATE INDEX idx_plays_ts ON plays(ts, sid)');
        await db.execute('CREATE INDEX idx_tracks_first ON tracks(first_ts)');
      },
    );
    return HistoryDb._(db);
  }

  Future<void> close() async {
    _closed = true;
    changes.dispose();
    await _db.close();
  }

  // ---------- Écriture : une transaction par écoute ----------

  Future<void> recordPlay(MediaItem item) async {
    if (_closed) return;
    try {
      final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final extras = item.extras;
      await _db.transaction((txn) async {
        final rows = await txn.query('tracks',
            columns: ['sid'],
            where: 'song_id = ?',
            whereArgs: [item.id],
            limit: 1);
        final int sid;
        if (rows.isEmpty) {
          sid = await txn.insert('tracks', {
            'song_id': item.id,
            'title': item.title,
            'artist': item.artist ?? '',
            'album': item.album ?? '',
            'artist_id': extras?['artistId'] as String?,
            'album_id': extras?['albumId'] as String?,
            'cover_art': extras?['coverArt'] as String?,
            'duration': item.duration?.inSeconds ?? 0,
            'plays': 1,
            'first_ts': ts,
            'last_ts': ts,
          });
        } else {
          sid = rows.first['sid'] as int;
          await txn.rawUpdate(
            'UPDATE tracks SET plays = plays + 1, last_ts = ? WHERE sid = ?',
            [ts, sid],
          );
        }
        await txn.insert('plays', {'ts': ts, 'sid': sid});
      });
      if (!_closed) changes.value++;
    } catch (e, st) {
      CrashLog.write('Historique', e, st); // ne doit jamais gêner la lecture
    }
  }

  // ---------- Lecture ----------

  Future<int> totalPlays() async =>
      Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM plays')) ?? 0;

  /// Compteurs pour une liste de morceaux (par lots : limite de variables SQLite).
  Future<Map<String, PlayStat>> playStats(Iterable<String> songIds) async {
    final ids = songIds.toList();
    final out = <String, PlayStat>{};
    for (var i = 0; i < ids.length; i += 400) {
      final chunk = ids.sublist(i, math.min(i + 400, ids.length));
      final marks = List.filled(chunk.length, '?').join(',');
      final rows = await _db.rawQuery(
        'SELECT song_id, plays, last_ts FROM tracks WHERE song_id IN ($marks)',
        chunk,
      );
      for (final r in rows) {
        out[r['song_id'] as String] = PlayStat(
          (r['plays'] as int?) ?? 0,
          (r['last_ts'] as int?) ?? 0,
        );
      }
    }
    return out;
  }

  /// Années ayant au moins une écoute, la plus récente en premier.
  Future<List<int>> years() async {
    final rows = await _db.rawQuery(
      "SELECT DISTINCT CAST(strftime('%Y', ts, 'unixepoch', 'localtime') AS INTEGER) AS y "
          'FROM plays ORDER BY y DESC',
    );
    final ys = [for (final r in rows) if (r['y'] is int) r['y'] as int];
    return ys.isEmpty ? [DateTime.now().year] : ys;
  }

  Future<YearRecap> yearRecap(int year) async {
    final start = DateTime(year).millisecondsSinceEpoch ~/ 1000;
    final end = DateTime(year + 1).millisecondsSinceEpoch ~/ 1000;
    final args = <Object?>[start, end];
    const base =
        'FROM plays p JOIN tracks t ON t.sid = p.sid WHERE p.ts >= ? AND p.ts < ?';

    Future<List<RecapEntry>> top(String sql) async =>
        (await _db.rawQuery(sql, args))
            .map((r) => RecapEntry(
          title: (r['title'] as String?) ?? '',
          subtitle: (r['sub'] as String?) ?? '',
          coverArt: r['cover'] as String?,
          plays: (r['c'] as int?) ?? 0,
          seconds: (r['secs'] as int?) ?? 0,
        ))
            .toList();

    final tot = (await _db.rawQuery(
      'SELECT COUNT(*) AS plays, COALESCE(SUM(t.duration), 0) AS secs, '
          'COUNT(DISTINCT p.sid) AS songs, COUNT(DISTINCT t.artist) AS artists $base',
      args,
    ))
        .first;

    final topSongs = await top(
      'SELECT t.title AS title, t.artist AS sub, t.cover_art AS cover, '
          'COUNT(*) AS c, COALESCE(SUM(t.duration), 0) AS secs $base '
          'GROUP BY p.sid ORDER BY c DESC, secs DESC, t.title LIMIT 10',
    );
    final topArtists = await top(
      "SELECT t.artist AS title, '' AS sub, MAX(t.cover_art) AS cover, "
          'COUNT(*) AS c, COALESCE(SUM(t.duration), 0) AS secs $base '
          "AND t.artist <> '' GROUP BY t.artist ORDER BY c DESC, secs DESC LIMIT 5",
    );
    final topAlbums = await top(
      'SELECT MAX(t.album) AS title, MAX(t.artist) AS sub, MAX(t.cover_art) AS cover, '
          'COUNT(*) AS c, COALESCE(SUM(t.duration), 0) AS secs $base '
          "AND t.album <> '' GROUP BY COALESCE(t.album_id, t.album) "
          'ORDER BY c DESC, secs DESC LIMIT 5',
    );

    final byMonth = List<int>.filled(12, 0);
    for (final r in await _db.rawQuery(
      "SELECT CAST(strftime('%m', p.ts, 'unixepoch', 'localtime') AS INTEGER) AS m, "
          'COALESCE(SUM(t.duration), 0) AS secs $base GROUP BY m',
      args,
    )) {
      final m = (r['m'] as int?) ?? 0;
      if (m >= 1 && m <= 12) byMonth[m - 1] = (r['secs'] as int?) ?? 0;
    }

    Future<int?> topBucket(String format, String alias) async {
      final rows = await _db.rawQuery(
        "SELECT CAST(strftime('$format', p.ts, 'unixepoch', 'localtime') AS INTEGER) AS $alias, "
            'COUNT(*) AS c FROM plays p WHERE p.ts >= ? AND p.ts < ? '
            'GROUP BY $alias ORDER BY c DESC, $alias LIMIT 1',
        args,
      );
      return rows.isEmpty ? null : rows.first[alias] as int?;
    }

    final dayRows = await _db.rawQuery(
      "SELECT strftime('%Y-%m-%d', p.ts, 'unixepoch', 'localtime') AS d, "
          'COUNT(*) AS c, COALESCE(SUM(t.duration), 0) AS secs $base '
          'GROUP BY d ORDER BY c DESC, d LIMIT 1',
      args,
    );

    final discoveries = Sqflite.firstIntValue(await _db.rawQuery(
      'SELECT COUNT(*) FROM tracks WHERE first_ts >= ? AND first_ts < ?',
      args,
    )) ??
        0;

    return YearRecap(
      year: year,
      plays: (tot['plays'] as int?) ?? 0,
      seconds: (tot['secs'] as int?) ?? 0,
      distinctSongs: (tot['songs'] as int?) ?? 0,
      distinctArtists: (tot['artists'] as int?) ?? 0,
      discoveries: discoveries,
      topSongs: topSongs,
      topArtists: topArtists,
      topAlbums: topAlbums,
      secondsByMonth: byMonth,
      topHour: await topBucket('%H', 'h'),
      topWeekday: await topBucket('%w', 'w'),
      topDay: dayRows.isEmpty ? null : dayRows.first['d'] as String?,
      topDayPlays: dayRows.isEmpty ? 0 : (dayRows.first['c'] as int?) ?? 0,
      topDaySeconds: dayRows.isEmpty ? 0 : (dayRows.first['secs'] as int?) ?? 0,
    );
  }

  // ---------- Export (écriture par pages : mémoire constante) ----------

  /// JSON complet : { tracks: [...], plays: [[ts, sid], ...] }. Retourne le nombre d'écoutes.
  Future<int> writeJson(IOSink out) async {
    out.write('{"format":"navi-history","version":1,'
        '"exportedAt":${jsonEncode(DateTime.now().toIso8601String())},"tracks":[');

    var first = true;
    var lastSid = 0;
    while (true) {
      final rows = await _db.rawQuery(
        'SELECT sid, song_id, title, artist, album, artist_id, album_id, '
            'cover_art, duration, plays, first_ts, last_ts '
            'FROM tracks WHERE sid > ? ORDER BY sid LIMIT 1000',
        [lastSid],
      );
      if (rows.isEmpty) break;
      for (final r in rows) {
        if (!first) out.write(',');
        first = false;
        out.write(jsonEncode(r));
        lastSid = r['sid'] as int;
      }
      await out.flush();
    }

    out.write('],"plays":[');
    first = true;
    var lastRowId = 0;
    var count = 0;
    while (true) {
      final rows = await _db.rawQuery(
        'SELECT rowid AS rid, ts, sid FROM plays WHERE rowid > ? ORDER BY rowid LIMIT 5000',
        [lastRowId],
      );
      if (rows.isEmpty) break;
      for (final r in rows) {
        if (!first) out.write(',');
        first = false;
        out.write('[${r['ts']},${r['sid']}]');
        lastRowId = r['rid'] as int;
        count++;
      }
      await out.flush();
    }
    out.write(']}');
    return count;
  }

  /// CSV pour tableur : une ligne par écoute. Retourne le nombre d'écoutes.
  Future<int> writeCsv(IOSink out) async {
    String esc(Object? v) {
      final s = (v ?? '').toString();
      final needsQuotes =
          s.contains(';') || s.contains('"') || s.contains('\n') || s.contains('\r');
      return needsQuotes ? '"${s.replaceAll('"', '""')}"' : s;
    }

    String two(int n) => n.toString().padLeft(2, '0');

    out.write('\uFEFF'); // BOM : Excel lit correctement les accents
    out.write('date;heure;titre;artiste;album;duree_s;id_morceau\r\n');

    var lastRowId = 0;
    var count = 0;
    while (true) {
      final rows = await _db.rawQuery(
        'SELECT p.rowid AS rid, p.ts AS ts, t.title AS title, t.artist AS artist, '
            't.album AS album, t.duration AS dur, t.song_id AS song_id '
            'FROM plays p JOIN tracks t ON t.sid = p.sid '
            'WHERE p.rowid > ? ORDER BY p.rowid LIMIT 3000',
        [lastRowId],
      );
      if (rows.isEmpty) break;
      for (final r in rows) {
        final d = DateTime.fromMillisecondsSinceEpoch((r['ts'] as int) * 1000);
        out.write(
          '${d.year}-${two(d.month)}-${two(d.day)};'
              '${two(d.hour)}:${two(d.minute)}:${two(d.second)};'
              '${esc(r['title'])};${esc(r['artist'])};${esc(r['album'])};'
              '${r['dur']};${esc(r['song_id'])}\r\n',
        );
        lastRowId = r['rid'] as int;
        count++;
      }
      await out.flush();
    }
    return count;
  }
}