import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esmairo_v/core/engine/vpn_error.dart';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/data/storage/secure_storage.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';

class _MemorySecretStore implements SecretStore {
  @override
  Future<void> delete(String key) async {}

  @override
  Future<void> deleteAll() async {}

  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}
}

class _FakeNativeBridge extends NativeVpnBridge {
  final _states = StreamController<ConnectionStateData>.broadcast(sync: true);
  final _stats = StreamController<TransferStats>.broadcast(sync: true);
  int disconnectCalls = 0;

  @override
  Stream<ConnectionStateData> get stateStream => _states.stream;

  @override
  Stream<TransferStats> get statsStream => _stats.stream;

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
  }

  void emit(ConnectionStateData state) => _states.add(state);

  Future<void> close() async {
    await _states.close();
    await _stats.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  ConnectionController controller(
    _FakeNativeBridge bridge, {
    Duration timeout = const Duration(milliseconds: 30),
  }) =>
      ConnectionController(
        bridge: bridge,
        profiles: ProfileRepository(secure: _MemorySecretStore()),
        split: SplitTunnelStore(),
        settings: SettingsStore(),
        attemptTimeout: timeout,
      );

  test('replayed native busy state is bounded and requests cleanup', () async {
    final bridge = _FakeNativeBridge();
    final connection = controller(bridge);
    addTearDown(() async {
      connection.dispose();
      await bridge.close();
    });

    bridge.emit(const ConnectionStateData(
      status: ConnectionStatus.connecting,
      profileId: 'restored-profile',
      activeProtocol: 'openvpn',
    ));
    expect(connection.state.status, ConnectionStatus.connecting);

    await Future<void>.delayed(const Duration(milliseconds: 70));

    expect(connection.state.status, ConnectionStatus.failed);
    expect(connection.state.errorCode, VpnErrorCode.connectionTimeout);
    expect(bridge.disconnectCalls, 1);
  });

  test('late connected event cannot revive a timed-out attempt', () async {
    final bridge = _FakeNativeBridge();
    final connection = controller(bridge);
    addTearDown(() async {
      connection.dispose();
      await bridge.close();
    });

    bridge.emit(const ConnectionStateData(
      status: ConnectionStatus.connecting,
      profileId: 'restored-profile',
    ));
    await Future<void>.delayed(const Duration(milliseconds: 70));
    final callsAfterTimeout = bridge.disconnectCalls;

    bridge.emit(const ConnectionStateData(
      status: ConnectionStatus.connected,
      profileId: 'restored-profile',
    ));
    await Future<void>.delayed(Duration.zero);

    expect(connection.state.status, ConnectionStatus.failed);
    expect(connection.state.errorCode, VpnErrorCode.connectionTimeout);
    expect(bridge.disconnectCalls, greaterThan(callsAfterTimeout));
  });
}
