import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/log_entry.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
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

  ConnectionStateData _state = const ConnectionStateData();
  TransferStats _stats = const TransferStats();

  ConnectionController({
    required this.bridge,
    required this.profiles,
    required this.split,
    required this.settings,
  }) {
    bridge.stateStream.listen(_onState);
    bridge.statsStream.listen(_onStats);
  }

  ConnectionStateData get state => _state;
  TransferStats get stats => _stats;
  bool get isConnected => _state.status.isActive;

  void _onState(ConnectionStateData s) {
    _state = s;
    if (s.status == ConnectionStatus.connected) {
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
    if (profile.provider == VpnProvider.windowsBuiltIn && split.mode != TunnelMode.full) {
      // Windows RAS full-tunnel routes are currently the only supported policy.
      // Make the transition explicit and persistent instead of failing to connect
      // with a stale split-tunnel selection.
      split.setMode(TunnelMode.full);
      _log(LogLevel.warning, LogCategory.tunnel,
          'Windows built-in VPN uses full tunnel; tunnel mode was changed to Full.');
    }
    _log(LogLevel.info, LogCategory.connection, 'Connecting to "${profile.name}"…');
    try {
      final password = await profiles.readPassword(profile.id);
      final windowsPsk = await profiles.readWindowsPsk(profile.id);
      await bridge.connect(
        profile: profile,
        rules: split.rules,
        mode: split.mode,
        settings: settings.network,
        password: password,
        windowsPsk: windowsPsk,
      );
      await profiles.markConnected(profile.id);
    } on VpnEngineException catch (e) {
      _state = _state.copyWith(status: ConnectionStatus.error, errorMessage: e.message);
      _log(LogLevel.error, LogCategory.connection, e.message);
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

  void _log(LogLevel level, LogCategory category, String message) {
    settings.addLog(LogEntry(level: level, category: category, message: message));
  }
}
