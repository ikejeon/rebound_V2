import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The invitation key, held in the platform's secure storage.
abstract final class BetaKey {
  static const _storage = FlutterSecureStorage();
  static const _name = 'beta_token';
  static final _format = RegExp(r'^[A-Za-z0-9_-]{43}$');

  static bool isWellFormed(String key) => _format.hasMatch(key);

  /// An unreadable key is treated as missing; the app then asks for it again.
  static Future<String?> read() async {
    try {
      return await _storage.read(key: _name);
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String key) =>
      _storage.write(key: _name, value: key);
}
