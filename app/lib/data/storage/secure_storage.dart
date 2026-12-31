import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// OS-backed secure storage.
///
/// On Android this maps to the **Android Keystore**; on Windows to **DPAPI**
/// (and, where available, the Credential Manager). Secrets (passwords, WireGuard
/// private keys) are written here and referenced from the profile by key — never
/// serialised to disk as plaintext.
class SecureStorage {
  SecureStorage({FlutterSecureStorage? box}) : _box = box ?? const FlutterSecureStorage();

  final FlutterSecureStorage _box;

  static String passwordKey(String profileId) => 'esmairo:pw:$profileId';
  static String wgKeyKey(String profileId) => 'esmairo:wg:$profileId';
  static String wgPskKey(String profileId) => 'esmairo:wg-psk:$profileId';
  static String protocolSettingsKey(String profileId) =>
      'esmairo:protocol-settings:$profileId';

  Future<void> write(String key, String value) => _box.write(key: key, value: value);

  Future<String?> read(String key) => _box.read(key: key);

  Future<void> delete(String key) => _box.delete(key: key);

  Future<void> deleteAll() => _box.deleteAll();
}
