import 'package:esmairo_v/core/engine/protocol_capability.dart';
import 'package:esmairo_v/core/models/network_settings.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';

/// Returns an actionable error for an IKEv2 request that the selected native
/// backend cannot enforce. This runs before a session/history row is created;
/// it never silently disables a security setting or changes the saved profile.
String? ikev2AttemptBlocker(
  VpnProfile profile,
  VpnPlatform? platform,
  NetworkSettings settings,
) {
  if (profile.vpnType != VpnType.ikev2) return null;

  final unsupported = <String>[
    if (settings.killSwitch) 'Kill Switch',
    if (settings.dnsLeakProtection) 'DNS leak protection',
  ];
  if (unsupported.isNotEmpty) {
    final backend = platform == VpnPlatform.windows
        ? 'Windows RAS IKEv2'
        : 'Android strongSwan IKEv2';
    return '$backend does not implement ${unsupported.join(' and ')}. '
        'Disable the listed option(s) in Network & Security before connecting, '
        'or use WireGuard for enforced Kill Switch protection.';
  }

  if (platform == VpnPlatform.windows) {
    final authType = (profile.effectiveProtocolSettings['authType'] ??
            profile.ikev2?.authType ??
            'eap-mschapv2')
        .trim()
        .toLowerCase();
    if (authType != 'psk') {
      return 'Windows RAS IKEv2 currently supports PSK only. '
          'EAP-MSCHAPv2 identity handling, certificates, EAP-GTC and EAP-MD5 '
          'are not implemented; choose PSK or another backend.';
    }
  }
  return null;
}
