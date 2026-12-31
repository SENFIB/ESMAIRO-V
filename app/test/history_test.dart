import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esmairo_v/core/engine/protocol_capability.dart';
import 'package:esmairo_v/core/engine/vpn_engine.dart';
import 'package:esmairo_v/core/models/connection_history.dart';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/network_settings.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/repositories/history_store.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('history JSON round-trips and masks failure secrets', () {
    final entry = ConnectionHistoryEntry(
      id: 'session-1',
      profileId: 'profile-1',
      profileName: 'Alice',
      protocol: 'wireguard',
      platform: 'android',
      startedAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
      endedAt: DateTime.utc(2026, 1, 2, 3, 5, 5),
      result: ConnectionHistoryResult.failed,
      failureReason: 'password=do-not-store; endpoint failed',
    );
    final json = entry.toJson();
    expect(json.toString(), isNot(contains('do-not-store')));
    expect(entry.failureReason, isNot(contains('do-not-store')));
    final restored = ConnectionHistoryEntry.fromJson(json);
    expect(restored.id, entry.id);
    expect(restored.duration().inSeconds, 60);
    expect(restored.failureReason, isNot(contains('do-not-store')));
  });

  test('terminal sessions persist across store restart', () async {
    final store = HistoryStore();
    await store.init();
    final id = store.startSession(
      profileId: 'p1',
      profileName: 'Alice',
      protocol: 'wireguard',
      platform: 'windows',
      startedAt: DateTime.utc(2026, 2, 1, 10),
    );
    store.finishSession(
      id,
      ConnectionHistoryResult.disconnected,
      endedAt: DateTime.utc(2026, 2, 1, 10, 2),
    );
    await store.idle;

    final restored = HistoryStore();
    await restored.init();
    expect(restored.entries, hasLength(1));
    expect(restored.entries.single.profileName, 'Alice');
    expect(restored.entries.single.platform, 'windows');
    expect(restored.entries.single.result, ConnectionHistoryResult.disconnected);
    expect(restored.entries.single.duration().inMinutes, 2);
  });

  test('restart marks an active session interrupted, never connected', () async {
    final store = HistoryStore();
    await store.init();
    final id = store.startSession(
      profileId: 'p1',
      profileName: 'Alice',
      protocol: 'wireguard',
      platform: 'android',
    );
    store.updateSession(
      id,
      result: ConnectionHistoryResult.connected,
      clearEndedAt: true,
    );
    await store.idle;

    final restored = HistoryStore();
    await restored.init();
    expect(restored.entries.single.result, ConnectionHistoryResult.interrupted);
    expect(restored.entries.single.endedAt, isNotNull);
    expect(
      restored.entries.single.failureReason,
      contains('Application restarted'),
    );
  });

  test('canonical filters and confirmed clearing persist', () async {
    final store = HistoryStore();
    await store.init();
    store.recordEvent(
      profileId: 'p1',
      profileName: 'Alice',
      protocol: 'wireguard',
      platform: 'android',
      result: ConnectionHistoryResult.connected,
      startedAt: DateTime.utc(2026, 1, 1),
      endedAt: DateTime.utc(2026, 1, 1, 0, 1),
    );
    store.recordEvent(
      profileId: 'p2',
      profileName: 'Bob',
      protocol: 'openvpn',
      platform: 'windows',
      result: ConnectionHistoryResult.failed,
      startedAt: DateTime.utc(2026, 1, 2),
      endedAt: DateTime.utc(2026, 1, 2),
      failureReason: 'handshake failed',
    );

    expect(store.filtered(query: 'ali').single.profileName, 'Alice');
    expect(
      store.filtered(result: ConnectionHistoryResult.failed).single.protocol,
      'openvpn',
    );
    expect(store.filtered(protocol: 'wireguard', platform: 'android'), hasLength(1));
    expect(store.filtered(query: 'HANDSHAKE').single.profileName, 'Bob');

    await store.clear();
    expect(store.entries, isEmpty);
    final restored = HistoryStore();
    await restored.init();
    expect(restored.entries, isEmpty);
  });

  test('capability matrix is complete and only real engines are attemptable', () {
    for (final type in VpnType.values) {
      for (final platform in VpnPlatform.values) {
        final capability = VpnProtocolCapabilities.find(
          type.protocolId,
          platform,
        );
        expect(capability, isNotNull, reason: '${type.protocolId}/${platform.name}');
        final engineImplemented =
            type == VpnType.wireguard || type == VpnType.ikev2;
        expect(VpnEngineRegistry.isImplementedOn(type, platform), engineImplemented);
        expect(capability!.canAttempt, engineImplemented);
        if (!capability!.trafficVerified) {
          expect(capability.canClaimOperational, isFalse);
        }
      }
    }
    expect(VpnEngineRegistry.isImplementedOn(VpnType.openvpn, VpnPlatform.android), isFalse);
    expect(VpnEngineRegistry.isImplementedOn(VpnType.wireguard, VpnPlatform.windows), isTrue);
  });

  test('controller records native events and never infers connected from start', () async {
    final history = HistoryStore();
    await history.init();
    final settings = SettingsStore();
    await settings.init();
    final profiles = ProfileRepository();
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
      platformId: 'android',
    );
    addTearDown(() {
      controller.dispose();
      bridge.dispose();
    });
    final profile = VpnProfile.create(
      provider: VpnProvider.wireguard,
      name: 'Alice',
      server: 'vpn.example.com',
      vpnType: VpnType.wireguard,
    );

    await controller.connect(profile);
    expect(controller.state.status, ConnectionStatus.connecting);
    expect(history.entries.single.result, ConnectionHistoryResult.connecting);
    expect(bridge.connectCalls, 1);

    bridge.states.add(ConnectionStateData(
      status: ConnectionStatus.connected,
      serverName: profile.name,
      activeProtocol: 'wireguard',
      connectedAt: DateTime.utc(2026, 3, 1, 12),
    ));
    await _drain();
    expect(history.entries.single.result, ConnectionHistoryResult.connected);
    expect(history.entries.single.endedAt, isNull);

    bridge.states.add(ConnectionStateData(
      status: ConnectionStatus.disconnected,
      serverName: profile.name,
      activeProtocol: 'wireguard',
    ));
    await _drain();
    expect(history.entries.single.result, ConnectionHistoryResult.disconnected);
    expect(history.entries.single.endedAt, isNotNull);
    await history.idle;
  });

  test('unsupported protocol is rejected without a native attempt or history row', () async {
    final history = HistoryStore();
    await history.init();
    final settings = SettingsStore();
    await settings.init();
    final profiles = ProfileRepository();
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
      platformId: 'android',
    );
    addTearDown(() {
      controller.dispose();
      bridge.dispose();
    });
    final profile = VpnProfile.create(
      provider: VpnProvider.openvpn,
      name: 'OpenVPN profile',
      server: 'vpn.example.com',
      vpnType: VpnType.openvpn,
    );

    await controller.connect(profile);
    expect(bridge.connectCalls, 0);
    expect(history.entries, isEmpty);
    expect(controller.state.status, ConnectionStatus.error);
    expect(controller.state.errorMessage, contains('OpenVPN is not integrated'));
  });
}

Future<void> _drain() => Future<void>.delayed(Duration.zero);

class _FakeBridge extends NativeVpnBridge {
  final states = StreamController<ConnectionStateData>.broadcast();
  final stats = StreamController<TransferStats>.broadcast();
  int connectCalls = 0;

  @override
  String get platform => 'android';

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
