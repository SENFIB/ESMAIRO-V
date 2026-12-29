import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/network_settings.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';

/// Bridge to the native VPN engine (Android Kotlin / Windows C++).
///
/// Uses a [MethodChannel] for commands and an [EventChannel] for live state/stats.
/// On platforms where the native plugin is absent (e.g. `flutter test` on Linux or
/// the desktop dev host without the engine), calls surface a clear, non-faking error
/// instead of pretending to connect.
class NativeVpnBridge {
  static const MethodChannel _channel = MethodChannel('esmairo_v/vpn');
  static const EventChannel _stateChannel = EventChannel('esmairo_v/vpn/state');
  static const EventChannel _statsChannel = EventChannel('esmairo_v/vpn/stats');

  NativeVpnBridge();

  Future<void> connect({
    required VpnProfile profile,
    required List<SplitRule> rules,
    required TunnelMode mode,
    required NetworkSettings settings,
    Map<String, String> secrets = const {},
  }) async {
    try {
      // A single JSON request keeps the Dart, Kotlin and Windows native
      // contracts identical. Secrets are included only in this in-memory request;
      // profile persistence and export continue to use the sanitized serializer.
      final request = <String, dynamic>{
        'profile': profile.toJson(),
        'rules': rules.map((r) => r.toJson()).toList(),
        'mode': mode.name,
        'settings': settings.toJson(),
        'secrets': secrets,
      };
      await _channel.invokeMethod<void>('connect', {
        'requestJson': jsonEncode(request),
        // Keep the original fields for older native runners and diagnostics.
        'profile': profile.toJson(),
        'rules': rules.map((r) => r.toJson()).toList(),
        'mode': mode.name,
        'settings': settings.toJson(),
      });
    } on PlatformException catch (e) {
      throw VpnEngineException(
        'Native VPN engine error: ${e.message ?? e.code}. '
        'Build the Android or Windows target with the native engine to connect.',
      );
    } on MissingPluginException {
      throw const VpnEngineException(
        'Native VPN engine is not available on this platform. '
        'Run on Android or Windows with the native backend compiled in.',
      );
    }
  }

  Future<void> disconnect() async {
    try {
      await _channel.invokeMethod<void>('disconnect');
    } on MissingPluginException {
      // No-op on unsupported platforms.
    } on PlatformException {
      rethrow;
    }
  }

  Future<void> reconnectLast() async {
    try {
      await _channel.invokeMethod<void>('reconnectLast');
    } on MissingPluginException {
      // No-op on unsupported platforms.
    }
  }

  /// Enumerate installed apps for per-app tunneling. Returns an empty list on
  /// platforms without the native backend (so the UI can show a clear hint).
  Future<List<InstalledApp>> listApps() async {
    try {
      final result = await _channel.invokeMethod<List<dynamic>>('listApps');
      return (result ?? [])
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => InstalledApp(
                name: (e['name'] as String?) ?? 'Unknown',
                package: (e['package'] as String?) ?? '',
                path: (e['path'] as String?) ?? '',
              ))
          .toList();
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  Stream<ConnectionStateData> get stateStream {
    return _stateChannel.receiveBroadcastStream().map((e) {
      final map = jsonDecode(jsonEncode(e)) as Map<String, dynamic>;
      return _parseState(map);
    });
  }

  Stream<TransferStats> get statsStream {
    return _statsChannel.receiveBroadcastStream().map((e) {
      final map = jsonDecode(jsonEncode(e)) as Map<String, dynamic>;
      return TransferStats(
        rxTotalBytes: (map['rxTotalBytes'] as num? ?? 0).toInt(),
        txTotalBytes: (map['txTotalBytes'] as num? ?? 0).toInt(),
        rxSpeedBps: (map['rxSpeedBps'] as num? ?? 0).toDouble(),
        txSpeedBps: (map['txSpeedBps'] as num? ?? 0).toDouble(),
      );
    });
  }

  static ConnectionStateData _parseState(Map<String, dynamic> m) {
    final status = ConnectionStatus.values.firstWhere(
      (e) => e.name == (m['status'] as String? ?? 'disconnected'),
      orElse: () => ConnectionStatus.disconnected,
    );
    final mode = m['tunnelMode'] == null
        ? null
        : TunnelMode.values.firstWhere(
            (e) => e.name == m['tunnelMode'],
            orElse: () => TunnelMode.full,
          );
    return ConnectionStateData(
      status: status,
      serverName: m['serverName'] as String?,
      publicIp: m['publicIp'] as String?,
      activeProtocol: m['activeProtocol'] as String?,
      connectedAt: m['connectedAt'] == null
          ? null
          : DateTime.tryParse(m['connectedAt'] as String),
      tunnelMode: mode,
      errorMessage: m['errorMessage'] as String?,
    );
  }

  /// Snapshot of the OS route table (text). Requires the native engine.
  Future<String> fetchRouteTable() async {
    try {
      final r = await _channel.invokeMethod<String>('getRouteTable');
      return r ?? '(empty)';
    } on MissingPluginException {
      return '(route table requires the native engine on Android / Windows)';
    } on PlatformException {
      return '(unavailable)';
    }
  }

  /// Current DNS configuration/status. Requires the native engine.
  Future<Map<String, dynamic>> fetchDnsStatus() async {
    try {
      final r = await _channel.invokeMethod<Map<dynamic, dynamic>>('getDnsStatus');
      return Map<String, dynamic>.from(r ?? {});
    } on MissingPluginException {
      return const {'status': 'unavailable'};
    } on PlatformException {
      return const {'status': 'unavailable'};
    }
  }

  /// Trigger a network-change handling cycle (used to test reconnect logic).
  Future<void> simulateNetworkChange() async {
    try {
      await _channel.invokeMethod<void>('simulateNetworkChange');
    } on MissingPluginException {
      // No-op on unsupported platforms.
    }
  }
}

class VpnEngineException implements Exception {
  final String message;
  const VpnEngineException(this.message);
  @override
  String toString() => 'VpnEngineException: $message';
}

/// An installed application discovered by the native layer.
class InstalledApp {
  final String name;
  final String package; // Android package name or Windows exe name
  final String path; // executable path (Windows) or package (Android)
  const InstalledApp({required this.name, required this.package, required this.path});
}
