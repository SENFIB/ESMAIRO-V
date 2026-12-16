import 'package:uuid/uuid.dart';

/// The VPN provider/backend offered to the user (Windows Settings-like field).
enum VpnProvider {
  windowsBuiltIn('Windows (built-in)'),
  wireguard('WireGuard'),
  openvpn('OpenVPN'),
  ikev2('IKEv2');

  const VpnProvider(this.label);
  final String label;
}

/// The actual tunnel protocol. A protocol is only shown in the UI when its
/// native engine is implemented (see VpnEngineRegistry).
enum VpnType { wireguard, openvpn, ikev2, builtIn, windowsAutomatic, windowsPptp, windowsL2tp, windowsSstp, windowsIkev2 }

/// Credentials/settings consumed by Windows' own RAS VPN client.
class WindowsVpnConfig {
  /// Reference into OS-backed secure storage; the PSK itself is never serialized.
  final String? preSharedKeyRef;
  const WindowsVpnConfig({this.preSharedKeyRef});
  Map<String, dynamic> toJson() => {'preSharedKeyRef': preSharedKeyRef};
  factory WindowsVpnConfig.fromJson(Map<String, dynamic> json) =>
      WindowsVpnConfig(preSharedKeyRef: json['preSharedKeyRef'] as String?);
}

class WireGuardConfig {
  final String privateKey;
  final String publicKey;
  final String endpoint; // host:port
  final String allowedIPs; // comma separated CIDRs
  final String dns;
  final int persistentKeepalive;

  const WireGuardConfig({
    required this.privateKey,
    required this.publicKey,
    required this.endpoint,
    required this.allowedIPs,
    required this.dns,
    this.persistentKeepalive = 25,
  });

  Map<String, dynamic> toJson() => {
        'privateKey': privateKey,
        'publicKey': publicKey,
        'endpoint': endpoint,
        'allowedIPs': allowedIPs,
        'dns': dns,
        'persistentKeepalive': persistentKeepalive,
      };

  factory WireGuardConfig.fromJson(Map<String, dynamic> j) => WireGuardConfig(
        privateKey: j['privateKey'] as String,
        publicKey: j['publicKey'] as String,
        endpoint: j['endpoint'] as String,
        allowedIPs: j['allowedIPs'] as String,
        dns: j['dns'] as String,
        persistentKeepalive: (j['persistentKeepalive'] as num? ?? 25).toInt(),
      );
}

class OpenVpnConfig {
  final String configText; // .ovpn body (without inline secrets if possible)
  final String caCert;
  final String clientCert;
  final String tlsKey;
  final bool authUserPass;

  const OpenVpnConfig({
    required this.configText,
    this.caCert = '',
    this.clientCert = '',
    this.tlsKey = '',
    this.authUserPass = true,
  });

  Map<String, dynamic> toJson() => {
        'configText': configText,
        'caCert': caCert,
        'clientCert': clientCert,
        'tlsKey': tlsKey,
        'authUserPass': authUserPass,
      };

  factory OpenVpnConfig.fromJson(Map<String, dynamic> j) => OpenVpnConfig(
        configText: j['configText'] as String,
        caCert: j['caCert'] as String? ?? '',
        clientCert: j['clientCert'] as String? ?? '',
        tlsKey: j['tlsKey'] as String? ?? '',
        authUserPass: j['authUserPass'] as bool? ?? true,
      );
}

class Ikev2Config {
  final String server;
  final String authType; // 'certificate' | 'eap-mschapv2' | 'psk'
  final String eapIdentity;
  final String psk;

  const Ikev2Config({
    required this.server,
    this.authType = 'eap-mschapv2',
    this.eapIdentity = '',
    this.psk = '',
  });

  Map<String, dynamic> toJson() => {
        'server': server,
        'authType': authType,
        'eapIdentity': eapIdentity,
        'psk': psk,
      };

  factory Ikev2Config.fromJson(Map<String, dynamic> j) => Ikev2Config(
        server: j['server'] as String,
        authType: j['authType'] as String? ?? 'eap-mschapv2',
        eapIdentity: j['eapIdentity'] as String? ?? '',
        psk: j['psk'] as String? ?? '',
      );
}

/// A saved VPN connection profile (Windows Settings-like fields).
class VpnProfile {
  final String id;
  final VpnProvider provider;
  final String name;
  final String server; // server name or address
  final VpnType vpnType;
  final String? username;
  final String? passwordRef; // key into OS secure store; never the raw value
  final WireGuardConfig? wireguard;
  final OpenVpnConfig? openvpn;
  final Ikev2Config? ikev2;
  final WindowsVpnConfig? windowsVpn;
  final bool isDefault;

  const VpnProfile({
    required this.id,
    required this.provider,
    required this.name,
    required this.server,
    required this.vpnType,
    this.username,
    this.passwordRef,
    this.wireguard,
    this.openvpn,
    this.ikev2,
    this.windowsVpn,
    this.isDefault = false,
  });

  VpnProfile copyWith({
    String? name,
    String? server,
    VpnProvider? provider,
    VpnType? vpnType,
    String? username,
    String? passwordRef,
    WireGuardConfig? wireguard,
    OpenVpnConfig? openvpn,
    Ikev2Config? ikev2,
    WindowsVpnConfig? windowsVpn,
    bool? isDefault,
  }) =>
      VpnProfile(
        id: id,
        provider: provider ?? this.provider,
        name: name ?? this.name,
        server: server ?? this.server,
        vpnType: vpnType ?? this.vpnType,
        username: username ?? this.username,
        passwordRef: passwordRef ?? this.passwordRef,
        wireguard: wireguard ?? this.wireguard,
        openvpn: openvpn ?? this.openvpn,
        ikev2: ikev2 ?? this.ikev2,
        windowsVpn: windowsVpn ?? this.windowsVpn,
        isDefault: isDefault ?? this.isDefault,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'provider': provider.name,
        'name': name,
        'server': server,
        'vpnType': vpnType.name,
        'username': username,
        'passwordRef': passwordRef,
        'wireguard': wireguard?.toJson(),
        'openvpn': openvpn?.toJson(),
        'ikev2': ikev2?.toJson(),
        'windowsVpn': windowsVpn?.toJson(),
        'isDefault': isDefault,
      };

  factory VpnProfile.fromJson(Map<String, dynamic> j) => VpnProfile(
        id: j['id'] as String,
        provider: VpnProvider.values.firstWhere(
          (e) => e.name == j['provider'],
          orElse: () => VpnProvider.windowsBuiltIn,
        ),
        name: j['name'] as String,
        server: j['server'] as String,
        vpnType: VpnType.values.firstWhere(
          (e) => e.name == j['vpnType'],
          orElse: () => VpnType.builtIn,
        ),
        username: j['username'] as String?,
        passwordRef: j['passwordRef'] as String?,
        wireguard: (j['wireguard'] as Map<String, dynamic>?) != null
            ? WireGuardConfig.fromJson(j['wireguard'] as Map<String, dynamic>)
            : null,
        openvpn: (j['openvpn'] as Map<String, dynamic>?) != null
            ? OpenVpnConfig.fromJson(j['openvpn'] as Map<String, dynamic>)
            : null,
        ikev2: (j['ikev2'] as Map<String, dynamic>?) != null
            ? Ikev2Config.fromJson(j['ikev2'] as Map<String, dynamic>)
            : null,
        windowsVpn: (j['windowsVpn'] as Map<String, dynamic>?) != null
            ? WindowsVpnConfig.fromJson(j['windowsVpn'] as Map<String, dynamic>)
            : null,
        isDefault: j['isDefault'] as bool? ?? false,
      );

  static VpnProfile create({
    required VpnProvider provider,
    required String name,
    required String server,
    required VpnType vpnType,
    String? username,
  }) =>
      VpnProfile(
        id: const Uuid().v4(),
        provider: provider,
        name: name,
        server: server,
        vpnType: vpnType,
        username: username,
      );
}
