import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:esmairo_v/core/engine/protocol_capability.dart';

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

  test('other unimplemented engines remain blocked', () {
    debugDefaultTargetPlatformOverride = null;
    expect(VpnProtocolCapabilities.isImplemented('openvpn', VpnPlatform.android), isFalse);
    expect(VpnProtocolCapabilities.isImplemented('l2tp-ipsec', VpnPlatform.windows), isFalse);
  });
}
