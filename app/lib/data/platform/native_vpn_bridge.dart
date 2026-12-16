import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:openvpn_dart/openvpn_dart.dart';
import 'package:openvpn_dart/vpn_status.dart' as openvpn;
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/network_settings.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';

/// Adapter from app profiles to the native OpenVPN engine on Android/Windows.
/// Unsupported protocols and tunnel policies fail closed instead of being ignored.
class NativeVpnBridge {
  static const MethodChannel _channel = MethodChannel('esmairo_v/vpn');

  final OpenVPNDart _openVpn = OpenVPNDart();
  Future<void>? _initializing;
  String? _lastConfig;
  String? _activeServer;
  DateTime? _connectedAt;
  final StreamController<ConnectionStateData> _windowsStates = StreamController.broadcast();
  ConnectionStateData _windowsState = const ConnectionStateData();

  NativeVpnBridge() {
    scheduleMicrotask(() => _windowsStates.add(_windowsState));
  }

  void _setWindowsState(ConnectionStatus status, {String? error}) {
    _windowsState = ConnectionStateData(
      status: status,
      serverName: status == ConnectionStatus.disconnected ? null : _activeServer,
      activeProtocol: 'Windows VPN',
      connectedAt: status == ConnectionStatus.connected ? (_connectedAt ??= DateTime.now()) : null,
      tunnelMode: TunnelMode.full,
      errorMessage: error,
    );
    if (status == ConnectionStatus.disconnected || status == ConnectionStatus.error) _connectedAt = null;
    _windowsStates.add(_windowsState);
  }

  Future<void> _ensureInitialized() => _initializing ??= _openVpn.initialize();

  Future<void> connect({
    required VpnProfile profile,
    required List<SplitRule> rules,
    required TunnelMode mode,
    required NetworkSettings settings,
    String? password,
    String? windowsPsk,
  }) async {
    if (Platform.isWindows && profile.provider == VpnProvider.windowsBuiltIn) {
      if (profile.server.trim().isEmpty) throw const VpnEngineException('Enter the VPN server address.');
      if (mode != TunnelMode.full || rules.any((rule) => rule.enabled)) {
        throw const VpnEngineException('Windows built-in VPN currently supports full-tunnel mode only.');
      }
      final tunnelType = switch (profile.vpnType) {
        VpnType.windowsAutomatic => 'Automatic',
        VpnType.windowsPptp => 'Pptp',
        VpnType.windowsL2tp => 'L2tp',
        VpnType.windowsSstp => 'Sstp',
        VpnType.windowsIkev2 => 'Ikev2',
        _ => throw const VpnEngineException('Choose a Windows built-in VPN protocol.'),
      };
      if (profile.vpnType == VpnType.windowsL2tp && (windowsPsk?.isNotEmpty ?? false) == false) {
        throw const VpnEngineException('Enter the L2TP/IPsec pre-shared key supplied by your VPN provider.');
      }
      _activeServer = profile.name;
      _setWindowsState(ConnectionStatus.connecting);
      try {
        await _channel.invokeMethod<void>('connectWindowsVpn', {
          'profileId': profile.id,
          'name': profile.name,
          'server': profile.server.trim(),
          'tunnelType': tunnelType,
          'username': profile.username ?? '',
          'password': password ?? '',
          'preSharedKey': windowsPsk ?? '',
        });
        _activeServer = profile.name;
        _setWindowsState(ConnectionStatus.connected);
        return;
      } on PlatformException catch (e) {
        _setWindowsState(ConnectionStatus.error, error: e.message ?? e.code);
        throw VpnEngineException(e.message ?? e.code);
      } catch (e) {
        _setWindowsState(ConnectionStatus.error, error: e.toString());
        rethrow;
      }
    }
    if (!Platform.isAndroid && !Platform.isWindows) {
      throw const VpnEngineException('No supported VPN engine on this platform.');
    }
    if (profile.vpnType != VpnType.openvpn || profile.openvpn == null) {
      throw const VpnEngineException(
        'This saved profile has no OpenVPN configuration. Edit or create a profile, choose OpenVPN, and paste the complete .ovpn file contents (including its remote line and certificates). A VPN engine cannot connect without a server profile.',
      );
    }
    if (mode != TunnelMode.full || rules.any((r) => r.enabled)) {
      throw const VpnEngineException('This OpenVPN backend currently supports full-tunnel mode only; split-tunnel rules were not applied.');
    }
    final config = _buildOpenVpnConfig(profile, password);
    try {
      await _ensureInitialized();
      if (Platform.isAndroid) {
        final granted = await _openVpn.requestPermissionAndroid();
        if (!granted) throw const VpnEngineException('Android VPN permission was not granted.');
      } else if (Platform.isWindows) {
        await _openVpn.ensureTapDriver();
      }
      _lastConfig = config;
      _activeServer = profile.server;
      await _openVpn.connect(config);
    } on VpnEngineException {
      rethrow;
    } catch (e) {
      throw VpnEngineException('OpenVPN could not start: $e');
    }
  }

  String _buildOpenVpnConfig(VpnProfile profile, String? password) {
    final source = profile.openvpn!.configText.trim();
    if (source.isEmpty) throw const VpnEngineException('The .ovpn configuration is empty.');
    if (!RegExp(r'^\s*remote\s+', multiLine: true).hasMatch(source)) {
      throw const VpnEngineException('The .ovpn configuration has no remote server directive.');
    }
    var config = source;
    final user = profile.username?.trim() ?? '';
    final hasSavedCredentials = user.isNotEmpty || (password?.isNotEmpty ?? false);
    final inlineCredentials = RegExp(r'<auth-user-pass>[\s\S]*?</auth-user-pass>', caseSensitive: false);
    final externalAuthDirective = RegExp(r'^\s*auth-user-pass(?:\s+[^\r\n]+)?\s*$', multiLine: true);
    if (hasSavedCredentials) {
      config = config.replaceAll(externalAuthDirective, '').replaceAll(inlineCredentials, '');
    } else if (externalAuthDirective.hasMatch(config)) {
      throw const VpnEngineException('This .ovpn profile requires saved username and password credentials.');
    }
    final certs = profile.openvpn!;
    if (certs.caCert.trim().isNotEmpty && !RegExp(r'<ca>', caseSensitive: false).hasMatch(config)) {
      config += '\n<ca>\n${certs.caCert.trim()}\n</ca>\n';
    }
    if (certs.clientCert.trim().isNotEmpty && !RegExp(r'<cert>', caseSensitive: false).hasMatch(config)) {
      config += '\n<cert>\n${certs.clientCert.trim()}\n</cert>\n';
    }
    if (certs.tlsKey.trim().isNotEmpty && !RegExp(r'<key>', caseSensitive: false).hasMatch(config)) {
      config += '\n<key>\n${certs.tlsKey.trim()}\n</key>\n';
    }
    if (hasSavedCredentials) {
      if (user.isEmpty || password == null || password.isEmpty) {
        throw const VpnEngineException('Both username and password are required by this profile.');
      }
      if (user.contains('\n') || user.contains('\r') || password.contains('\n') || password.contains('\r')) {
        throw const VpnEngineException('Credentials contain unsupported line breaks.');
      }
      config += '\n<auth-user-pass>\n$user\n$password\n</auth-user-pass>\n';
    }
    return config;
  }

  Future<void> disconnect() async {
    if (Platform.isWindows && _activeServer != null) {
      try {
        await _channel.invokeMethod<void>('disconnectWindowsVpn');
        _activeServer = null;
        _setWindowsState(ConnectionStatus.disconnected);
        return;
      } on PlatformException catch (e) {
        throw VpnEngineException(e.message ?? e.code);
      }
    }
    if (Platform.isAndroid || Platform.isWindows) await _openVpn.disconnect();
  }

  Future<void> reconnectLast() async {
    final config = _lastConfig;
    if (config == null) throw const VpnEngineException('No OpenVPN profile is available to reconnect.');
    await _ensureInitialized();
    await _openVpn.connect(config);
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
    if (Platform.isWindows) return _windowsStates.stream;
    if (!Platform.isAndroid) {
      return Stream.value(const ConnectionStateData());
    }
    return _openVpn.statusStream().map((status) {
        final mapped = switch (status) {
          openvpn.ConnectionStatus.connecting => ConnectionStatus.connecting,
          openvpn.ConnectionStatus.connected => ConnectionStatus.connected,
          openvpn.ConnectionStatus.disconnecting => ConnectionStatus.connecting,
          openvpn.ConnectionStatus.disconnected => ConnectionStatus.disconnected,
          openvpn.ConnectionStatus.unknown => ConnectionStatus.error,
        };
        if (mapped == ConnectionStatus.connected) _connectedAt ??= DateTime.now();
        if (mapped == ConnectionStatus.disconnected || mapped == ConnectionStatus.error) _connectedAt = null;
        return ConnectionStateData(
          status: mapped,
          serverName: _activeServer,
          activeProtocol: 'OpenVPN',
          connectedAt: _connectedAt,
          tunnelMode: TunnelMode.full,
        );
    });
  }

  Stream<TransferStats> get statsStream {
    if (Platform.isWindows || !Platform.isAndroid) {
      return Stream.value(const TransferStats());
    }
    return Stream<TransferStats>.periodic(
        const Duration(seconds: 1),
        (_) => const TransferStats(),
      ).asyncMap((_) async {
        final stats = await _openVpn.tunnelStatistics();
        return TransferStats(
          rxTotalBytes: stats?.totalDownload ?? 0,
          txTotalBytes: stats?.totalUpload ?? 0,
        );
      });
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
