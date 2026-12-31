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
  bool get isConnected => _state.status == ConnectionStatus.connected;

  void _onState(ConnectionStateData s) {
    final previous = _state;
    _state = s;
    if (s.status == ConnectionStatus.connected) {
      final pendingId = _pendingProfileId;
      if (pendingId != null) {
        _pendingProfileId = null;
        profiles.markConnected(pendingId);
      }
      if (previous.status != ConnectionStatus.connected) {
        _log(LogLevel.success, LogCategory.connection,
            'Connected to ${s.serverName ?? "server"} (${s.activeProtocol ?? "vpn"})');
      }
    } else if (s.status == ConnectionStatus.disconnected) {
      _pendingProfileId = null;
      if (previous.status != ConnectionStatus.disconnected) {
        _log(LogLevel.info, LogCategory.connection, 'Disconnected');
      }
    } else if (s.status == ConnectionStatus.error) {
      _pendingProfileId = null;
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
      _fail('The ${profile.vpnType.name} engine is not implemented on this platform.');
      return;
    }
    if (_state.status == ConnectionStatus.connecting ||
        _state.status == ConnectionStatus.reconnecting) {
      _log(LogLevel.warning, LogCategory.connection,
          'A connection attempt is already in progress.');
      return;
    }
    _pendingProfileId = profile.id;
    // Replace the snapshot instead of copyWith so stale server, timestamp and
    // error fields cannot survive into a new connection attempt.
    _state = ConnectionStateData(
      status: ConnectionStatus.connecting,
      serverName: profile.name,
      activeProtocol: profile.vpnType.name,
      tunnelMode: split.mode,
    );
    _log(LogLevel.info, LogCategory.connection, 'Connecting to "${profile.name}"…');
    notifyListeners();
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
      bridge.requestLanguage = settings.locale.languageCode;
      await bridge.connect(
        profile: profile,
        rules: split.rules,
        mode: split.mode,
        settings: settings.network,
        secrets: secrets,
      );
      // Native code emits "connected" only after a real WireGuard handshake.
    } on VpnEngineException catch (e) {
      _fail(e.message);
    } catch (e) {
      _fail('Could not start the native VPN engine: $e');
    }
  }

  Future<void> disconnect() async {
    _log(LogLevel.info, LogCategory.connection, 'Disconnecting…');
    try {
      await bridge.disconnect();
    } on VpnEngineException catch (e) {
      _fail(e.message);
    } catch (e) {
      _fail('Could not disconnect the native VPN engine: $e');
    }
  }

  void _fail(String message) {
    _pendingProfileId = null;
    _state = ConnectionStateData(
      status: ConnectionStatus.error,
      serverName: _state.serverName,
      activeProtocol: _state.activeProtocol,
      tunnelMode: _state.tunnelMode,
      errorMessage: message,
    );
    _log(LogLevel.error, LogCategory.connection, message);
    notifyListeners();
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
