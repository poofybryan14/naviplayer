import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ServerSettings {
  final String url, user, pass;
  const ServerSettings(this.url, this.user, this.pass);
}

class SettingsService {
  static const _storage = FlutterSecureStorage();

  Future<ServerSettings?> load() async {
    final url = await _storage.read(key: 'server_url');
    final user = await _storage.read(key: 'server_user');
    final pass = await _storage.read(key: 'server_pass');
    if (url == null || user == null || pass == null) return null;
    return ServerSettings(url, user, pass);
  }

  Future<void> save(String url, String user, String pass) async {
    await _storage.write(key: 'server_url', value: url);
    await _storage.write(key: 'server_user', value: user);
    await _storage.write(key: 'server_pass', value: pass);
  }
}