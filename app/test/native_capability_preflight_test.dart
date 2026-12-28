import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:esmairo_v/core/engine/protocol_registry.dart';
import 'package:esmairo_v/core/engine/vpn_error.dart';
import 'package:esmairo_v/core/models/network_settings.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';

const noRouting = NativeCapabilities(
  interfaceVersion: 1,
  platform: 'test',
  osVersion: '1',
  protocols: {VpnType.ikev2},
  appRouting: false,
  domainRouting: false,
  ipRouting: false,
  killSwitch: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('OpenVPN is importable but not claimed as an embedded engine', () {
    for (final platform in [VpnPlatform.windows, VpnPlatform.android]) {
      expect(
        VpnEngineRegistry.buildIntegrated(platform),
        isNot(contains(VpnType.openvpn)),
      );
      expect(
        VpnEngineRegistry.buildOfferable(platform),
        contains(VpnType.openvpn),
      );
      expect(
        VpnEngineRegistry.descriptor(VpnType.openvpn)
            .on(platform)
            ?.buildStatus,
        EngineBuildStatus.externalDependency,
      );
    }
  });

  test('Windows dependency diagnostics do not mark unsupported protocols as missing', () {
    final capabilities = NativeCapabilities.fromMap({
      'interfaceVersion': 1,
      'platform': 'windows',
      'osVersion': '11',
      'protocols': ['ikev2'],
      'engineDiagnostics': {
        'openvpn': {'availability': 'dependencyMissing'},
        'softether': {'availability': 'unavailable'},
      },
    });

    expect(capabilities.dependencyMissingProtocols, contains(VpnType.openvpn));
    expect(
      capabilities.dependencyMissingProtocols,
      isNot(contains(VpnType.softether)),
    );
    expect(capabilities.protocols, isNot(contains(VpnType.openvpn)));
  });

  test('connect refreshes volatile native capabilities', () async {
    const channel = MethodChannel('esmairo_v/vpn');
    var capabilityCalls = 0;
    var connectCalls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getCapabilities') {
        capabilityCalls++;
        return {
          'interfaceVersion': 1,
          'platform': 'android',
          'osVersion': 'API 34',
          'protocols': ['ikev2'],
          'appRouting': false,
          'domainRouting': false,
          'ipRouting': false,
          'killSwitch': capabilityCalls > 1,
          'dnsProtection': capabilityCalls > 1,
        };
      }
      if (call.method == 'connect') {
        connectCalls++;
        return null;
      }
      throw PlatformException(code: 'UNEXPECTED_METHOD');
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    final bridge = NativeVpnBridge();
    final initial = await bridge.capabilities();
    expect(initial.killSwitch, isFalse);

    final profile = VpnProfile.create(
      name: 'Refresh test',
      server: 'vpn.example.com',
      vpnType: VpnType.ikev2,
      username: 'user',
      ikev2: const Ikev2Config(),
    );
    await bridge.connect(
      profile: profile,
      credentials: const {'password': 'not-persisted'},
      rules: const [],
      mode: TunnelMode.full,
      settings: const NetworkSettings(
        killSwitchMode: KillSwitchMode.strict,
        dnsLeakProtection: true,
      ),
    );

    expect(capabilityCalls, 2);
    expect(connectCalls, 1);
  });

  test('missing external dependency is distinct and fails before native connect', () async {
    const channel = MethodChannel('esmairo_v/vpn');
    var connectCalls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getCapabilities') {
        return {
          'interfaceVersion': 1,
          'platform': 'android',
          'osVersion': 'API 34',
          'protocols': ['ikev2'],
          'appRouting': false,
          'domainRouting': false,
          'ipRouting': false,
          'killSwitch': false,
          'engineDiagnostics': {
            'openvpn': {'availability': 'dependencyMissing'},
          },
        };
      }
      if (call.method == 'connect') {
        connectCalls++;
        return null;
      }
      throw PlatformException(code: 'UNEXPECTED_METHOD');
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    final profile = VpnProfile.create(
      name: 'Missing OpenVPN dependency',
      server: 'vpn.example.com',
      vpnType: VpnType.openvpn,
      openvpn: const OpenVpnConfig(
        configText: 'client\ndev tun\nproto udp\n'
            'remote vpn.example.com 1194\nremote-cert-tls server\n',
      ),
    );
    await expectLater(
      NativeVpnBridge().connect(
        profile: profile,
        credentials: const {},
        rules: const [],
        mode: TunnelMode.full,
        settings: const NetworkSettings(),
      ),
      throwsA(
        isA<VpnFailure>().having(
          (failure) => failure.code,
          'code',
          VpnErrorCode.dependencyMissing,
        ),
      ),
    );
    expect(connectCalls, 0);
  });

  test('full tunnel permits redundant VPN rules', () {
    NativeCapabilityPreflight.ensureSupported(
      capabilities: noRouting,
      protocol: VpnType.ikev2,
      rules: [
        SplitRule.create(
          type: RuleType.domain,
          target: 'example.com',
          route: RouteChoice.vpn,
        ),
      ],
      mode: TunnelMode.full,
      settings: const NetworkSettings(),
    );
  });

  test('full tunnel rejects an unenforceable direct exception', () {
    expect(
      () => NativeCapabilityPreflight.ensureSupported(
        capabilities: noRouting,
        protocol: VpnType.ikev2,
        rules: [
          SplitRule.create(
            type: RuleType.domain,
            target: 'example.com',
            route: RouteChoice.direct,
          ),
        ],
        mode: TunnelMode.full,
        settings: const NetworkSettings(),
      ),
      throwsA(
        isA<VpnFailure>().having(
          (failure) => failure.code,
          'code',
          VpnErrorCode.capabilityUnavailable,
        ),
      ),
    );
  });

  test('disabled direct rules are not treated as active policy', () {
    NativeCapabilityPreflight.ensureSupported(
      capabilities: noRouting,
      protocol: VpnType.ikev2,
      rules: [
        SplitRule.create(
          type: RuleType.app,
          target: 'com.example.app',
          route: RouteChoice.direct,
        ).copyWith(enabled: false),
      ],
      mode: TunnelMode.full,
      settings: const NetworkSettings(),
    );
  });

  test('split mode is rejected unless all classifiers can be enforced', () {
    expect(
      () => NativeCapabilityPreflight.ensureSupported(
        capabilities: noRouting,
        protocol: VpnType.ikev2,
        rules: const [],
        mode: TunnelMode.split,
        settings: const NetworkSettings(),
      ),
      throwsA(
        isA<VpnFailure>().having(
          (failure) => failure.code,
          'code',
          VpnErrorCode.unsupportedRoutingMode,
        ),
      ),
    );
  });

  test('uses protocol-specific app-routing capability', () {
    const capabilities = NativeCapabilities(
      interfaceVersion: 1,
      platform: 'android',
      osVersion: 'API 34',
      protocols: {VpnType.ikev2, VpnType.wireguard},
      appRouting: false,
      domainRouting: false,
      ipRouting: false,
      killSwitch: false,
      protocolCapabilities: {
        VpnType.wireguard: NativeProtocolCapabilities(
          appRouting: true,
          domainRouting: false,
          ipRouting: false,
          killSwitch: false,
        ),
      },
    );
    NativeCapabilityPreflight.ensureSupported(
      capabilities: capabilities,
      protocol: VpnType.wireguard,
      rules: [
        SplitRule.create(
          type: RuleType.app,
          target: 'com.example.app',
          route: RouteChoice.vpn,
        ),
      ],
      mode: TunnelMode.split,
      settings: const NetworkSettings(),
    );
  });

  test('DNS protection request is rejected when capability is absent', () {
    expect(
      () => NativeCapabilityPreflight.ensureSupported(
        capabilities: noRouting,
        protocol: VpnType.ikev2,
        rules: const [],
        mode: TunnelMode.full,
        settings: const NetworkSettings(dnsLeakProtection: true),
      ),
      throwsA(
        isA<VpnFailure>().having(
          (failure) => failure.code,
          'code',
          VpnErrorCode.capabilityUnavailable,
        ),
      ),
    );
  });

  test('protocol-specific DNS protection capability is honored', () {
    final capabilities = NativeCapabilities.fromMap({
      'interfaceVersion': 1,
      'platform': 'windows',
      'osVersion': 'test',
      'protocols': ['ikev2'],
      'protocolCapabilities': {
        'ikev2': {
          'appRouting': false,
          'domainRouting': true,
          'ipRouting': true,
          'killSwitch': true,
          'dnsProtection': true,
        },
      },
    });
    NativeCapabilityPreflight.ensureSupported(
      capabilities: capabilities,
      protocol: VpnType.ikev2,
      rules: const [],
      mode: TunnelMode.full,
      settings: const NetworkSettings(
        dnsLeakProtection: true,
        killSwitchMode: KillSwitchMode.strict,
      ),
    );
  });

  test('kill switch request is rejected when native capability is absent', () {
    expect(
      () => NativeCapabilityPreflight.ensureSupported(
        capabilities: noRouting,
        protocol: VpnType.ikev2,
        rules: const [],
        mode: TunnelMode.full,
        settings: const NetworkSettings(
          killSwitchMode: KillSwitchMode.strict,
        ),
      ),
      throwsA(
        isA<VpnFailure>().having(
          (failure) => failure.code,
          'code',
          VpnErrorCode.capabilityUnavailable,
        ),
      ),
    );
  });
}
