import 'package:flutter_test/flutter_test.dart';
import 'package:esmairo_v/core/models/log_entry.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';

void main() {
  group('VpnProfile serialization', () {
    test('Windows L2TP profile stores only the secure-store PSK reference', () {
      final profile = VpnProfile.create(
        provider: VpnProvider.windowsBuiltIn,
        name: 'VPNGate L2TP',
        server: '198.51.100.10',
        vpnType: VpnType.windowsL2tp,
      ).copyWith(
        windowsVpn: const WindowsVpnConfig(preSharedKeyRef: 'esmairo:windows-psk:test'),
      );
      final encoded = profile.toJson().toString();
      expect(encoded, contains('esmairo:windows-psk:test'));
      expect(encoded, isNot(contains('vpn')));
      final restored = VpnProfile.fromJson(profile.toJson());
      expect(restored.vpnType, VpnType.windowsL2tp);
      expect(restored.windowsVpn?.preSharedKeyRef, 'esmairo:windows-psk:test');
    });

    test('round-trips without leaking the password value', () {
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
        ),
      );

      final json = p.toJson();
      // The raw password/private key must NEVER be in the serialized profile.
      final encoded = json.toString();
      expect(encoded.contains('SUPER_SECRET_KEY'), isFalse);

      final restored = VpnProfile.fromJson(json);
      expect(restored.name, 'My Server');
      expect(restored.wireguard?.privateKey, 'SUPER_SECRET_KEY');
      expect(restored.passwordRef, 'pw-123'); // only the ref, not the value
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
