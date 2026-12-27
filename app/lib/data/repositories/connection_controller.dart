import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:esmairo_v/core/engine/vpn_error.dart';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/log_entry.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';

class ConnectionController extends ChangeNotifier {
  final NativeVpnBridge bridge;
  final ProfileRepository profiles;
  final SplitTunnelStore split;
  final SettingsStore settings;

  ConnectionStateData _state = const ConnectionStateData();
  TransferStats _stats = const TransferStats();
  String? _pendingProfileId;
  String? _reconnectProfileId;
  bool _hadVerifiedConnection = false;
  bool _resumingReconnect = false;
  int _reconnectAttempts = 0;
  StreamSubscription<ConnectionStateData>? _stateSubscription;
  StreamSubscription<TransferStats>? _statsSubscription;

  ConnectionController({
    required this.bridge,
    required this.profiles,
    required this.split,
    required this.settings,
  }) {
    _stateSubscription = bridge.stateStream.listen(
      _onNativeState,
      onError: (Object error) => _fail(
        const VpnFailure(
          code: VpnErrorCode.nativeBuildFailed,
          component: 'state_channel',
          message: 'Native connection state stream failed.',
        ),
      ),
    );
    _statsSubscription = bridge.statsStream.listen(
      _onStats,
      onError: (_) {
        // Statistics are optional diagnostics; a failed stats stream must not
        // alter transport state or fabricate counters.
      },
    );
  }

  ConnectionStateData get state => _state;
  TransferStats get stats => _stats;
  bool get isConnected => _state.status.isConnected;

  void _onNativeState(ConnectionStateData next) {
    if (!ConnectionStateMachine.canTransition(_state.status, next.status)) {
      _fail(VpnFailure(
        code: VpnErrorCode.invalidStateTransition,
        component: 'connection_state_machine',
        message:
            'Rejected native transition ${_state.status.name} → ${next.status.name}.',
      ));
      return;
    }
    _state = next;
    if (next.status == ConnectionStatus.connected) {
      _hadVerifiedConnection = true;
      _reconnectAttempts = 0;
      _reconnectProfileId = null;
      final id = next.profileId ?? _pendingProfileId;
      if (id != null) unawaited(profiles.markConnected(id));
      _log(
        LogLevel.success,
        LogCategory.connection,
        'Connected (${next.activeProtocol ?? 'unknown protocol'}).',
      );
    } else if (next.status == ConnectionStatus.disconnected) {
      _pendingProfileId = null;
      _stats = const TransferStats();
      _log(LogLevel.info, LogCategory.connection, 'Disconnected.');
      final reconnectId = _reconnectProfileId;
      if (reconnectId != null) {
        unawaited(_resumeReconnect(reconnectId));
      }
    } else if (next.status == ConnectionStatus.failed) {
      _log(
        LogLevel.error,
        LogCategory.connection,
        '${next.errorCode?.wireValue ?? 'UNKNOWN'} '
        '[${next.errorComponent ?? 'native'}]'
        '${next.nativeErrorCode == null ? '' : ' native=${next.nativeErrorCode}'}: '
        '${next.errorMessage ?? 'Unknown native failure'}',
      );
      if ((_hadVerifiedConnection || _reconnectAttempts > 0) &&
          settings.network.autoReconnect &&
          _reconnectAttempts < 3) {
        unawaited(_prepareReconnect(next.profileId ?? _pendingProfileId));
      }
    }
    notifyListeners();
  }

  void _onStats(TransferStats next) {
    _stats = next;
    notifyListeners();
  }

  Future<void> _prepareReconnect(String? profileId) async {
    if (profileId == null || _reconnectProfileId != null) return;
    _reconnectProfileId = profileId;
    _reconnectAttempts++;
    _state = _state.copyWith(status: ConnectionStatus.reconnecting);
    _log(
      LogLevel.warning,
      LogCategory.connection,
      'Preparing automatic reconnect attempt $_reconnectAttempts of 3.',
    );
    notifyListeners();
    try {
      await bridge.disconnect();
    } on VpnFailure catch (failure) {
      _reconnectProfileId = null;
      _fail(failure);
    }
  }

  Future<void> _resumeReconnect(String profileId) async {
    await Future<void>.delayed(
      Duration(seconds: _reconnectAttempts.clamp(1, 3).toInt()),
    );
    if (_reconnectProfileId != profileId) return;
    VpnProfile? profile;
    for (final candidate in profiles.profiles) {
      if (candidate.id == profileId) profile = candidate;
    }
    _reconnectProfileId = null;
    _hadVerifiedConnection = false;
    if (profile != null) {
      _resumingReconnect = true;
      await connect(profile);
      _resumingReconnect = false;
    }
  }

  Future<void> connect(VpnProfile profile) async {
    if (_state.status.isBusy || _state.status.isConnected) return;
    if (!_resumingReconnect) _reconnectAttempts = 0;
    _hadVerifiedConnection = false;
    _pendingProfileId = profile.id;
    _state = ConnectionStateData(
      status: ConnectionStatus.initializing,
      profileId: profile.id,
      serverName: profile.name,
      activeProtocol: profile.vpnType.name,
      tunnelMode: split.mode,
    );
    _log(
      LogLevel.info,
      LogCategory.connection,
      'Initializing "${profile.name}" with ${profile.vpnType.label}.',
    );
    notifyListeners();
    try {
      final credentials = await profiles.connectionSecrets(profile);
      await bridge.connect(
        profile: profile,
        credentials: credentials,
        rules: split.rules,
        mode: split.mode,
        settings: settings.network,
      );
      // No connected state is set here. Native verification owns that state.
    } on VpnFailure catch (failure) {
      _fail(failure);
    } catch (error) {
      _fail(VpnFailure(
        code: VpnErrorCode.unknown,
        component: 'connection_controller',
        message: error.toString(),
      ));
    }
  }

  Future<void> disconnect() async {
    _reconnectProfileId = null;
    _hadVerifiedConnection = false;
    _reconnectAttempts = 0;
    if (_state.status == ConnectionStatus.disconnected) return;
    if (ConnectionStateMachine.canTransition(
      _state.status,
      ConnectionStatus.disconnecting,
    )) {
      _state = _state.copyWith(status: ConnectionStatus.disconnecting);
      notifyListeners();
    }
    try {
      await bridge.disconnect();
    } on VpnFailure catch (failure) {
      _fail(failure);
    }
  }

  Future<void> reconnectLast() async {
    final id = profiles.lastConnectedId;
    VpnProfile? profile;
    for (final candidate in profiles.profiles) {
      if (candidate.id == id) profile = candidate;
    }
    if (profile == null) {
      _log(
        LogLevel.warning,
        LogCategory.connection,
        'No successful previous connection is available.',
      );
      return;
    }
    await connect(profile);
  }

  void _fail(VpnFailure failure) {
    _state = _state.copyWith(
      status: ConnectionStatus.failed,
      errorCode: failure.code,
      errorComponent: failure.component,
      errorMessage: failure.message,
    );
    _log(
      LogLevel.error,
      LogCategory.connection,
      '${failure.code.wireValue} [${failure.component}]: ${failure.message}',
    );
    notifyListeners();
  }

  void _log(LogLevel level, LogCategory category, String message) {
    settings.addLog(
      LogEntry(
        level: level,
        category: category,
        message: sanitizeLogMessage(message),
      ),
    );
  }

  @override
  void dispose() {
    unawaited(_stateSubscription?.cancel());
    unawaited(_statsSubscription?.cancel());
    super.dispose();
  }
}
