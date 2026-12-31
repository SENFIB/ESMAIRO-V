import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/network_settings.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/repositories/history_store.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/data/storage/secure_storage.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';

class _MemorySecureStorage extends SecureStorage {
  final values = <String, String>{};

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }

  @override
  Future<void> deleteAll() async => values.clear();
}

class _FakeBridge extends NativeVpnBridge {
  final states = StreamController<ConnectionStateData>.broadcast();
  final stats = StreamController<TransferStats>.broadcast();
  int connectCalls = 0;

  @override
  Stream<ConnectionStateData> get stateStream => states.stream;

  @override
  Stream<TransferStats> get statsStream => stats.stream;

  @override
  Future<void> connect({
    required VpnProfile profile,
    required List<SplitRule> rules,
    required TunnelMode mode,
    required NetworkSettings settings,
    Map<String, String> secrets = const {},
  }) async {
    connectCalls++;
  }

  @override
  Future<void> disconnect() async {}

  @override
  void dispose() {
    states.close();
    stats.close();
    super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    debugDefaultTargetPlatformOverride = null;
  });

  for (final platformId in ['android', 'windows']) {
    test('every unsupported engine is blocked without fake Connected on $platformId', () async {
      final history = HistoryStore();
      await history.init();
      final settings = SettingsStore();
      await settings.init();
      final profiles = ProfileRepository(secure: _MemorySecureStorage());
      await profiles.init();
      final split = SplitTunnelStore();
      await split.init();
      final bridge = _FakeBridge();
      final controller = ConnectionController(
        bridge: bridge,
        profiles: profiles,
        split: split,
        settings: settings,
        history: history,
        platformId: platformId,
      );
      addTearDown(() {
        controller.dispose();
        bridge.dispose();
      });

      for (final type in VpnType.values.where(
        (type) => type != VpnType.wireguard && type != VpnType.ikev2,
      )) {
        final profile = VpnProfile.create(
          provider: type.provider,
          name: '${type.protocolId} profile',
          server: 'vpn.example.com',
          vpnType: type,
        );
        await controller.connect(profile);
        expect(bridge.connectCalls, 0, reason: '${platformId}/${type.protocolId}');
        expect(history.entries, isEmpty, reason: '${platformId}/${type.protocolId}');
        expect(controller.state.status, isNot(ConnectionStatus.connected));
        expect(controller.state.status, ConnectionStatus.error);
      }
    });
  }
}
