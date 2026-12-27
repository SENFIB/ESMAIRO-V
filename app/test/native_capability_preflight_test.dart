import 'package:flutter_test/flutter_test.dart';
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
  test('full tunnel permits redundant VPN rules', () {
    NativeCapabilityPreflight.ensureSupported(
      capabilities: noRouting,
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

  test('kill switch request is rejected when native capability is absent', () {
    expect(
      () => NativeCapabilityPreflight.ensureSupported(
        capabilities: noRouting,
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
