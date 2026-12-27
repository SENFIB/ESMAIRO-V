import 'package:flutter_test/flutter_test.dart';
import 'package:esmairo_v/core/models/log_entry.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';

void main() {
  test('profile serialization never contains transport secrets', () {
    final profile = VpnProfile.create(
      name: 'WireGuard server',
      server: 'vpn.example.com',
      vpnType: VpnType.wireguard,
      wireguard: const WireGuardConfig(
        addresses: '10.0.0.2/32',
        publicKey: 'public-peer-key',
        endpoint: 'vpn.example.com:51820',
        allowedIPs: '0.0.0.0/0, ::/0',
        dns: '1.1.1.1',
      ),
    );
    final encoded = profile.toJson().toString();
    expect(encoded, isNot(contains('private')));
    expect(encoded, isNot(contains('password')));
    expect(encoded, isNot(contains('preSharedKey')));

    final restored = VpnProfile.fromJson(profile.toJson());
    expect(restored.id, profile.id);
    expect(restored.wireguard?.addresses, '10.0.0.2/32');
    expect(restored.wireguard?.publicKey, 'public-peer-key');
  });

  test('profile identity survives rename', () {
    final profile = VpnProfile.create(
      name: 'Old',
      server: 'vpn.example.com',
      vpnType: VpnType.ikev2,
    );
    expect(profile.copyWith(name: 'New').id, profile.id);
  });

  test('log secret masking hides private values', () {
    expect(maskSecret('abcdefghijklmnop'), 'ab••••op');
    expect(maskSecret(''), '(none)');
    expect(maskSecret(null), '(none)');
  });

  test('log entry serializes and restores', () {
    final entry = LogEntry(
      level: LogLevel.success,
      category: LogCategory.connection,
      message: 'ok',
    );
    final restored = LogEntry.fromJson(entry.toJson());
    expect(restored.message, 'ok');
    expect(restored.level, LogLevel.success);
  });
}
