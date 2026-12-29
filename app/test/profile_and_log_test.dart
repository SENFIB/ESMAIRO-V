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
  });
}
