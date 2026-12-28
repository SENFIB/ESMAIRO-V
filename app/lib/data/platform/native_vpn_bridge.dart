import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:esmairo_v/core/engine/profile_validator.dart';
import 'package:esmairo_v/core/engine/vpn_error.dart';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/network_settings.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';

class NativeProtocolCapabilities {
  final bool appRouting;
  final bool domainRouting;
  final bool ipRouting;
  final bool killSwitch;
  final bool dnsProtection;

  const NativeProtocolCapabilities({
    required this.appRouting,
    required this.domainRouting,
    required this.ipRouting,
    required this.killSwitch,
    this.dnsProtection = false,
  });

  factory NativeProtocolCapabilities.fromMap(Map<String, dynamic> map) =>
      NativeProtocolCapabilities(
        appRouting: map['appRouting'] as bool? ?? false,
        domainRouting: map['domainRouting'] as bool? ?? false,
        ipRouting: map['ipRouting'] as bool? ?? false,
        killSwitch: map['killSwitch'] as bool? ?? false,
        dnsProtection: map['dnsProtection'] as bool? ?? false,
      );
}

class NativeCapabilities {
  final int interfaceVersion;
  final String platform;
  final String osVersion;
  final Set<VpnType> protocols;
  final Set<VpnType> dependencyMissingProtocols;
  final bool appRouting;
  final bool domainRouting;
  final bool ipRouting;
  final bool killSwitch;
  final bool dnsProtection;
  final Map<VpnType, NativeProtocolCapabilities> protocolCapabilities;

  const NativeCapabilities({
    required this.interfaceVersion,
    required this.platform,
    required this.osVersion,
    required this.protocols,
    required this.appRouting,
    required this.domainRouting,
    required this.ipRouting,
    required this.killSwitch,
    this.dnsProtection = false,
    this.protocolCapabilities = const {},
    this.dependencyMissingProtocols = const {},
  });

  NativeProtocolCapabilities forProtocol(VpnType protocol) =>
      protocolCapabilities[protocol] ??
      NativeProtocolCapabilities(
        appRouting: appRouting,
        domainRouting: domainRouting,
        ipRouting: ipRouting,
        killSwitch: killSwitch,
        dnsProtection: dnsProtection,
      );

  factory NativeCapabilities.fromMap(Map<String, dynamic> map) {
    final protocolNames = (map['protocols'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toSet();
    final rawProtocolCapabilities = map['protocolCapabilities'];
    final perProtocol = <VpnType, NativeProtocolCapabilities>{};
    if (rawProtocolCapabilities is Map) {
      for (final entry in rawProtocolCapabilities.entries) {
        if (entry.key is! String || entry.value is! Map) continue;
        VpnType? type;
        for (final candidate in VpnType.values) {
          if (candidate.name == entry.key) type = candidate;
        }
        if (type != null) {
          perProtocol[type] = NativeProtocolCapabilities.fromMap(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }
    final dependencyMissingProtocols = <VpnType>{};
    final diagnostics = map['engineDiagnostics'];
    if (diagnostics is Map) {
      for (final entry in diagnostics.entries) {
        if (entry.key is! String || entry.value is! Map) continue;
        final type = VpnType.values.where(
          (candidate) => candidate.name == entry.key,
        );
        if (type.isEmpty) continue;
        final availability = (entry.value as Map)['availability'];
        if (availability == 'dependencyMissing') {
          dependencyMissingProtocols.add(type.single);
        }
      }
    }
    return NativeCapabilities(
      interfaceVersion: (map['interfaceVersion'] as num? ?? 0).toInt(),
      platform: map['platform'] as String? ?? 'unknown',
      osVersion: map['osVersion'] as String? ?? 'unknown',
      protocols: VpnType.values
          .where((type) => protocolNames.contains(type.name))
          .toSet(),
      dependencyMissingProtocols: dependencyMissingProtocols,
      appRouting: map['appRouting'] as bool? ?? false,
      domainRouting: map['domainRouting'] as bool? ?? false,
      ipRouting: map['ipRouting'] as bool? ?? false,
      killSwitch: map['killSwitch'] as bool? ?? false,
      dnsProtection: map['dnsProtection'] as bool? ?? false,
      protocolCapabilities: perProtocol,
    );
  }
}

/// Versioned Flutter/native boundary. A command being accepted is not treated
/// as a successful VPN connection; only a native `connected` state event can do
/// that.
class NativeVpnBridge {
  static const interfaceVersion = 1;
  static const MethodChannel _channel = MethodChannel('esmairo_v/vpn');
  static const EventChannel _stateChannel =
      EventChannel('esmairo_v/vpn/state');
  static const EventChannel _statsChannel =
      EventChannel('esmairo_v/vpn/stats');
  static const Duration _capabilityTimeout = Duration(seconds: 10);
  static const Duration _connectCommandTimeout = Duration(seconds: 110);
  static const Duration _disconnectCommandTimeout = Duration(seconds: 20);

  NativeCapabilities? _cachedCapabilities;

  Future<NativeCapabilities> capabilities({bool refresh = false}) async {
    if (!refresh && _cachedCapabilities != null) return _cachedCapabilities!;
    try {
      final value = await _channel.invokeMethod<dynamic>('getCapabilities', {
        'interfaceVersion': interfaceVersion,
      }).timeout(_capabilityTimeout);
      if (value is! Map) {
        throw const VpnFailure(
          code: VpnErrorCode.nativeBuildFailed,
          component: 'platform_channel',
          message: 'Native capability response is malformed.',
        );
      }
      final result = NativeCapabilities.fromMap(
        Map<String, dynamic>.from(value),
      );
      if (result.interfaceVersion != interfaceVersion) {
        throw VpnFailure(
          code: VpnErrorCode.interfaceVersionMismatch,
          component: 'platform_channel',
          message:
              'Dart interface v$interfaceVersion cannot use native interface v${result.interfaceVersion}.',
        );
      }
      _cachedCapabilities = result;
      return result;
    } on TimeoutException {
      throw const VpnFailure(
        code: VpnErrorCode.connectionTimeout,
        component: 'native_capabilities',
        message: 'Native capability detection timed out.',
      );
    } on MissingPluginException {
      throw const VpnFailure(
        code: VpnErrorCode.engineNotAvailable,
        component: 'platform_channel',
        message: 'No ESMAIRO V native VPN plugin is registered on this platform.',
      );
    } on PlatformException catch (error) {
      throw VpnFailure.fromPlatform(
        code: error.code,
        message: error.message,
        details: error.details,
      );
    }
  }

  Future<void> connect({
    required VpnProfile profile,
    required Map<String, String> credentials,
    required List<SplitRule> rules,
    required TunnelMode mode,
    required NetworkSettings settings,
  }) async {
    final issues = ProfileValidator.validate(profile);
    if (issues.isNotEmpty) {
      throw VpnFailure(
        code: VpnErrorCode.invalidProfile,
        component: 'profile_validator',
        message: issues.first.message,
      );
    }
    // Capabilities can change while the app is open (notably Android
    // Always-on lockdown and optional native dependencies). Never authorize a
    // connection from a stale capability snapshot.
    final native = await capabilities(refresh: true);
    if (!native.protocols.contains(profile.vpnType)) {
      final dependencyMissing =
          native.dependencyMissingProtocols.contains(profile.vpnType);
      throw VpnFailure(
        code: dependencyMissing
            ? VpnErrorCode.dependencyMissing
            : VpnErrorCode.engineNotAvailable,
        component: 'protocol_registry',
        message: dependencyMissing
            ? '${profile.vpnType.label} requires an external engine dependency that is not installed or available.'
            : '${profile.vpnType.label} is not available on ${native.platform} ${native.osVersion}.',
      );
    }
    NativeCapabilityPreflight.ensureSupported(
      capabilities: native,
      protocol: profile.vpnType,
      rules: rules,
      mode: mode,
      settings: settings,
    );
    try {
      await _channel.invokeMethod<void>('connect', {
        'interfaceVersion': interfaceVersion,
        'profile': profile.toJson(),
        // Credentials are never persisted or logged by the bridge.
        'credentials': credentials,
        'rules': rules.map((rule) => rule.toJson()).toList(),
        'mode': mode.name,
        'settings': settings.toJson(),
      }).timeout(_connectCommandTimeout);
    } on TimeoutException {
      throw const VpnFailure(
        code: VpnErrorCode.connectionTimeout,
        component: 'native_connect_command',
        message: 'The native connection command exceeded its deadline.',
      );
    } on MissingPluginException {
      throw const VpnFailure(
        code: VpnErrorCode.engineNotAvailable,
        component: 'platform_channel',
        message: 'Native VPN engine is unavailable.',
      );
    } on PlatformException catch (error) {
      throw VpnFailure.fromPlatform(
        code: error.code,
        message: error.message,
        details: error.details,
      );
    }
  }

  Future<void> disconnect() async {
    try {
      await _channel.invokeMethod<void>('disconnect', {
        'interfaceVersion': interfaceVersion,
      }).timeout(_disconnectCommandTimeout);
    } on TimeoutException {
      throw const VpnFailure(
        code: VpnErrorCode.connectionTimeout,
        component: 'native_disconnect_command',
        message: 'The native disconnect command exceeded its deadline.',
      );
    } on MissingPluginException {
      throw const VpnFailure(
        code: VpnErrorCode.engineNotAvailable,
        component: 'platform_channel',
        message: 'Native VPN engine is unavailable.',
      );
    } on PlatformException catch (error) {
      throw VpnFailure.fromPlatform(
        code: error.code,
        message: error.message,
        details: error.details,
      );
    }
  }

  Future<List<InstalledApp>> listApps() async {
    try {
      final result = await _channel.invokeMethod<List<dynamic>>('listApps', {
        'interfaceVersion': interfaceVersion,
      });
      return (result ?? const [])
          .whereType<Map<dynamic, dynamic>>()
          .map((item) => InstalledApp(
                name: item['name'] as String? ?? 'Unknown',
                package: item['package'] as String? ?? '',
                path: item['path'] as String? ?? '',
              ))
          .where((item) => item.package.isNotEmpty)
          .toList();
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  Stream<ConnectionStateData> get stateStream =>
      _stateChannel.receiveBroadcastStream().map((event) {
        final map = Map<String, dynamic>.from(
          jsonDecode(jsonEncode(event)) as Map,
        );
        return _parseState(map);
      });

  Stream<TransferStats> get statsStream =>
      _statsChannel.receiveBroadcastStream().map((event) {
        final map = Map<String, dynamic>.from(
          jsonDecode(jsonEncode(event)) as Map,
        );
        return TransferStats(
          rxTotalBytes: (map['rxTotalBytes'] as num? ?? 0).toInt(),
          txTotalBytes: (map['txTotalBytes'] as num? ?? 0).toInt(),
          rxSpeedBps: (map['rxSpeedBps'] as num? ?? 0).toDouble(),
          txSpeedBps: (map['txSpeedBps'] as num? ?? 0).toDouble(),
        );
      });

  static ConnectionStateData _parseState(Map<String, dynamic> map) {
    var rawStatus = map['status'] as String? ?? 'disconnected';
    if (rawStatus == 'error') rawStatus = 'failed';
    final status = ConnectionStatus.values.firstWhere(
      (value) => value.name == rawStatus,
      orElse: () => ConnectionStatus.failed,
    );
    final rawMode = map['tunnelMode'] as String?;
    final mode = rawMode == null
        ? null
        : TunnelMode.values.firstWhere(
            (value) => value.name == rawMode,
            orElse: () => TunnelMode.full,
          );
    return ConnectionStateData(
      status: status,
      profileId: map['profileId'] as String?,
      serverName: map['serverName'] as String?,
      publicIp: map['publicIp'] as String?,
      activeProtocol: map['activeProtocol'] as String?,
      connectedAt: DateTime.tryParse(map['connectedAt'] as String? ?? ''),
      tunnelMode: mode,
      errorCode: map['errorCode'] == null
          ? null
          : VpnErrorCode.parse(map['errorCode'] as String?),
      errorComponent: map['errorComponent'] as String?,
      errorMessage: map['errorMessage'] as String?,
      nativeErrorCode: (map['nativeErrorCode'] as num?)?.toInt(),
    );
  }

  Future<String> fetchRouteTable() async {
    try {
      return await _channel.invokeMethod<String>('getRouteTable', {
            'interfaceVersion': interfaceVersion,
          }) ??
          '(empty)';
    } on MissingPluginException {
      return '(native route diagnostics unavailable)';
    } on PlatformException catch (error) {
      return '(${error.code}: ${error.message ?? 'unavailable'})';
    }
  }

  Future<Map<String, dynamic>> fetchDnsStatus() async {
    try {
      final value = await _channel.invokeMethod<dynamic>('getDnsStatus', {
        'interfaceVersion': interfaceVersion,
      });
      return value is Map
          ? Map<String, dynamic>.from(value)
          : const {'status': 'unavailable'};
    } on MissingPluginException {
      return const {'status': 'unavailable'};
    } on PlatformException catch (error) {
      return {'status': 'error', 'errorCode': error.code};
    }
  }
}

class NativeCapabilityPreflight {
  NativeCapabilityPreflight._();

  static void ensureSupported({
    required NativeCapabilities capabilities,
    required VpnType protocol,
    required List<SplitRule> rules,
    required TunnelMode mode,
    required NetworkSettings settings,
  }) {
    final support = capabilities.forProtocol(protocol);
    final effectiveRules = rules.where((rule) {
      if (!rule.enabled) return false;
      final defaultRoute = switch (mode) {
        TunnelMode.split => RouteChoice.direct,
        TunnelMode.full || TunnelMode.bypass => RouteChoice.vpn,
      };
      return rule.route != defaultRoute;
    }).toList();
    if (mode != TunnelMode.full && effectiveRules.isEmpty) {
      throw const VpnFailure(
        code: VpnErrorCode.unsupportedRoutingMode,
        component: 'capability_preflight',
        message:
            'The selected split-tunnel mode has no enforceable enabled rules.',
      );
    }
    for (final rule in effectiveRules) {
      final supported = switch (rule.type) {
        RuleType.app => support.appRouting,
        RuleType.domain => support.domainRouting,
        RuleType.ipRange => support.ipRouting,
      };
      if (!supported) {
        throw VpnFailure(
          code: VpnErrorCode.capabilityUnavailable,
          component: 'capability_preflight',
          message:
              'The selected backend cannot enforce the enabled ${rule.type.label} rule.',
        );
      }
    }
    if (settings.killSwitchMode != KillSwitchMode.disabled &&
        !support.killSwitch) {
      throw const VpnFailure(
        code: VpnErrorCode.capabilityUnavailable,
        component: 'capability_preflight',
        message:
            'The selected backend cannot enforce the configured kill switch.',
      );
    }
    if (settings.dnsLeakProtection && !support.dnsProtection) {
      throw const VpnFailure(
        code: VpnErrorCode.capabilityUnavailable,
        component: 'capability_preflight',
        message:
            'The selected backend cannot enforce DNS egress protection.',
      );
    }
  }
}

class InstalledApp {
  final String name;
  final String package;
  final String path;

  const InstalledApp({
    required this.name,
    required this.package,
    required this.path,
  });
}
