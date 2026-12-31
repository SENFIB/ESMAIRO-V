import 'package:flutter_test/flutter_test.dart';
import 'package:esmairo_v/core/models/log_entry.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';

void main() {
  group('VpnProfile serialization', () {
    test('persists metadata without leaking WireGuard secrets', () {
      final p = VpnProfile.create(
        provider: VpnProvider.wireguard,
        name: 'My Server',
        server: 'vpn.example.com',
        vpnType: VpnType.wireguard,
        username: 'user',
      ).copyWith(
        passwordRef: 'pw-123',
        wireguard: const WireGuardConfig(
          privateKey: 'SUPER_SECRET_KEY',
          publicKey: 'pub',
          endpoint: 'vpn.example.com:51820',
          allowedIPs: '0.0.0.0/0, ::/0',
          dns: '1.1.1.1',
          presharedKey: 'ANOTHER_SECRET',
        ),
      );

      final json = p.toJson();
      final encoded = json.toString();
      expect(encoded.contains('SUPER_SECRET_KEY'), isFalse);
      expect(encoded.contains('ANOTHER_SECRET'), isFalse);

      final restored = VpnProfile.fromJson(json);
      expect(restored.name, 'My Server');
      expect(restored.wireguard?.privateKey, isEmpty);
      expect(restored.wireguard?.presharedKey, isEmpty);
      expect(restored.passwordRef, 'pw-123');
    });

    test('native request serialization is explicitly opt-in', () {
      final config = const WireGuardConfig(
        privateKey: 'PRIVATE',
        publicKey: 'PUBLIC',
        endpoint: 'vpn.example.com:51820',
        allowedIPs: '0.0.0.0/0',
        dns: '1.1.1.1',
        presharedKey: 'PSK',
      );
      final json = config.toJson(includeSecrets: true);
      expect(json['privateKey'], 'PRIVATE');
      expect(json['presharedKey'], 'PSK');
      expect(config.toJson()['privateKey'], isEmpty);
    });
  });

  group('Protocol selection serialization', () {
    test('every listed protocol round-trips without falling back to another type', () {
      for (final type in VpnType.values) {
        final profile = VpnProfile.create(
          provider: type.provider,
          name: 'Profile ${type.name}',
          server: 'vpn.example.com',
          vpnType: type,
          protocolSettings: {
            'transport': 'test-transport',
            'psk': 'do-not-export',
          },
        );
        final json = profile.toJson();
        expect(json['vpnType'], type.protocolId);
        expect(json.toString(), isNot(contains('do-not-export')));

        final restored = VpnProfile.fromJson(json);
        expect(restored.vpnType, type, reason: type.protocolId);
        expect(restored.provider, type.provider);
        expect(restored.protocolSettings['transport'], 'test-transport');
        expect(restored.protocolSettings['psk'], isEmpty);

        final legacyJson = Map<String, dynamic>.of(json)
          ..['vpnType'] = type.name;
        expect(VpnProfile.fromJson(legacyJson).vpnType, type);
      }
    });

    test('unknown protocol ids are rejected instead of silently changing type', () {
      final profile = VpnProfile.create(
        provider: VpnProvider.wireguard,
        name: 'Profile',
        server: 'vpn.example.com',
        vpnType: VpnType.wireguard,
      ).toJson()
        ..['vpnType'] = 'not-a-protocol';
      expect(() => VpnProfile.fromJson(profile), throwsFormatException);
    });
  });

  group('LogEntry / secret masking', () {
    test('maskSecret hides private keys', () {
      expect(maskSecret('abcdefghijklmnop'), 'ab••••op');
      expect(maskSecret(''), '(none)');
      expect(maskSecret(null), '(none)');
    });

    test('log entry serializes and restores', () {
      final e = LogEntry(level: LogLevel.success, category: LogCategory.connection, message: 'ok');
      final restored = LogEntry.fromJson(e.toJson());
      expect(restored.message, 'ok');
      expect(restored.level, LogLevel.success);
    });

    test('native diagnostic assignments and JSON secrets are masked', () {
      final diagnostic = sanitizeLogMessage(
        'native psk=shared-secret {"password": "two words"} pre-shared-key: another-secret',
      );
      expect(diagnostic, isNot(contains('shared-secret')));
      expect(diagnostic, isNot(contains('two words')));
      expect(diagnostic, isNot(contains('another-secret')));
      expect(diagnostic, contains('••••'));
      // Non-secret diagnostic context remains available.
      expect(diagnostic, contains('native'));
    });
  });
}
