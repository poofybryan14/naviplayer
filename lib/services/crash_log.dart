import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class CrashLog {
  static const _maxChars = 64 * 1024;
  static File? _file;
  static Future<void> _chain = Future.value();
  static String? _lastMessage;
  static DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Incrémenté à chaque écriture (pour rafraîchir l'affichage).
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static Future<File> _open() async {
    final f = _file;
    if (f != null) return f;
    final base = await getApplicationSupportDirectory();
    return _file = File(p.join(base.path, 'crash.log'));
  }

  static void write(String where, Object error, [StackTrace? stack]) {
    final msg = '$where: $error';
    final now = DateTime.now();
    // Anti-boucle : même message répété en moins de 2 s
    if (msg == _lastMessage &&
        now.difference(_lastAt) < const Duration(seconds: 2)) {
      return;
    }
    _lastMessage = msg;
    _lastAt = now;
    debugPrint('[CrashLog] $msg');

    final trace = stack == null
        ? ''
        : stack.toString().split('\n').take(15).join('\n');
    _chain = _chain.then((_) async {
      try {
        final f = await _open();
        final entry = '[${now.toIso8601String()}] $msg\n$trace\n---\n';
        var all = (await f.exists() ? await f.readAsString() : '') + entry;
        if (all.length > _maxChars) all = all.substring(all.length - _maxChars);
        await f.writeAsString(all, flush: true);
        changes.value++;
      } catch (_) {}
    });
  }

  static Future<String> read() async {
    try {
      final f = await _open();
      return await f.exists() ? await f.readAsString() : '';
    } catch (_) {
      return '';
    }
  }

  static Future<void> clear() async {
    try {
      final f = await _open();
      if (await f.exists()) await f.delete();
    } catch (_) {}
    changes.value++;
  }
}