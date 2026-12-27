import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esmairo_v/core/engine/profile_validator.dart';
import 'package:esmairo_v/core/models/log_entry.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';

void main() {
  group('profile protocol isolation', () {
    test('changing protocol can clear stale transport configuration', () {
      final openVpn = VpnProfile.create(
        name: 'Imported',
        server: 'vpn.example.com',
        vpnType: VpnType.openvpn,
        openvpn: const OpenVpnConfig(configText: 'client\nremote vpn.example.com'),
      );

      final ikev2 = openVpn.copyWith(
        vpnType: VpnType.ikev2,
        clearOpenvpn: true,
        ikev2: const Ikev2Config(
          identity: 'alice',
          authType: 'eap-mschapv2',
        ),
        username: 'alice',
      );

      expect(ikev2.openvpn, isNull);
      expect(ikev2.ikev2, isNotNull);
      expect(ikev2.toJson()['openvpn'], isNull);
      expect(ikev2.id, openVpn.id);
    });

    test('IKEv2 EAP rejects a profile without username', () {
      final profile = VpnProfile.create(
        name: 'IKE',
        server: 'vpn.example.com',
        vpnType: VpnType.ikev2,
        ikev2: const Ikev2Config(authType: 'eap-mschapv2'),
      );
      expect(
        ProfileValidator.validate(profile).map((issue) => issue.code),
        contains('USERNAME_REQUIRED'),
      );
    });

    test('OpenVPN rejects external credential-file directives', () {
      final profile = VpnProfile.create(
        name: 'OpenVPN',
        server: 'vpn.example.com',
        vpnType: VpnType.openvpn,
        openvpn: const OpenVpnConfig(
          configText: 'client\nauth-user-pass credentials.txt',
        ),
      );
      expect(
        ProfileValidator.validate(profile).map((issue) => issue.code),
        contains('PRIVATE_MATERIAL_REFERENCE'),
      );
    });

    test('WireGuard accepts IPv4 and IPv6 interface CIDRs', () {
      final profile = VpnProfile.create(
        name: 'WireGuard',
        server: 'vpn.example.com',
        vpnType: VpnType.wireguard,
        wireguard: const WireGuardConfig(
          addresses: '10.0.0.2/32, fd00::2/128',
          publicKey: 'peer-public-key',
          endpoint: 'vpn.example.com:51820',
          allowedIPs: '0.0.0.0/0, ::/0',
          dns: '1.1.1.1, 2606:4700:4700::1111',
          persistentKeepalive: 25,
        ),
      );

      expect(ProfileValidator.validate(profile), isEmpty);
    });

    test('WireGuard rejects invalid CIDR, DNS, and keepalive values', () {
      final profile = VpnProfile.create(
        name: 'WireGuard',
        server: 'vpn.example.com',
        vpnType: VpnType.wireguard,
        wireguard: const WireGuardConfig(
          addresses: '10.0.0.2/33',
          publicKey: 'peer-public-key',
          endpoint: 'vpn.example.com:51820',
          allowedIPs: 'not-a-network',
          dns: 'dns.example.com',
          persistentKeepalive: 65536,
        ),
      );
      final codes =
          ProfileValidator.validate(profile).map((issue) => issue.code);

      expect(codes, contains('INVALID_WIREGUARD_NETWORK'));
      expect(codes, contains('INVALID_WIREGUARD_DNS'));
      expect(codes, contains('INVALID_KEEPALIVE'));
    });

    test('WireGuard rejects line breaks in peer values', () {
      final profile = VpnProfile.create(
        name: 'WireGuard',
        server: 'vpn.example.com',
        vpnType: VpnType.wireguard,
        wireguard: const WireGuardConfig(
          addresses: '10.0.0.2/32',
          publicKey: 'peer-public-key\nInjected = value',
          endpoint: 'vpn.example.com:51820',
          allowedIPs: '0.0.0.0/0',
          dns: '',
        ),
      );

      expect(
        ProfileValidator.validate(profile).map((issue) => issue.code),
        contains('INVALID_WIREGUARD_VALUE'),
      );
    });
  });

  group('diagnostic redaction', () {
    test('redacts common inline credentials', () {
      const raw = 'password=hunter2 psk:secret token = abc123';
      final sanitized = sanitizeLogMessage(raw);
      expect(sanitized, isNot(contains('hunter2')));
      expect(sanitized, isNot(contains('secret')));
      expect(sanitized, isNot(contains('abc123')));
      expect(sanitized, contains('[REDACTED]'));
    });

    test('redacts authorization headers and private-key blocks', () {
      const raw = 'Authorization: Bearer abc.def\n'
          '-----BEGIN PRIVATE KEY-----\nprivate-data\n'
          '-----END PRIVATE KEY-----';
      final sanitized = sanitizeLogMessage(raw);
      expect(sanitized, isNot(contains('abc.def')));
      expect(sanitized, isNot(contains('private-data')));
    });

    test('preserves ordinary network errors', () {
      const message = 'Connection to vpn.example.com timed out after 45 seconds.';
      expect(sanitizeLogMessage(message), message);
    });

    test('settings store redacts new and legacy persisted logs', () async {
      final legacy = LogEntry(
        level: LogLevel.error,
        category: LogCategory.connection,
        message: 'password=legacy-secret',
      );
      SharedPreferences.setMockInitialValues({
        'logs': <String>[jsonEncode(legacy.toJson())],
      });
      final store = SettingsStore();
      await store.init();
      expect(store.logs.single.message, isNot(contains('legacy-secret')));

      store.addLog(LogEntry(
        level: LogLevel.error,
        category: LogCategory.connection,
        message: 'token=new-secret',
      ));
      expect(store.logs.last.message, isNot(contains('new-secret')));
    });
  });
}
