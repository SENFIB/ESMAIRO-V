import 'package:flutter/foundation.dart';

/// Platforms for which this repository contains a native transport contract.
enum VpnPlatform { android, windows }

/// Honest capability metadata for one protocol/platform cell.
///
/// [engineImplemented] describes code in ESMAIRO-V, not merely an OS feature or
/// a third-party backend. [trafficVerified] is deliberately separate: starting
/// a process is not proof of a working VPN connection.
class VpnProtocolCapability {
  final String protocol;
  final VpnPlatform platform;
  final bool engineImplemented;
  final bool trafficVerified;
  final String backend;
  final String blocker;

  const VpnProtocolCapability({
    required this.protocol,
    required this.platform,
    required this.engineImplemented,
    required this.trafficVerified,
    required this.backend,
    required this.blocker,
  });

  bool get canAttempt => engineImplemented;
  bool get canClaimOperational => engineImplemented && trafficVerified;
  String get statusKey => !engineImplemented
      ? 'unsupported'
      : trafficVerified
          ? 'operational'
          : 'implemented — verification pending';
}

/// Presentation-side audit matrix. Native implementation remains the source of
/// truth for connection behavior; these rows prevent the UI from overclaiming.
abstract class VpnProtocolCapabilities {
  static const String _wireGuardVerificationBlocker =
      'Real endpoint traffic has not been verified on a physical device.';

  static const List<VpnProtocolCapability> entries =
      <VpnProtocolCapability>[
    VpnProtocolCapability(
      protocol: 'wireguard',
      platform: VpnPlatform.android,
      engineImplemented: true,
      trafficVerified: false,
      backend: 'official WireGuard for Android / wireguard-go',
      blocker: _wireGuardVerificationBlocker,
    ),
    VpnProtocolCapability(
      protocol: 'wireguard',
      platform: VpnPlatform.windows,
      engineImplemented: true,
      trafficVerified: false,
      backend: 'wireguard-go / Wintun',
      blocker: _wireGuardVerificationBlocker,
    ),
    VpnProtocolCapability(
      protocol: 'openvpn',
      platform: VpnPlatform.android,
      engineImplemented: false,
      trafficVerified: false,
      backend: 'OpenVPN 3 Core',
      blocker:
          'OpenVPN is not integrated: ESMAIRO-V does not bundle OpenVPN 3 Core or a native Android tunnel adapter.',
    ),
    VpnProtocolCapability(
      protocol: 'openvpn',
      platform: VpnPlatform.windows,
      engineImplemented: false,
      trafficVerified: false,
      backend: 'OpenVPN 3 Core',
      blocker:
          'OpenVPN is not integrated: ESMAIRO-V does not bundle OpenVPN 3 Core or a native Windows tunnel adapter.',
    ),
    VpnProtocolCapability(
      protocol: 'ikev2',
      platform: VpnPlatform.android,
      engineImplemented: true,
      trafficVerified: false,
      backend: 'official strongSwan Android Java/JNI/native engine / Charon VpnService',
      blocker:
          'The native integration is present, but real endpoint traffic has not been verified on a physical device.',
    ),
    VpnProtocolCapability(
      protocol: 'ikev2',
      platform: VpnPlatform.windows,
      engineImplemented: true,
      trafficVerified: false,
      backend: 'Windows RAS / VPNv2 IKEv2',
      blocker:
          'Windows RAS IKEv2 currently attempts PSK only; EAP and other authentication methods are rejected before connection. '
          'Real endpoint traffic and RAS-applied DNS have not been verified on Windows.',
    ),
    VpnProtocolCapability(
      protocol: 'l2tp-ipsec',
      platform: VpnPlatform.android,
      engineImplemented: false,
      trafficVerified: false,
      backend: 'no official strongSwan L2TP client',
      blocker:
          'L2TP/IPsec is not interchangeable with IKEv2; Android has no official strongSwan L2TP client and no adapter is registered.',
    ),
    VpnProtocolCapability(
      protocol: 'l2tp-ipsec',
      platform: VpnPlatform.windows,
      engineImplemented: false,
      trafficVerified: false,
      backend: 'Windows VPNv2',
      blocker:
          'Windows offers L2TP/IPsec, but no ESMAIRO-V VPNv2 adapter is registered.',
    ),
    VpnProtocolCapability(
      protocol: 'sstp',
      platform: VpnPlatform.android,
      engineImplemented: false,
      trafficVerified: false,
      backend: 'no official maintained client',
      blocker:
          'SSTP requires a maintained SSTP client; Android has no official maintained client and no adapter is registered.',
    ),
    VpnProtocolCapability(
      protocol: 'sstp',
      platform: VpnPlatform.windows,
      engineImplemented: false,
      trafficVerified: false,
      backend: 'Windows VPNv2',
      blocker:
          'Windows offers SSTP, but no ESMAIRO-V VPNv2 adapter is registered.',
    ),
    VpnProtocolCapability(
      protocol: 'softether',
      platform: VpnPlatform.android,
      engineImplemented: false,
      trafficVerified: false,
      backend: 'no stable official SoftEther client',
      blocker:
          'SoftEther requires a stable official native client; Android has no integrated SoftEther adapter.',
    ),
    VpnProtocolCapability(
      protocol: 'softether',
      platform: VpnPlatform.windows,
      engineImplemented: false,
      trafficVerified: false,
      backend: 'official SoftEther VPN Client',
      blocker:
          'SoftEther requires the official SoftEther VPN Client or a stable native adapter; none is integrated.',
    ),
    VpnProtocolCapability(
      protocol: 'v2ray',
      platform: VpnPlatform.android,
      engineImplemented: false,
      trafficVerified: false,
      backend: 'Xray-core TUN',
      blocker:
          'V2Ray-compatible protocols require Xray-core with TUN and a real endpoint test; no adapter is registered.',
    ),
    VpnProtocolCapability(
      protocol: 'v2ray',
      platform: VpnPlatform.windows,
      engineImplemented: false,
      trafficVerified: false,
      backend: 'Xray-core TUN',
      blocker:
          'V2Ray-compatible protocols require Xray-core with TUN and a real endpoint test; no adapter is registered.',
    ),
    VpnProtocolCapability(
      protocol: 'built-in',
      platform: VpnPlatform.android,
      engineImplemented: false,
      trafficVerified: false,
      backend: 'not applicable',
      blocker: 'Windows built-in VPN is only applicable to Windows.',
    ),
    VpnProtocolCapability(
      protocol: 'built-in',
      platform: VpnPlatform.windows,
      engineImplemented: false,
      trafficVerified: false,
      backend: 'Windows VPNv2',
      blocker:
          'Windows built-in VPN requires a VPNv2 adapter; no built-in backend is registered.',
    ),
  ];

  static const List<String> protocolIds = <String>[
    'wireguard',
    'openvpn',
    'ikev2',
    'l2tp-ipsec',
    'sstp',
    'softether',
    'v2ray',
    'built-in',
  ];

  static VpnPlatform? get currentPlatform => switch (defaultTargetPlatform) {
        TargetPlatform.android => VpnPlatform.android,
        TargetPlatform.windows => VpnPlatform.windows,
        _ => null,
      };

  static VpnPlatform? platformFromId(String id) => switch (id) {
        'android' => VpnPlatform.android,
        'windows' => VpnPlatform.windows,
        _ => null,
      };

  static List<VpnProtocolCapability> forProtocol(String protocol) =>
      entries.where((entry) => entry.protocol == protocol).toList();

  static VpnProtocolCapability? find(
    String protocol,
    VpnPlatform platform,
  ) {
    for (final entry in entries) {
      if (entry.protocol == protocol && entry.platform == platform) {
        return entry;
      }
    }
    return null;
  }

  static bool isImplemented(String protocol, VpnPlatform platform) =>
      find(protocol, platform)?.canAttempt ?? false;
}
