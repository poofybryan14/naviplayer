import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'subsonic_api.dart';

/// Réglages du serveur : une adresse locale et/ou une adresse publique,
/// un seul identifiant et un seul mot de passe (c'est le même serveur).
class ServerSettings {
  const ServerSettings({
    this.localUrl,
    this.publicUrl,
    required this.user,
    required this.pass,
  });

  final String? localUrl;
  final String? publicUrl;
  final String user;
  final String pass;

  bool get hasAddress => localUrl != null || publicUrl != null;
}

class SettingsService {
  static const _storage = FlutterSecureStorage();

  static String? _blank(String? v) {
    final t = (v ?? '').trim();
    return t.isEmpty ? null : t;
  }

  Future<ServerSettings?> load() async {
    final user = await _storage.read(key: 'server_user');
    final pass = await _storage.read(key: 'server_pass');
    if (user == null || pass == null) return null;

    var local = _blank(await _storage.read(key: 'server_url_local'));
    var pub = _blank(await _storage.read(key: 'server_url_public'));

    // Migration : l'ancienne adresse unique devient locale ou publique selon sa forme
    final legacy = _blank(await _storage.read(key: 'server_url'));
    if (local == null && pub == null && legacy != null) {
      final normalized = SubsonicApi.normalizeBase(legacy);
      if (SubsonicApi.isPrivateHost(normalized)) {
        local = normalized;
      } else {
        pub = normalized;
      }
      await save(localUrl: local, publicUrl: pub, user: user, pass: pass);
      await _storage.delete(key: 'server_url');
    }

    if (local == null && pub == null) return null;
    return ServerSettings(localUrl: local, publicUrl: pub, user: user, pass: pass);
  }

  Future<void> save({
    String? localUrl,
    String? publicUrl,
    required String user,
    required String pass,
  }) async {
    await _write('server_url_local', localUrl);
    await _write('server_url_public', publicUrl);
    await _storage.write(key: 'server_user', value: user);
    await _storage.write(key: 'server_pass', value: pass);
  }

  Future<void> _write(String key, String? value) => value == null
      ? _storage.delete(key: key)
      : _storage.write(key: key, value: value);

  /// Dernière adresse qui a répondu : l'application démarre dessus sans attendre.
  Future<String?> loadLastBase() => _storage.read(key: 'server_last_base');

  Future<void> saveLastBase(String base) =>
      _storage.write(key: 'server_last_base', value: base);
}
