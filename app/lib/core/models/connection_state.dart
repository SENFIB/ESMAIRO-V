import 'package:esmairo_v/core/models/split_rule.dart';

/// Connection lifecycle states (matches the brief exactly).
enum ConnectionStatus {
  disconnected,
  connecting,
  connected,
  reconnecting,
  error,
}

extension ConnectionStatusX on ConnectionStatus {
  String get label {
    switch (this) {
      case ConnectionStatus.disconnected:
        return 'Disconnected';
      case ConnectionStatus.connecting:
        return 'Connecting';
      case ConnectionStatus.connected:
        return 'Connected';
      case ConnectionStatus.reconnecting:
        return 'Reconnecting';
      case ConnectionStatus.error:
        return 'Error';
    }
  }

  bool get isActive =>
      this == ConnectionStatus.connecting ||
      this == ConnectionStatus.connected ||
      this == ConnectionStatus.reconnecting;

  /// Error can mean that native cleanup or a Kill Switch is still active.
  /// Keep a disconnect action available even though this is not a healthy
  /// active connection; disconnect is idempotent when there is nothing to stop.
  bool get canDisconnect => isActive || this == ConnectionStatus.error;
}

/// Snapshot of the live connection, fed to the dashboard.
class ConnectionStateData {
  final ConnectionStatus status;
  final String? serverName;
  final String? publicIp;
  final String? activeProtocol;
  final DateTime? connectedAt;
  final TunnelMode? tunnelMode;
  final String? errorMessage;

  const ConnectionStateData({
    this.status = ConnectionStatus.disconnected,
    this.serverName,
    this.publicIp,
    this.activeProtocol,
    this.connectedAt,
    this.tunnelMode,
    this.errorMessage,
  });

  ConnectionStateData copyWith({
    ConnectionStatus? status,
    String? serverName,
    String? publicIp,
    String? activeProtocol,
    DateTime? connectedAt,
    TunnelMode? tunnelMode,
    String? errorMessage,
  }) =>
      ConnectionStateData(
        status: status ?? this.status,
        serverName: serverName ?? this.serverName,
        publicIp: publicIp ?? this.publicIp,
        activeProtocol: activeProtocol ?? this.activeProtocol,
        connectedAt: connectedAt ?? this.connectedAt,
        tunnelMode: tunnelMode ?? this.tunnelMode,
        errorMessage: errorMessage ?? this.errorMessage,
      );

  Duration? get uptime {
    if (connectedAt == null) return null;
    return DateTime.now().difference(connectedAt!);
  }
}

/// Live throughput + cumulative counters for the dashboard.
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
