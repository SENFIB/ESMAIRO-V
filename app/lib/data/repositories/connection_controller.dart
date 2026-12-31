import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:esmairo_v/core/engine/ikev2_policy.dart';
import 'package:esmairo_v/core/engine/protocol_capability.dart';
import 'package:esmairo_v/core/engine/vpn_engine.dart';
import 'package:esmairo_v/core/models/connection_history.dart';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/log_entry.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';
import 'package:esmairo_v/data/repositories/history_store.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';

/// Orchestrates connect/disconnect, reflects native state into the UI, and writes
/// sanitised logs and real session history. This is the single place the UI talks
/// to for connection control.
class ConnectionController extends ChangeNotifier {
  final NativeVpnBridge bridge;
  final ProfileRepository profiles;
  final SplitTunnelStore split;
  final SettingsStore settings;
  final HistoryStore? history;
  final String platform;

  ConnectionStateData _state = const ConnectionStateData();
  TransferStats _stats = const TransferStats();

  StreamSubscription<ConnectionStateData>? _stateSubscription;
  StreamSubscription<TransferStats>? _statsSubscription;

  VpnProfile? _activeProfile;
  String? _sessionId;
  String? _attemptProfileName;
  bool _sessionActive = false;
  bool _sessionWasConnected = false;
  bool _disconnectRequested = false;
  bool _nativeRequestStarted = false;
  int _operation = 0;
  String? _lastNativeEventKey;

  ConnectionController({
    required this.bridge,
    required this.profiles,
    required this.split,
    required this.settings,
    this.history,
    String? platformId,
  }) : platform = platformId ?? bridge.platform {
    _stateSubscription = bridge.stateStream.listen(
      _onState,
      onError: _onBridgeError,
    );
    _statsSubscription = bridge.statsStream.listen(_onStats);
  }

  ConnectionStateData get state => _state;
  TransferStats get stats => _stats;
  bool get isConnected => _state.status == ConnectionStatus.connected;
  bool get isSessionActive => _sessionActive;

  void _onState(ConnectionStateData s) {
    // A delayed event from an older profile must never finish or overwrite the
    // currently selected attempt. Native disconnected events may omit the name
    // after cleanup, so a missing name is allowed.
    if (_sessionActive &&
        s.serverName != null &&
        _attemptProfileName != null &&
        s.serverName != _attemptProfileName) {
      return;
    }

    final previous = _state;
    final hadActiveSession = _sessionActive;
    final eventKey = <String?>[
      s.status.name,
      s.serverName,
      s.activeProtocol,
      s.connectedAt?.toIso8601String(),
      s.errorMessage,
    ].join('|');
    final isNewNativeEvent = eventKey != _lastNativeEventKey;
    _lastNativeEventKey = eventKey;
    _state = s;

    switch (s.status) {
      case ConnectionStatus.connecting:
      case ConnectionStatus.reconnecting:
        if (_sessionActive) {
          _historyUpdate(
            result: ConnectionHistoryResult.connecting,
            clearEndedAt: true,
            clearFailureReason: true,
          );
        } else if (isNewNativeEvent && _canRecordExternalState(s)) {
          _startExternalSession(
            s,
            ConnectionHistoryResult.connecting,
          );
        }
        break;
      case ConnectionStatus.connected:
        if (_sessionActive) {
          _sessionWasConnected = true;
          _disconnectRequested = false;
          _historyUpdate(
            result: ConnectionHistoryResult.connected,
            clearEndedAt: true,
            clearFailureReason: true,
          );
          final profileId = _activeProfile?.id;
          if (profileId != null) profiles.markConnected(profileId);
          if (previous.status != ConnectionStatus.connected) {
            _log(
              LogLevel.success,
              LogCategory.connection,
              'Connected to ${s.serverName ?? "server"} '
                  '(${s.activeProtocol ?? "vpn"})',
            );
          }
        } else if (isNewNativeEvent && _canRecordExternalState(s)) {
          // A native connected snapshot is a real event (for example after an
          // IPC listener is attached). It is not manufactured by a button tap.
          _startExternalSession(s, ConnectionHistoryResult.connected);
          final profileId = _activeProfile?.id;
          if (profileId != null) profiles.markConnected(profileId);
        }
        break;
      case ConnectionStatus.disconnected:
        if (_sessionActive) {
          final result = _disconnectRequested ||
                  _sessionWasConnected ||
                  previous.status == ConnectionStatus.connected
              ? ConnectionHistoryResult.disconnected
              : ConnectionHistoryResult.cancelled;
          _finishActiveSession(result);
          if (previous.status != ConnectionStatus.disconnected) {
            _log(LogLevel.info, LogCategory.connection, 'Disconnected');
          }
        }
        _disconnectRequested = false;
        _nativeRequestStarted = false;
        if (hadActiveSession) _operation++;
        break;
      case ConnectionStatus.error:
        final reason = s.errorMessage ??
            'Native VPN engine returned no error details';
        if (_sessionActive) {
          _finishActiveSession(ConnectionHistoryResult.failed, reason);
        } else if (isNewNativeEvent &&
            previous.status != ConnectionStatus.error &&
            _canRecordExternalState(s)) {
          _startExternalSession(s, ConnectionHistoryResult.failed, reason);
          _finishActiveSession(ConnectionHistoryResult.failed, reason);
        }
        _log(LogLevel.error, LogCategory.connection, reason);
        _disconnectRequested = false;
        _nativeRequestStarted = false;
        if (hadActiveSession) _operation++;
        break;
    }
    notifyListeners();
  }

  void _onStats(TransferStats s) {
    _stats = s;
    notifyListeners();
  }

  void _onBridgeError(Object error, StackTrace stackTrace) {
    _fail('Native VPN state stream failed: $error');
  }

  bool _canRecordExternalState(ConnectionStateData s) =>
      s.serverName != null &&
      s.serverName!.isNotEmpty &&
      s.activeProtocol != null &&
      s.activeProtocol!.isNotEmpty;

  void _startExternalSession(
    ConnectionStateData state,
    ConnectionHistoryResult result, [
    String? reason,
  ]) {
    final profile = _findProfile(state.serverName);
    final profileName = state.serverName ?? profile?.name ?? 'Unknown profile';
    final protocol = state.activeProtocol ?? profile?.vpnType.protocolId ?? 'unknown';
    _activeProfile = profile;
    _attemptProfileName = profileName;
    _sessionWasConnected = result == ConnectionHistoryResult.connected;
    _nativeRequestStarted = true;
    _sessionActive = true;
    _sessionId = history?.recordEvent(
      profileId: profile?.id ?? '',
      profileName: profileName,
      protocol: protocol,
      platform: platform,
      result: result,
      startedAt: state.connectedAt ?? DateTime.now(),
      endedAt: result == ConnectionHistoryResult.failed ? DateTime.now() : null,
      failureReason: reason,
    );
  }

  VpnProfile? _findProfile(String? name) {
    if (name == null) return null;
    for (final profile in profiles.profiles) {
      if (profile.name == name) return profile;
    }
    return null;
  }

  void _historyUpdate({
    ConnectionHistoryResult? result,
    DateTime? endedAt,
    bool clearEndedAt = false,
    String? failureReason,
    bool clearFailureReason = false,
  }) {
    final id = _sessionId;
    if (id == null) return;
    history?.updateSession(
      id,
      result: result,
      endedAt: endedAt,
      clearEndedAt: clearEndedAt,
      failureReason: failureReason,
      clearFailureReason: clearFailureReason,
    );
  }

  void _finishActiveSession(
    ConnectionHistoryResult result, [
    String? reason,
  ]) {
    final id = _sessionId;
    if (id != null) {
      history?.finishSession(id, result, failureReason: reason);
    }
    _sessionActive = false;
    _sessionId = null;
    _activeProfile = null;
    _attemptProfileName = null;
    _sessionWasConnected = false;
    _nativeRequestStarted = false;
  }

  Future<void> connect(VpnProfile profile) async {
    final targetPlatform = VpnProtocolCapabilities.platformFromId(platform);
    if (!VpnEngineRegistry.isImplementedOn(profile.vpnType, targetPlatform)) {
      _rejectUnsupported(profile, targetPlatform);
      return;
    }
    final attemptBlocker = ikev2AttemptBlocker(
      profile,
      targetPlatform,
      settings.network,
    );
    if (attemptBlocker != null) {
      _rejectAttempt(profile, attemptBlocker);
      return;
    }
    if (_sessionActive ||
        _state.status == ConnectionStatus.connecting ||
        _state.status == ConnectionStatus.reconnecting) {
      _log(
        LogLevel.warning,
        LogCategory.connection,
        'A connection attempt is already in progress.',
      );
      return;
    }
    if (_state.status == ConnectionStatus.connected) {
      _log(
        LogLevel.warning,
        LogCategory.connection,
        'Disconnect the active tunnel before starting another connection.',
      );
      return;
    }

    final operation = ++_operation;
    _activeProfile = profile;
    _attemptProfileName = profile.name;
    _sessionWasConnected = false;
    _disconnectRequested = false;
    _nativeRequestStarted = false;
    _sessionActive = true;
    _sessionId = history?.startSession(
      profileId: profile.id,
      profileName: profile.name,
      protocol: profile.vpnType.protocolId,
      platform: platform,
    );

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
      if (profile.vpnType == VpnType.ikev2) {
        final stored = <String, String>{};
        try {
          stored.addAll(await profiles.readProtocolSettings(profile.id));
        } catch (_) {
          // The in-memory profile can still contain a legacy secret. If it does
          // not, native validation will report the missing credential.
        }
        final effective = profile.effectiveProtocolSettings;
        for (final key in <String>['psk', 'password']) {
          final value = stored[key] ?? effective[key];
          if (value != null && value.isNotEmpty) secrets[key] = value;
        }
        final password = await profiles.readPassword(profile.id);
        if (password != null && password.isNotEmpty) {
          secrets['password'] = password;
        }
      }
      if (operation != _operation) return;
      bridge.requestLanguage = settings.locale.languageCode;
      _nativeRequestStarted = true;
      await bridge.connect(
        profile: profile,
        rules: split.rules,
        mode: split.mode,
        settings: settings.network,
        secrets: secrets,
      );
      // Native code emits "connected" only after a real protocol readiness
      // signal. A successful method response alone is not a Connected state.
    } on VpnEngineException catch (e) {
      if (operation == _operation) _fail(e.message);
    } catch (e) {
      if (operation == _operation) {
        _fail('Could not start the native VPN engine: $e');
      }
    }
  }

  void _rejectUnsupported(VpnProfile profile, VpnPlatform? targetPlatform) {
    final capability = targetPlatform == null
        ? null
        : VpnProtocolCapabilities.find(profile.vpnType.protocolId, targetPlatform);
    final message = capability?.blocker ??
        'The ${profile.vpnType.name} engine is not implemented on this platform.';
    _rejectAttempt(profile, message);
  }

  void _rejectAttempt(VpnProfile profile, String message) {
    _log(LogLevel.error, LogCategory.connection, message);
    // Rejected requests are blocked before a native attempt and therefore do
    // not create a fictitious connection/history event.
    if (!_sessionActive) {
      _state = ConnectionStateData(
        status: ConnectionStatus.error,
        serverName: profile.name,
        activeProtocol: profile.vpnType.name,
        tunnelMode: split.mode,
        errorMessage: message,
      );
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    if (_sessionActive && !_nativeRequestStarted) {
      _finishActiveSession(ConnectionHistoryResult.cancelled);
      _state = ConnectionStateData(
        status: ConnectionStatus.disconnected,
        serverName: _state.serverName,
        activeProtocol: _state.activeProtocol,
        tunnelMode: _state.tunnelMode,
      );
      _disconnectRequested = false;
      _operation++;
      _log(LogLevel.info, LogCategory.connection, 'Disconnected');
      notifyListeners();
      return;
    }
    if (!_sessionActive && _state.status == ConnectionStatus.disconnected) {
      // Keep the native disconnect idempotent, but do not create a history row
      // when there was no real session.
      try {
        await bridge.disconnect();
      } on VpnEngineException catch (e) {
        _log(LogLevel.error, LogCategory.connection, e.message);
      }
      return;
    }
    _disconnectRequested = true;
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
    final serverName = _state.serverName ?? _activeProfile?.name;
    final protocol = _state.activeProtocol ?? _activeProfile?.vpnType.name;
    final tunnelMode = _state.tunnelMode ?? split.mode;
    if (_sessionActive) {
      _finishActiveSession(ConnectionHistoryResult.failed, message);
    }
    _activeProfile = null;
    _attemptProfileName = null;
    _sessionWasConnected = false;
    _nativeRequestStarted = false;
    _disconnectRequested = false;
    _operation++;
    _state = ConnectionStateData(
      status: ConnectionStatus.error,
      serverName: serverName,
      activeProtocol: protocol,
      tunnelMode: tunnelMode,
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

  @override
  void dispose() {
    _stateSubscription?.cancel();
    _statsSubscription?.cancel();
    super.dispose();
  }
}
