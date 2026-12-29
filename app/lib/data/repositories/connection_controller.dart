import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:esmairo_v/core/engine/vpn_engine.dart';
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

  ConnectionStateData _state = const ConnectionStateData();
  TransferStats _stats = const TransferStats();
  String? _pendingProfileId;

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
      final pendingId = _pendingProfileId;
      if (pendingId != null) {
        _pendingProfileId = null;
        profiles.markConnected(pendingId);
      }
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
    if (!VpnEngineRegistry.isImplemented(profile.vpnType)) {
      final message = 'The ${profile.vpnType.name} engine is not implemented on this platform.';
      _state = _state.copyWith(status: ConnectionStatus.error, errorMessage: message);
      _log(LogLevel.error, LogCategory.connection, message);
      notifyListeners();
      return;
    }
    _pendingProfileId = profile.id;
    _log(LogLevel.info, LogCategory.connection, 'Connecting to "${profile.name}"…');
    try {
      final secrets = <String, String>{};
      if (profile.vpnType == VpnType.wireguard && profile.wireguard != null) {
        final secureKey = await profiles.readWgKey(profile.id);
        final securePsk = await profiles.readWgPsk(profile.id);
        if (secureKey != null && secureKey.isNotEmpty) {
          secrets['privateKey'] = secureKey;
        } else if (profile.wireguard!.privateKey.isNotEmpty) {
          secrets['privateKey'] = profile.wireguard!.privateKey;
        }
        if (securePsk != null && securePsk.isNotEmpty) {
          secrets['presharedKey'] = securePsk;
        } else if (profile.wireguard!.presharedKey.isNotEmpty) {
          secrets['presharedKey'] = profile.wireguard!.presharedKey;
        }
      }
      await bridge.connect(
        profile: profile,
        rules: split.rules,
        mode: split.mode,
        settings: settings.network,
        secrets: secrets,
      );
      // The native engine emits "connected" only after transport setup. Do not
      // mark the profile connected when the method merely returns "connecting".
    } on VpnEngineException catch (e) {
      _pendingProfileId = null;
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
    for (final p in profiles.profiles) {
      if (p.id == id) {
        await connect(p);
        return;
      }
    }
    _log(LogLevel.warning, LogCategory.connection, 'No previous connection to reconnect.');
  }

  void _log(LogLevel level, LogCategory category, String message) {
    settings.addLog(LogEntry(level: level, category: category, message: message));
  }
}
