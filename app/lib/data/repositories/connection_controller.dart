import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/data/vpngate/vpngate_service.dart';
import 'package:flutter/foundation.dart';
import 'dart:async';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/log_entry.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';

/// Orchestrates connect/disconnect, reflects native state into the UI, and writes
/// sanitised logs. This is the single place the UI talks to for connection control.
class ConnectionController extends ChangeNotifier {
  final NativeVpnBridge bridge;
  final ProfileRepository profiles;
  final SplitTunnelStore split;
  final SettingsStore settings;

  late final StreamSubscription<ConnectionStateData> _stateSubscription;
  late final StreamSubscription<TransferStats> _statsSubscription;

  ConnectionStateData _state = const ConnectionStateData();
  TransferStats _stats = const TransferStats();
  String? _pendingProfileId;

  ConnectionController({
    required this.bridge,
    required this.profiles,
    required this.split,
    required this.settings,
  }) {
    _stateSubscription = bridge.stateStream.listen(_onState, onError: (Object error) {
      _onState(ConnectionStateData(status: ConnectionStatus.error,
          errorMessage: "Native state stream unavailable"));
    });
    _statsSubscription = bridge.statsStream.listen(_onStats, onError: (Object error) {});
  }

  ConnectionStateData get state => _state;
  TransferStats get stats => _stats;
  bool get isConnected => _state.status.isActive;

  void _onState(ConnectionStateData s) {
    _state = s;
    if (s.status == ConnectionStatus.connected) {
      final id = _pendingProfileId;
      if (id != null) { profiles.markConnected(id); _pendingProfileId = null; }
      _log(LogLevel.success, LogCategory.connection,
          'Connected to ${s.serverName ?? "server"} (${s.activeProtocol ?? "vpn"})');
    } else if (s.status == ConnectionStatus.disconnected) {
      _log(LogLevel.info, LogCategory.connection, 'Disconnected');
    } else if (s.status == ConnectionStatus.error) {
      _log(LogLevel.error, LogCategory.connection, s.errorMessage ?? 'Unknown error');
    }
    notifyListeners();
  }

  void _onStats(TransferStats s) {
    _stats = s;
    notifyListeners();
  }

  Future<void> connect(VpnProfile profile) async {
    if (isConnected) return;
    _log(LogLevel.info, LogCategory.connection, 'Connecting to "${profile.name}"…');
    _pendingProfileId = profile.id;
    _state = const ConnectionStateData(status: ConnectionStatus.connecting,
        errorMessage: 'Starting tunnel; waiting for a WireGuard handshake.');
    notifyListeners();
    try {
      await bridge.connect(
        profile: profile,
        rules: split.rules,
        mode: split.mode,
        settings: settings.network,
      );

    } on VpnEngineException catch (e) {
      _pendingProfileId = null;
      _state = _state.copyWith(status: ConnectionStatus.error, errorMessage: e.message);
      _log(LogLevel.error, LogCategory.connection, e.message);
      notifyListeners();
    }
  }

  Future<void> connectVpnGate(VpnGateServer server) async {
    if (isConnected) return;
    final net = settings.network;
    if (split.mode != TunnelMode.full || split.rules.any((r) => r.enabled) ||
        net.killSwitch || net.dnsLeakProtection || net.autoReconnect ||
        net.autoConnectOnLaunch || net.blockOnNetworkChange) {
      _state = const ConnectionStateData(status: ConnectionStatus.error,
          errorMessage: 'Select Full Tunnel, disable rules and unsupported security/reconnect settings.');
      notifyListeners();
      return;
    }
    _state = ConnectionStateData(status: ConnectionStatus.connecting,
        serverName: server.ip, activeProtocol: 'L2TP/IPsec');
    notifyListeners();
    try {
      await bridge.connectVpnGate(server.ip);
    } on VpnEngineException catch (e) {
      _state = ConnectionStateData(status: ConnectionStatus.error, errorMessage: e.message);
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    _log(LogLevel.info, LogCategory.connection, 'Disconnecting…');
    await bridge.disconnect();
  }

  Future<void> reconnectLast() async {
    final id = profiles.lastConnectedId;
    final p = profiles.profiles.where((e) => e.id == id).firstOrNull;
    if (p != null) {
      await connect(p);
    } else {
      _log(LogLevel.warning, LogCategory.connection, 'No previous connection to reconnect.');
    }
  }

  @override
  void dispose() {
    _stateSubscription.cancel();
    _statsSubscription.cancel();
    super.dispose();
  }

  void _log(LogLevel level, LogCategory category, String message) {
    settings.addLog(LogEntry(level: level, category: category, message: message));
  }
}
