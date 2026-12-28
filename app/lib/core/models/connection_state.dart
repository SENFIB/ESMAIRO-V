import 'package:esmairo_v/core/engine/vpn_error.dart';
import 'package:esmairo_v/core/models/split_rule.dart';

/// Versioned connection lifecycle shared by Dart, Kotlin, and C++.
enum ConnectionStatus {
  disconnected,
  initializing,
  waitingForPermission,
  connecting,
  authenticating,
  establishingTunnel,
  connected,
  reconnecting,
  disconnecting,
  failed,
}

extension ConnectionStatusX on ConnectionStatus {
  String get label => switch (this) {
        ConnectionStatus.disconnected => 'Disconnected',
        ConnectionStatus.initializing => 'Initializing',
        ConnectionStatus.waitingForPermission => 'Waiting for permission',
        ConnectionStatus.connecting => 'Connecting',
        ConnectionStatus.authenticating => 'Authenticating',
        ConnectionStatus.establishingTunnel => 'Establishing tunnel',
        ConnectionStatus.connected => 'Connected',
        ConnectionStatus.reconnecting => 'Reconnecting',
        ConnectionStatus.disconnecting => 'Disconnecting',
        ConnectionStatus.failed => 'Failed',
      };

  bool get isConnected => this == ConnectionStatus.connected;
  bool get isBusy => switch (this) {
        ConnectionStatus.initializing ||
        ConnectionStatus.waitingForPermission ||
        ConnectionStatus.connecting ||
        ConnectionStatus.authenticating ||
        ConnectionStatus.establishingTunnel ||
        ConnectionStatus.reconnecting ||
        ConnectionStatus.disconnecting => true,
        _ => false,
      };
}

class ConnectionStateMachine {
  static const _allowed = <ConnectionStatus, Set<ConnectionStatus>>{
    ConnectionStatus.disconnected: {
      ConnectionStatus.initializing,
      ConnectionStatus.connecting,
      ConnectionStatus.reconnecting,
      ConnectionStatus.failed,
    },
    ConnectionStatus.initializing: {
      ConnectionStatus.waitingForPermission,
      ConnectionStatus.connecting,
      ConnectionStatus.failed,
      ConnectionStatus.disconnected,
    },
    ConnectionStatus.waitingForPermission: {
      ConnectionStatus.connecting,
      ConnectionStatus.failed,
      ConnectionStatus.disconnected,
    },
    ConnectionStatus.connecting: {
      ConnectionStatus.authenticating,
      ConnectionStatus.establishingTunnel,
      ConnectionStatus.connected,
      // Native ownership restoration can replay connecting → reconnecting
      // when a platform-managed tunnel survived the Flutter process.
      ConnectionStatus.reconnecting,
      ConnectionStatus.failed,
      ConnectionStatus.disconnecting,
    },
    ConnectionStatus.authenticating: {
      ConnectionStatus.establishingTunnel,
      ConnectionStatus.connected,
      ConnectionStatus.reconnecting,
      ConnectionStatus.failed,
      ConnectionStatus.disconnecting,
    },
    ConnectionStatus.establishingTunnel: {
      ConnectionStatus.connected,
      ConnectionStatus.reconnecting,
      ConnectionStatus.failed,
      ConnectionStatus.disconnecting,
    },
    ConnectionStatus.connected: {
      ConnectionStatus.reconnecting,
      ConnectionStatus.disconnecting,
      ConnectionStatus.failed,
    },
    ConnectionStatus.reconnecting: {
      ConnectionStatus.connecting,
      ConnectionStatus.connected,
      ConnectionStatus.failed,
      ConnectionStatus.disconnecting,
      ConnectionStatus.disconnected,
    },
    ConnectionStatus.disconnecting: {
      ConnectionStatus.disconnected,
      ConnectionStatus.failed,
    },
    ConnectionStatus.failed: {
      ConnectionStatus.initializing,
      ConnectionStatus.reconnecting,
      ConnectionStatus.disconnecting,
      ConnectionStatus.disconnected,
    },
  };

  static bool canTransition(ConnectionStatus from, ConnectionStatus to) =>
      from == to || (_allowed[from]?.contains(to) ?? false);
}

class ConnectionStateData {
  final ConnectionStatus status;
  final String? profileId;
  final String? serverName;
  final String? publicIp;
  final String? activeProtocol;
  final DateTime? connectedAt;
  final TunnelMode? tunnelMode;
  final VpnErrorCode? errorCode;
  final String? errorComponent;
  final String? errorMessage;
  final int? nativeErrorCode;

  const ConnectionStateData({
    this.status = ConnectionStatus.disconnected,
    this.profileId,
    this.serverName,
    this.publicIp,
    this.activeProtocol,
    this.connectedAt,
    this.tunnelMode,
    this.errorCode,
    this.errorComponent,
    this.errorMessage,
    this.nativeErrorCode,
  });

  ConnectionStateData copyWith({
    ConnectionStatus? status,
    String? profileId,
    String? serverName,
    String? publicIp,
    String? activeProtocol,
    DateTime? connectedAt,
    TunnelMode? tunnelMode,
    VpnErrorCode? errorCode,
    String? errorComponent,
    String? errorMessage,
    int? nativeErrorCode,
    bool clearError = false,
  }) =>
      ConnectionStateData(
        status: status ?? this.status,
        profileId: profileId ?? this.profileId,
        serverName: serverName ?? this.serverName,
        publicIp: publicIp ?? this.publicIp,
        activeProtocol: activeProtocol ?? this.activeProtocol,
        connectedAt: connectedAt ?? this.connectedAt,
        tunnelMode: tunnelMode ?? this.tunnelMode,
        errorCode: clearError ? null : errorCode ?? this.errorCode,
        errorComponent:
            clearError ? null : errorComponent ?? this.errorComponent,
        errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
        nativeErrorCode:
            clearError ? null : nativeErrorCode ?? this.nativeErrorCode,
      );

  Duration? get uptime => connectedAt == null
      ? null
      : DateTime.now().difference(connectedAt!);
}

class TransferStats {
  final int rxTotalBytes;
  final int txTotalBytes;
  final double rxSpeedBps;
  final double txSpeedBps;

  const TransferStats({
    this.rxTotalBytes = 0,
    this.txTotalBytes = 0,
    this.rxSpeedBps = 0,
    this.txSpeedBps = 0,
  });
}
