import 'package:esmairo_v/core/models/vpn_profile.dart';

enum VpnPlatform { windows, android }

enum EngineBuildStatus {
  integrated,
  dependencyRequired,
  externalDependency,
  unavailable,
  disabled,
}

class ProtocolPlatformSupport {
  final VpnPlatform platform;
  final String backend;
  final EngineBuildStatus buildStatus;
  final String minimumOs;
  final bool fullTunnel;
  final bool appRouting;
  final bool ipRouting;
  final bool domainRouting;
  final String limitation;

  const ProtocolPlatformSupport({
    required this.platform,
    required this.backend,
    required this.buildStatus,
    required this.minimumOs,
    required this.fullTunnel,
    required this.appRouting,
    required this.ipRouting,
    required this.domainRouting,
    this.limitation = '',
  });
}

class ProtocolDescriptor {
  final VpnType type;
  final String configFormat;
  final String authentication;
  final List<ProtocolPlatformSupport> platforms;
  final bool enabledByDefault;

  const ProtocolDescriptor({
    required this.type,
    required this.configFormat,
    required this.authentication,
    required this.platforms,
    this.enabledByDefault = true,
  });

  ProtocolPlatformSupport? on(VpnPlatform platform) {
    for (final support in platforms) {
      if (support.platform == platform) return support;
    }
    return null;
  }
}

/// Source of truth for what is actually wired into this repository. Runtime
/// capability negotiation can further narrow this list (for example Android
/// IKEv2 requires API 30+).
class VpnEngineRegistry {
  VpnEngineRegistry._();

  static const descriptors = <ProtocolDescriptor>[
    ProtocolDescriptor(
      type: VpnType.l2tpIpsec,
      configFormat: 'server + username/password + IPsec PSK',
      authentication: 'EAP/MS-CHAPv2 and pre-shared key',
      platforms: [
        ProtocolPlatformSupport(
          platform: VpnPlatform.windows,
          backend: 'Windows RAS (VS_L2tpOnly)',
          buildStatus: EngineBuildStatus.integrated,
          minimumOs: 'Windows 10 x64',
          fullTunnel: true,
          appRouting: false,
          ipRouting: true,
          domainRouting: true,
          limitation:
              'IP/CIDR/range and connect-time DNS routes are integrated. Per-app routing still requires a signed WFP redirect callout.',
        ),
        ProtocolPlatformSupport(
          platform: VpnPlatform.android,
          backend: 'No backend integrated',
          buildStatus: EngineBuildStatus.unavailable,
          minimumOs: 'Android 8',
          fullTunnel: false,
          appRouting: false,
          ipRouting: false,
          domainRouting: false,
          limitation: 'Android has no public built-in L2TP client API; a maintained native transport is required.',
        ),
      ],
    ),
    ProtocolDescriptor(
      type: VpnType.ikev2,
      configFormat: 'server + identity + authentication',
      authentication: 'EAP username/password or PSK',
      platforms: [
        ProtocolPlatformSupport(
          platform: VpnPlatform.windows,
          backend: 'Windows RAS (VS_Ikev2Only)',
          buildStatus: EngineBuildStatus.integrated,
          minimumOs: 'Windows 10 x64',
          fullTunnel: true,
          appRouting: false,
          ipRouting: true,
          domainRouting: true,
          limitation:
              'IP/CIDR/range and connect-time DNS routes are integrated; per-app routing requires a signed WFP redirect callout.',
        ),
        ProtocolPlatformSupport(
          platform: VpnPlatform.android,
          backend: 'Android VpnManager + Ikev2VpnProfile',
          buildStatus: EngineBuildStatus.integrated,
          minimumOs: 'Android 11 (API 30)',
          fullTunnel: true,
          appRouting: false,
          ipRouting: false,
          domainRouting: false,
          limitation: 'Android 8–10 need a separate IKE transport; per-app lists require a VpnService backend.',
        ),
      ],
    ),
    ProtocolDescriptor(
      type: VpnType.sstp,
      configFormat: 'server + username/password',
      authentication: 'EAP/MS-CHAPv2',
      platforms: [
        ProtocolPlatformSupport(
          platform: VpnPlatform.windows,
          backend: 'Windows RAS (VS_SstpOnly)',
          buildStatus: EngineBuildStatus.integrated,
          minimumOs: 'Windows 10 x64',
          fullTunnel: true,
          appRouting: false,
          ipRouting: true,
          domainRouting: true,
          limitation:
              'IP/CIDR/range and connect-time DNS routes are integrated; per-app routing requires a signed WFP redirect callout.',
        ),
        ProtocolPlatformSupport(
          platform: VpnPlatform.android,
          backend: 'No backend integrated',
          buildStatus: EngineBuildStatus.unavailable,
          minimumOs: 'Android 8',
          fullTunnel: false,
          appRouting: false,
          ipRouting: false,
          domainRouting: false,
        ),
      ],
    ),
    ProtocolDescriptor(
      type: VpnType.openvpn,
      configFormat: 'OpenVPN profile (.ovpn)',
      authentication: 'certificate and/or username/password',
      platforms: [
        ProtocolPlatformSupport(
          platform: VpnPlatform.windows,
          backend: 'OpenVPN Community openvpn.exe process + management interface',
          buildStatus: EngineBuildStatus.externalDependency,
          minimumOs: 'Windows 10 x64 + maintained OpenVPN Community 2.6/2.7',
          fullTunnel: true,
          appRouting: false,
          ipRouting: false,
          domainRouting: false,
          limitation:
              'The signed OpenVPN dependency and a compatible TUN/DCO driver are detected at runtime; profile-defined routing is used.',
        ),
        ProtocolPlatformSupport(
          platform: VpnPlatform.android,
          backend: 'OpenVPN for Android external AIDL API',
          buildStatus: EngineBuildStatus.externalDependency,
          minimumOs: 'Android 8 + de.blinkt.openvpn',
          fullTunnel: true,
          appRouting: false,
          ipRouting: false,
          domainRouting: false,
          limitation:
              'Requires the separately installed maintained OpenVPN for Android app and explicit external-API/VPN consent.',
        ),
      ],
    ),
    ProtocolDescriptor(
      type: VpnType.wireguard,
      configFormat: 'WireGuard key/peer configuration',
      authentication: 'Curve25519 key pair',
      platforms: [
        ProtocolPlatformSupport(
          platform: VpnPlatform.windows,
          backend: 'WireGuardNT backend not yet vendored',
          buildStatus: EngineBuildStatus.dependencyRequired,
          minimumOs: 'Windows 10 x64',
          fullTunnel: false,
          appRouting: false,
          ipRouting: false,
          domainRouting: false,
        ),
        ProtocolPlatformSupport(
          platform: VpnPlatform.android,
          backend: 'Official WireGuard Android tunnel library (GoBackend)',
          buildStatus: EngineBuildStatus.integrated,
          minimumOs: 'Android 8 (API 26)',
          fullTunnel: true,
          appRouting: true,
          ipRouting: true,
          domainRouting: false,
          limitation:
              'App allow/exclude and IPv4/IPv6 host/CIDR/range rules are supported; domain rules and programmatic lockdown are rejected.',
        ),
      ],
    ),
    ProtocolDescriptor(
      type: VpnType.softEther,
      configFormat: 'SoftEther account/server configuration',
      authentication: 'password or certificate',
      platforms: [
        ProtocolPlatformSupport(
          platform: VpnPlatform.windows,
          backend: 'SoftEther client not yet integrated',
          buildStatus: EngineBuildStatus.dependencyRequired,
          minimumOs: 'Windows 10 x64',
          fullTunnel: false,
          appRouting: false,
          ipRouting: false,
          domainRouting: false,
        ),
        ProtocolPlatformSupport(
          platform: VpnPlatform.android,
          backend: 'No maintained embedded client integrated',
          buildStatus: EngineBuildStatus.unavailable,
          minimumOs: 'Android 8',
          fullTunnel: false,
          appRouting: false,
          ipRouting: false,
          domainRouting: false,
        ),
      ],
    ),
    ProtocolDescriptor(
      type: VpnType.pptp,
      configFormat: 'legacy PPTP',
      authentication: 'legacy password authentication',
      enabledByDefault: false,
      platforms: [
        ProtocolPlatformSupport(
          platform: VpnPlatform.windows,
          backend: 'Disabled by policy',
          buildStatus: EngineBuildStatus.disabled,
          minimumOs: 'Windows 10 x64',
          fullTunnel: false,
          appRouting: false,
          ipRouting: false,
          domainRouting: false,
          limitation: 'PPTP is cryptographically obsolete and is never offered by default.',
        ),
        ProtocolPlatformSupport(
          platform: VpnPlatform.android,
          backend: 'Disabled by policy',
          buildStatus: EngineBuildStatus.disabled,
          minimumOs: 'Android 8',
          fullTunnel: false,
          appRouting: false,
          ipRouting: false,
          domainRouting: false,
        ),
      ],
    ),
  ];

  static ProtocolDescriptor descriptor(VpnType type) =>
      descriptors.firstWhere((item) => item.type == type);

  static List<VpnType> buildIntegrated(VpnPlatform platform) => descriptors
      .where((item) => item.enabledByDefault)
      .where((item) =>
          item.on(platform)?.buildStatus == EngineBuildStatus.integrated)
      .map((item) => item.type)
      .toList(growable: false);

  /// Profiles that the editor may offer for import. External-engine adapters
  /// remain visible, but runtime capabilities must still authorize each connect.
  static List<VpnType> buildOfferable(VpnPlatform platform) => descriptors
      .where((item) => item.enabledByDefault)
      .where((item) =>
          item.on(platform)?.buildStatus == EngineBuildStatus.integrated ||
          item.on(platform)?.buildStatus == EngineBuildStatus.externalDependency)
      .map((item) => item.type)
      .toList(growable: false);
}
