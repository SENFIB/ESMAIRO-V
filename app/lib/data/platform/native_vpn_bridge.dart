import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/network_settings.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';

import 'windows_vpn_process_stub.dart'
    if (dart.library.io) 'windows_vpn_process_io.dart' as windows_process;

/// Bridge to the native VPN engine.
///
/// Android uses the Kotlin MethodChannel/EventChannel API. Windows uses the
/// same JSON contract with a native Go helper process, which owns Wintun and
/// wireguard-go. Neither path emits a successful connection before the native
/// engine has completed its setup.
class NativeVpnBridge {
  static const MethodChannel _channel = MethodChannel('esmairo_v/vpn');
  static const EventChannel _stateChannel = EventChannel('esmairo_v/vpn/state');
  static const EventChannel _statsChannel = EventChannel('esmairo_v/vpn/stats');

  final windows_process.WindowsVpnProcess _windowsProcess;

  /// Presentation metadata for native notifications. It is not a VPN protocol
  /// setting and native engines ignore it.
  String requestLanguage = 'en';

  NativeVpnBridge({windows_process.WindowsVpnProcess? windowsProcess})
      : _windowsProcess = windowsProcess ?? windows_process.WindowsVpnProcess();

  bool get _isWindows => windows_process.WindowsVpnProcess.isSupported;

  /// Native rule capabilities are deliberately conservative. The pure Dart
  /// resolver supports more combinations than these OS backends can enforce.
  bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

  /// Canonical platform identifier persisted with real connection events.
  /// Unknown hosts are deliberately not labelled as Android or Windows.
  String get platform => _isWindows
      ? 'windows'
      : _isAndroid
          ? 'android'
          : 'unknown';

  bool get supportsAppRules => _isAndroid;
  bool get supportsDomainRules => false;
  bool get supportsNetworkRules => _isAndroid || _isWindows;
  bool get supportsDirectNetworkRules => _isAndroid;
  String get ruleSupportMessage {
    if (_isWindows) {
      return 'Windows native enforcement supports IP/CIDR VPN routes in split mode. '
          'App rules, domain rules, and direct network exceptions are rejected.';
    }
    if (_isAndroid) {
      return 'Android supports app rules and prioritized IP/CIDR/range VPN or direct routes. '
          'Domain rules and mixed app/network rules require a forwarding engine and are rejected. '
          'Kill Switch and DNS leak protection require an unbroken full tunnel.';
    }
    return 'Native routing is available only on Android and Windows.';
  }

  Future<void> connect({
    required VpnProfile profile,
    required List<SplitRule> rules,
    required TunnelMode mode,
    required NetworkSettings settings,
    Map<String, String> secrets = const {},
  }) async {
    try {
      // Secrets are included only in this in-memory request. Profile persistence
      // and export continue to use the sanitized serializer.
      final request = <String, dynamic>{
        'profile': profile.toJson(),
        'rules': rules.map((r) => r.toJson()).toList(),
        'mode': mode.name,
        'settings': settings.toJson(),
        'secrets': secrets,
        'language': requestLanguage,
      };
      final requestJson = jsonEncode(request);
      if (_isWindows) {
        await _windowsProcess.connect(requestJson);
        return;
      }
      await _channel.invokeMethod<void>('connect', {
        'requestJson': requestJson,
        // Keep the original fields for older native runners and diagnostics.
        'profile': profile.toJson(),
        'rules': rules.map((r) => r.toJson()).toList(),
        'mode': mode.name,
        'settings': settings.toJson(),
        'language': requestLanguage,
      });
    } on windows_process.VpnProcessException catch (e) {
      throw VpnEngineException(e.message);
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
      if (_isWindows) {
        await _windowsProcess.disconnect();
        return;
      }
      await _channel.invokeMethod<void>('disconnect');
    } on windows_process.VpnProcessException catch (e) {
      throw VpnEngineException(e.message);
    } on MissingPluginException {
      // No-op on unsupported platforms.
    }
  }

  Future<void> reconnectLast() async {
    try {
      if (_isWindows) {
        await _windowsProcess.reconnectLast();
        return;
      }
      await _channel.invokeMethod<void>('reconnectLast');
    } on windows_process.VpnProcessException catch (e) {
      throw VpnEngineException(e.message);
    } on MissingPluginException {
      // No-op on unsupported platforms.
    }
  }

  /// Enumerate installed applications through the native OS layer.
  Future<List<InstalledApp>> listApps() async {
    try {
      final result = _isWindows
          ? await _windowsProcess.listApps()
          : await _channel.invokeMethod<List<dynamic>>('listApps');
      return (result ?? const [])
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => InstalledApp(
                name: (e['name'] as String?) ?? '',
                package: (e['package'] as String?) ?? '',
                path: (e['path'] as String?) ?? '',
              ))
          .toList();
    } on windows_process.VpnProcessException catch (e) {
      throw VpnEngineException(e.message);
    } on MissingPluginException {
      return const [];
    } on PlatformException catch (e) {
      throw VpnEngineException('Could not enumerate installed applications: ${e.message}');
    }
  }

  Stream<ConnectionStateData> get stateStream {
    if (_isWindows) {
      return _windowsProcess.stateStream.map(_parseState);
    }
    return _stateChannel.receiveBroadcastStream().map((e) {
      if (e == null) {
        return const ConnectionStateData(
          status: ConnectionStatus.error,
          errorMessage: 'Empty native VPN state event',
        );
      }
      final decoded = jsonDecode(jsonEncode(e));
      if (decoded is! Map) {
        return const ConnectionStateData(
          status: ConnectionStatus.error,
          errorMessage: 'Invalid native VPN state event',
        );
      }
      return _parseState(Map<String, dynamic>.from(decoded));
    });
  }

  Stream<TransferStats> get statsStream {
    if (_isWindows) {
      return _windowsProcess.statsStream.map(_parseStats);
    }
    return _statsChannel.receiveBroadcastStream().map((e) {
      if (e == null) return const TransferStats();
      final decoded = jsonDecode(jsonEncode(e));
      if (decoded is! Map) return const TransferStats();
      return _parseStats(Map<String, dynamic>.from(decoded));
    });
  }

  static TransferStats _parseStats(Map<String, dynamic> map) => TransferStats(
        rxTotalBytes: (map['rxTotalBytes'] as num? ?? 0).toInt(),
        txTotalBytes: (map['txTotalBytes'] as num? ?? 0).toInt(),
        rxSpeedBps: (map['rxSpeedBps'] as num? ?? 0).toDouble(),
        txSpeedBps: (map['txSpeedBps'] as num? ?? 0).toDouble(),
      );

  static ConnectionStateData _parseState(Map<String, dynamic> m) {
    final rawStatus = m['status'] as String?;
    final validStatus = rawStatus != null &&
        ConnectionStatus.values.any((value) => value.name == rawStatus);
    final status = validStatus
        ? ConnectionStatus.values.firstWhere((value) => value.name == rawStatus)
        : ConnectionStatus.error;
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
      errorMessage: m['errorMessage'] as String? ??
          (validStatus ? null : 'Invalid or missing native VPN state'),
    );
  }

  /// Snapshot of the OS route table (text). Requires the native engine.
  Future<String> fetchRouteTable() async {
    try {
      if (_isWindows) return await _windowsProcess.getRouteTable();
      final result = await _channel.invokeMethod<String>('getRouteTable');
      return result ?? '(empty)';
    } on windows_process.VpnProcessException catch (e) {
      throw VpnEngineException(e.message);
    } on MissingPluginException {
      return '(route table requires the native engine on Android / Windows)';
    } on PlatformException {
      return '(unavailable)';
    }
  }

  /// Current DNS configuration/status. Requires the native engine.
  Future<Map<String, dynamic>> fetchDnsStatus() async {
    try {
      if (_isWindows) {
        return Map<String, dynamic>.from(await _windowsProcess.getDnsStatus());
      }
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>('getDnsStatus');
      return Map<String, dynamic>.from(result ?? {});
    } on windows_process.VpnProcessException catch (e) {
      throw VpnEngineException(e.message);
    } on MissingPluginException {
      return const {'status': 'unavailable'};
    } on PlatformException {
      return const {'status': 'unavailable'};
    }
  }

  /// Trigger a network-change handling cycle (used to test reconnect logic).
  Future<void> simulateNetworkChange() async {
    try {
      if (_isWindows) {
        await _windowsProcess.simulateNetworkChange();
        return;
      }
      await _channel.invokeMethod<void>('simulateNetworkChange');
    } on windows_process.VpnProcessException catch (e) {
      throw VpnEngineException(e.message);
    } on MissingPluginException {
      // No-op on unsupported platforms.
    }
  }

  void dispose() => _windowsProcess.dispose();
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
