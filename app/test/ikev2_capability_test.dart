import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:esmairo_v/core/engine/ikev2_policy.dart';
import 'package:esmairo_v/core/engine/protocol_capability.dart';
import 'package:esmairo_v/core/models/network_settings.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';

void main() {
  test('IKEv2 native engines are attemptable but not traffic-verified', () {
    for (final platform in VpnPlatform.values) {
      final capability = VpnProtocolCapabilities.find('ikev2', platform);
      expect(capability, isNotNull);
      expect(capability!.canAttempt, isTrue);
      expect(capability.canClaimOperational, isFalse);
      expect(capability.trafficVerified, isFalse);
      expect(capability.statusKey, contains('verification pending'));
    }
  });

  test('IKEv2 security options fail explicitly before a native attempt', () {
    final profile = VpnProfile.create(
      provider: VpnProvider.ikev2,
      name: 'IKEv2',
      server: 'vpn.example.com',
      vpnType: VpnType.ikev2,
      protocolSettings: const {'authType': 'psk'},
    );
    for (final platform in VpnPlatform.values) {
      final blocker = ikev2AttemptBlocker(profile, platform, const NetworkSettings());
      expect(blocker, isNotNull);
      expect(blocker, contains('Kill Switch'));
      expect(blocker, contains('DNS leak protection'));
      expect(
        ikev2AttemptBlocker(
          profile,
          platform,
          const NetworkSettings(killSwitch: false, dnsLeakProtection: false),
        ),
        isNull,
      );
    }
  });

  test('Windows rejects EAP and other authentication methods it cannot enforce', () {
    final settings = const NetworkSettings(killSwitch: false, dnsLeakProtection: false);
    for (final authType in ['eap-mschapv2', 'certificate', 'eap-gtc', 'eap-md5']) {
      final profile = VpnProfile.create(
        provider: VpnProvider.ikev2,
        name: 'IKEv2 $authType',
        server: 'vpn.example.com',
        vpnType: VpnType.ikev2,
        protocolSettings: {'authType': authType},
      );
      expect(
        ikev2AttemptBlocker(profile, VpnPlatform.windows, settings),
        contains('PSK only'),
        reason: authType,
      );
      expect(ikev2AttemptBlocker(profile, VpnPlatform.android, settings), isNull);
    }

    final pskProfile = VpnProfile.create(
      provider: VpnProvider.ikev2,
      name: 'PSK IKEv2',
      server: 'vpn.example.com',
      vpnType: VpnType.ikev2,
      protocolSettings: const {'authType': 'psk'},
    );
    expect(ikev2AttemptBlocker(pskProfile, VpnPlatform.windows, settings), isNull);
  });

  test('other unimplemented engines remain blocked', () {
    debugDefaultTargetPlatformOverride = null;
    expect(VpnProtocolCapabilities.isImplemented('openvpn', VpnPlatform.android), isFalse);
    expect(VpnProtocolCapabilities.isImplemented('l2tp-ipsec', VpnPlatform.windows), isFalse);
  });
}
