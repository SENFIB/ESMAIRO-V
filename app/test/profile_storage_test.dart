import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/storage/secure_storage.dart';

class MemorySecureStorage extends SecureStorage {
  final values = <String, String>{};
  @override
  Future<void> write(String key, String value) async { values[key] = value; }
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> delete(String key) async { values.remove(key); }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('secrets are stored separately and restored on restart', () async {
    SharedPreferences.setMockInitialValues({});
    final secure = MemorySecureStorage();
    final repo = ProfileRepository(secure: secure);
    final profile = VpnProfile.create(provider: VpnProvider.wireguard,
      name: 'test', server: 'example.com', vpnType: VpnType.wireguard).copyWith(
      wireguard: const WireGuardConfig(privateKey: 'secret-key', publicKey: 'public',
        endpoint: 'example.com:51820', allowedIPs: '0.0.0.0/0', dns: '1.1.1.1'));
    await repo.addOrUpdate(profile);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('profiles').toString(), isNot(contains('secret-key')));
    expect(repo.exportJson(), isNot(contains('secret-key')));
    final restarted = ProfileRepository(secure: secure);
    await restarted.init();
    expect(restarted.profiles.single.wireguard!.privateKey, 'secret-key');
    await restarted.remove(profile.id);
    expect(secure.values, isEmpty);
  });

  test('legacy plaintext is migrated before metadata is rewritten', () async {
    final p = VpnProfile.create(provider: VpnProvider.wireguard,
      name: 'test', server: 'example.com', vpnType: VpnType.wireguard).copyWith(
      wireguard: const WireGuardConfig(privateKey: '', publicKey: 'public',
        endpoint: 'example.com:51820', allowedIPs: '0.0.0.0/0', dns: '1.1.1.1'));
    final data = p.toJson();
    (data['wireguard'] as Map<String, dynamic>)['privateKey'] = 'old-secret';
    SharedPreferences.setMockInitialValues({'profiles': [jsonEncode(data)]});
    final secure = MemorySecureStorage();
    final repo = ProfileRepository(secure: secure);
    await repo.init();
    expect(repo.profiles.single.wireguard!.privateKey, 'old-secret');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('profiles').toString(), isNot(contains('old-secret')));
    expect(secure.values.values.join(), contains('old-secret'));
  });
}
