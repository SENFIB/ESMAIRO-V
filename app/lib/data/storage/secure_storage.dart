import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class SecretStore {
  Future<void> write(String key, String value);
  Future<String?> read(String key);
  Future<void> delete(String key);
  Future<void> deleteAll();
}

/// OS-backed secure storage: Android Keystore-encrypted preferences and Windows
/// Credential Locker/DPAPI through flutter_secure_storage's platform backend.
class SecureStorage implements SecretStore {
  SecureStorage({FlutterSecureStorage? box})
      : _box = box ?? const FlutterSecureStorage();

  final FlutterSecureStorage _box;

  static String passwordKey(String profileId) => 'esmairo:password:$profileId';
  static String privateKeyKey(String profileId) => 'esmairo:wg-key:$profileId';
  static String preSharedKey(String profileId) => 'esmairo:psk:$profileId';
  static String openVpnPrivateKey(String profileId) =>
      'esmairo:openvpn-private-key:$profileId';
  static String openVpnTlsAuthKey(String profileId) =>
      'esmairo:openvpn-tls-auth:$profileId';
  static String openVpnTlsCryptKey(String profileId) =>
      'esmairo:openvpn-tls-crypt:$profileId';
  static String openVpnPkcs12(String profileId) =>
      'esmairo:openvpn-pkcs12:$profileId';

  @override
  Future<void> write(String key, String value) =>
      _box.write(key: key, value: value);

  @override
  Future<String?> read(String key) => _box.read(key: key);

  @override
  Future<void> delete(String key) => _box.delete(key: key);

  @override
  Future<void> deleteAll() => _box.deleteAll();
}
