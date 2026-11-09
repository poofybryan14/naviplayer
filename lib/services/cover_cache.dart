import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'subsonic_api.dart';

/// Cache persistant des pochettes : un fichier par pochette, une seule taille.
/// Aucune requête réseau hors de [download], appelé uniquement par la synchro.
class CoverCache {
  CoverCache._(this._dir, this._have, this._missing);

  static const int px = 500; // taille unique demandée au serveur
  static CoverCache? _instance;
  static CoverCache get instance => _instance!;

  final Directory _dir;
  final Set<String> _have; // pochettes présentes (index en mémoire)
  final Set<String> _missing; // pochettes que le serveur n'a pas (404)
  int? _bytes;
  Future<int>? _computing;

  static Future<void> init() async {
    // Dossier de données (et non de cache) : Android ne le purge pas tout seul
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'covers'));
    await dir.create(recursive: true);

    final have = <String>{};
    final missing = <String>{};
    await for (final e in dir.list()) {
      if (e is! File) continue;
      final name = p.basename(e.path);
      if (name.endsWith('.img')) {
        have.add(name.substring(0, name.length - 4));
      } else if (name.endsWith('.none')) {
        missing.add(name.substring(0, name.length - 5));
      } else if (name.endsWith('.tmp')) {
        try {
          await e.delete(); // téléchargement interrompu
        } catch (_) {}
      }
    }
    _instance = CoverCache._(dir, have, missing);
  }

  String _key(String id) => id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  File _file(String key) => File(p.join(_dir.path, '$key.img'));

  int get count => _have.length;
  bool has(String id) => _have.contains(_key(id));
  bool isMissing(String id) => _missing.contains(_key(id));

  /// Fichier local de la pochette, ou null (jamais de réseau).
  File? fileIfCached(String id) {
    final k = _key(id);
    return _have.contains(k) ? _file(k) : null;
  }

  /// Télécharge une pochette et la persiste. Retourne false si le serveur n'en a pas.
  Future<bool> download(SubsonicApi api, String id,
      {CancelToken? cancelToken}) async {
    final key = _key(id);
    final bytes = await api.fetchCover(id, size: px, cancelToken: cancelToken);
    if (bytes == null || bytes.isEmpty) {
      await File(p.join(_dir.path, '$key.none')).writeAsBytes(const <int>[]);
      _missing.add(key);
      return false;
    }
    final tmp = File(p.join(_dir.path, '$key.tmp'));
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(_file(key).path); // écriture atomique
    _have.add(key);
    final b = _bytes;
    if (b != null) _bytes = b + bytes.length;
    return true;
  }

  /// Supprime les pochettes qui ne sont plus utilisées par la bibliothèque.
  Future<void> retainOnly(Set<String> ids) async {
    if (ids.isEmpty) return;
    final keep = ids.map(_key).toSet();
    for (final k in _have.where((k) => !keep.contains(k)).toList()) {
      try {
        final f = _file(k);
        final len = await f.length();
        await f.delete();
        final b = _bytes;
        if (b != null) _bytes = b - len;
      } catch (_) {}
      _have.remove(k);
    }
    for (final k in _missing.where((k) => !keep.contains(k)).toList()) {
      try {
        await File(p.join(_dir.path, '$k.none')).delete();
      } catch (_) {}
      _missing.remove(k);
    }
  }

  /// Taille occupée sur le disque (calculée une fois, puis tenue à jour).
  Future<int> sizeBytes() async {
    final cached = _bytes;
    if (cached != null) return cached;
    return _computing ??= _computeSize();
  }

  Future<int> _computeSize() async {
    var total = 0;
    for (final k in _have.toList()) {
      try {
        total += await _file(k).length();
      } catch (_) {}
    }
    _bytes = total;
    _computing = null;
    return total;
  }

  Future<void> _clearFiles() async {
    await for (final e in _dir.list()) {
      try {
        await e.delete();
      } catch (_) {}
    }
    _have.clear();
    _missing.clear();
    _bytes = 0;
  }

  /// Vide toutes les pochettes (fichiers + images décodées en mémoire).
  static Future<void> clear() async {
    await instance._clearFiles();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  }
}