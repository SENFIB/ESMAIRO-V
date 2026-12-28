import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/storage/secure_storage.dart';

class MemorySecretStore implements SecretStore {
  final values = <String, String>{};

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<void> deleteAll() async => values.clear();

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

class OneShotFailingSecretStore extends MemorySecretStore {
  String? failDeleteKey;

  @override
  Future<void> delete(String key) async {
    if (key == failDeleteKey) {
      failDeleteKey = null;
      throw StateError('injected secure-storage failure');
    }
    await super.delete(key);
  }
}

const metadata = VpnGateMetadata(
  countryCode: 'JP',
  countryName: 'Japan',
  publishedIp: '203.0.113.7',
  publishedFormats: [VpnType.l2tpIpsec],
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('concurrent unnamed VPN Gate profiles get unique sequential names', () async {
    final secrets = MemorySecretStore();
    final repository = ProfileRepository(secure: secrets);
    await repository.init();
    final created = await Future.wait([
      repository.createVpnGateProfile(
        requestedName: '',
        server: '203.0.113.1',
        protocol: VpnType.l2tpIpsec,
        metadata: metadata,
      ),
      repository.createVpnGateProfile(
        requestedName: '  ',
        server: '203.0.113.2',
        protocol: VpnType.l2tpIpsec,
        metadata: metadata,
      ),
      repository.createVpnGateProfile(
        requestedName: '',
        server: '203.0.113.3',
        protocol: VpnType.l2tpIpsec,
        metadata: metadata,
      ),
    ]);
    expect(created.map((profile) => profile.name), ['VPN 1', 'VPN 2', 'VPN 3']);
    expect(
      await secrets.read(SecureStorage.passwordKey(created.first.id)),
      'vpn',
    );
    expect(
      await secrets.read(SecureStorage.preSharedKey(created.first.id)),
      'vpn',
    );
  });

  test('normal profiles use the lowest free VPN number atomically and persist', () async {
    final secrets = MemorySecretStore();
    final repository = ProfileRepository(secure: secrets);
    await repository.init();
    final first = _manualProfile('vpn-1.example.com');
    final second = _manualProfile('vpn-2.example.com');
    final third = _manualProfile('vpn-3.example.com');

    await Future.wait([
      repository.addOrUpdate(first, password: 'secret-1'),
      repository.addOrUpdate(second, password: 'secret-2'),
      repository.addOrUpdate(third, password: 'secret-3'),
    ]);
    expect(repository.profiles.map((profile) => profile.name),
        ['VPN 1', 'VPN 2', 'VPN 3']);

    await repository.remove(second.id);
    final replacement = _manualProfile('vpn-4.example.com');
    await repository.addOrUpdate(replacement, password: 'secret-4');
    expect(
      repository.profiles.firstWhere((item) => item.id == replacement.id).name,
      'VPN 2',
    );
    expect(
      repository.profiles.firstWhere((item) => item.id == third.id).name,
      'VPN 3',
    );

    final restored = ProfileRepository(secure: secrets);
    await restored.init();
    expect(
      restored.profiles.firstWhere((item) => item.id == replacement.id).name,
      'VPN 2',
    );
    expect(restored.profiles.any((item) => item.id == first.id), isTrue);
  });

  test('duplicate uses the lowest free VPN number without changing source ID', () async {
    final repository = ProfileRepository(secure: MemorySecretStore());
    await repository.init();
    final source = _manualProfile('source.example.com').copyWith(name: 'Office');
    await repository.addOrUpdate(source, password: 'secret');
    final copy = await repository.duplicate(source.id);
    expect(copy.name, 'VPN 1');
    expect(copy.id, isNot(source.id));
    expect(repository.profiles.firstWhere((item) => item.id == source.id).name,
        'Office');
  });

  test('OpenVPN defaults are applied only when format documents auth-user-pass', () async {
    final secrets = MemorySecretStore();
    final repository = ProfileRepository(secure: secrets);
    await repository.init();
    final profile = await repository.createVpnGateProfile(
      requestedName: '',
      server: '203.0.113.31',
      protocol: VpnType.openvpn,
      metadata: const VpnGateMetadata(
        publishedFormats: [VpnType.openvpn],
      ),
      openvpn: const OpenVpnConfig(
        configText:
            'client\nremote vpn.example.test 1194\nremote-cert-tls server\nauth-user-pass',
      ),
    );
    expect(profile.username, 'vpn');
    expect(await repository.connectionSecrets(profile), {'password': 'vpn'});

    await expectLater(
      repository.createVpnGateProfile(
        requestedName: '',
        server: '203.0.113.33',
        protocol: VpnType.openvpn,
        metadata: const VpnGateMetadata(
          publishedFormats: [VpnType.openvpn],
        ),
        openvpn: const OpenVpnConfig(
          configText:
            'client\nremote vpn.example.test 1194\nremote-cert-tls server\nauth-user-pass credentials.txt',
        ),
      ),
      throwsA(isA<ProfileRepositoryException>()),
    );

    final certificateOnly = await repository.createVpnGateProfile(
      requestedName: '',
      server: '203.0.113.32',
      protocol: VpnType.openvpn,
      metadata: const VpnGateMetadata(
        publishedFormats: [VpnType.openvpn],
      ),
      openvpn: const OpenVpnConfig(
        configText:
            'client\nremote vpn.example.test 1194\nremote-cert-tls server\n<cert>\nCERTIFICATE MATERIAL\n</cert>',
      ),
    );
    expect(certificateOnly.username, isNull);
    expect(await repository.connectionSecrets(certificateOnly), isEmpty);
  });

  test('VPN Gate L2TP and SoftEther map vpn credentials into connection pipeline', () async {
    final repository = ProfileRepository(secure: MemorySecretStore());
    await repository.init();
    final l2tp = await repository.createVpnGateProfile(
      requestedName: '',
      server: '203.0.113.40',
      protocol: VpnType.l2tpIpsec,
      metadata: metadata,
    );
    expect(l2tp.username, 'vpn');
    expect(
      await repository.connectionSecrets(l2tp),
      {'password': 'vpn', 'preSharedKey': 'vpn'},
    );

    final softEther = await repository.createVpnGateProfile(
      requestedName: '',
      server: '203.0.113.41',
      protocol: VpnType.softEther,
      metadata: const VpnGateMetadata(
        publishedFormats: [VpnType.softEther],
      ),
    );
    expect(softEther.username, 'vpn');
    expect(
      await repository.connectionSecrets(softEther),
      {'password': 'vpn'},
    );
  });

  test('separate repository instances coordinate through persisted lock state', () async {
    final secrets = MemorySecretStore();
    final firstRepository = ProfileRepository(secure: secrets);
    final secondRepository = ProfileRepository(secure: secrets);
    await Future.wait([firstRepository.init(), secondRepository.init()]);
    final created = await Future.wait([
      _create(firstRepository, '203.0.113.21'),
      _create(secondRepository, '203.0.113.22'),
    ]);
    expect(created.map((profile) => profile.name).toSet(), {'VPN 1', 'VPN 2'});
  });

  test('lowest deleted VPN number is reused without renaming existing profiles', () async {
    final repository = ProfileRepository(secure: MemorySecretStore());
    await repository.init();
    final first = await _create(repository, '203.0.113.1');
    final second = await _create(repository, '203.0.113.2');
    final third = await _create(repository, '203.0.113.3');
    await repository.remove(second.id);
    final replacement = await _create(repository, '203.0.113.4');

    expect(first.name, 'VPN 1');
    expect(third.name, 'VPN 3');
    expect(replacement.name, 'VPN 2');
  });

  test('custom name is preserved exactly and duplicate is rejected', () async {
    final repository = ProfileRepository(secure: MemorySecretStore());
    await repository.init();
    final profile = await repository.createVpnGateProfile(
      requestedName: '  Tokyo Relay  ',
      server: '203.0.113.8',
      protocol: VpnType.l2tpIpsec,
      metadata: metadata,
    );
    expect(profile.name, '  Tokyo Relay  ');
    await expectLater(
      repository.createVpnGateProfile(
        requestedName: 'tokyo relay',
        server: '203.0.113.9',
        protocol: VpnType.l2tpIpsec,
        metadata: metadata,
      ),
      throwsA(isA<ProfileRepositoryException>()),
    );
  });

  test('names and stable IDs survive repository restart', () async {
    final secrets = MemorySecretStore();
    final repository = ProfileRepository(secure: secrets);
    await repository.init();
    final original = await _create(repository, '203.0.113.10');

    final restored = ProfileRepository(secure: secrets);
    await restored.init();
    expect(restored.vpnGateProfiles.single.name, 'VPN 1');
    expect(restored.vpnGateProfiles.single.id, original.id);
  });

  test('secure-store failure rolls profile and secrets back atomically', () async {
    final secrets = OneShotFailingSecretStore();
    final repository = ProfileRepository(secure: secrets);
    await repository.init();
    final wireguard = VpnProfile.create(
      name: 'Transactional profile',
      server: 'vpn.example.com',
      vpnType: VpnType.wireguard,
      wireguard: const WireGuardConfig(
        addresses: '10.0.0.2/32',
        publicKey: 'peer-public-key',
        endpoint: 'vpn.example.com:51820',
        allowedIPs: '0.0.0.0/0',
        dns: '',
      ),
    );
    await repository.addOrUpdate(
      wireguard,
      wgPrivateKey: 'original-private-key',
    );

    final changed = wireguard.copyWith(
      vpnType: VpnType.ikev2,
      username: 'alice',
      clearWireguard: true,
      ikev2: const Ikev2Config(authType: 'eap-mschapv2'),
    );
    secrets.failDeleteKey = SecureStorage.preSharedKey(wireguard.id);
    await expectLater(
      repository.addOrUpdate(changed, password: 'new-password'),
      throwsStateError,
    );

    expect(repository.profiles.single.vpnType, VpnType.wireguard);
    expect(
      await repository.connectionSecrets(wireguard),
      {'wireguardPrivateKey': 'original-private-key'},
    );
  });

  test('protocol changes remove incompatible secrets from secure storage', () async {
    final secrets = MemorySecretStore();
    final repository = ProfileRepository(secure: secrets);
    await repository.init();
    final wireguard = VpnProfile.create(
      name: 'Changing profile',
      server: 'vpn.example.com',
      vpnType: VpnType.wireguard,
      wireguard: const WireGuardConfig(
        addresses: '10.0.0.2/32',
        publicKey: 'peer-public-key',
        endpoint: 'vpn.example.com:51820',
        allowedIPs: '0.0.0.0/0, ::/0',
        dns: '',
      ),
    );
    await repository.addOrUpdate(
      wireguard,
      password: 'must-not-be-stored',
      wgPrivateKey: 'wg-private-key',
      preSharedKey: 'must-not-be-stored',
    );
    expect(
      await secrets.read(SecureStorage.privateKeyKey(wireguard.id)),
      'wg-private-key',
    );
    expect(await secrets.read(SecureStorage.passwordKey(wireguard.id)), isNull);
    expect(await secrets.read(SecureStorage.preSharedKey(wireguard.id)), isNull);

    final ikev2 = wireguard.copyWith(
      vpnType: VpnType.ikev2,
      username: 'alice',
      clearWireguard: true,
      ikev2: const Ikev2Config(
        identity: 'alice',
        authType: 'eap-mschapv2',
      ),
    );
    await repository.addOrUpdate(ikev2, password: 'ike-password');

    expect(await secrets.read(SecureStorage.privateKeyKey(ikev2.id)), isNull);
    expect(
      await secrets.read(SecureStorage.passwordKey(ikev2.id)),
      'ike-password',
    );
    expect(
      await repository.connectionSecrets(ikev2),
      {'password': 'ike-password'},
    );
  });

  test('ordinary OpenVPN auth-user-pass keeps the entered username', () async {
    final secrets = MemorySecretStore();
    final repository = ProfileRepository(secure: secrets);
    await repository.init();
    final profile = VpnProfile.create(
      name: 'Office OpenVPN',
      server: 'vpn.example.test',
      vpnType: VpnType.openvpn,
      username: 'alice',
      openvpn: const OpenVpnConfig(
        configText:
            'client\nremote vpn.example.test 1194\nremote-cert-tls server\nauth-user-pass',
      ),
    );

    await repository.addOrUpdate(profile, password: 'secret-password');

    final saved = repository.profiles.single;
    expect(saved.username, 'alice');
    expect(await repository.connectionSecrets(saved), {
      'password': 'secret-password',
    });
  });
}

Future<VpnProfile> _create(ProfileRepository repository, String server) =>
    repository.createVpnGateProfile(
      requestedName: '',
      server: server,
      protocol: VpnType.l2tpIpsec,
      metadata: metadata,
    );

VpnProfile _manualProfile(String server) => VpnProfile.create(
      name: '',
      server: server,
      vpnType: VpnType.sstp,
      username: 'user',
    );
