import 'package:uuid/uuid.dart';

/// The VPN provider/backend offered to the user (Windows Settings-like field).
enum VpnProvider {
  windowsBuiltIn('Windows (built-in)'),
  wireguard('WireGuard'),
  openvpn('OpenVPN'),
  ikev2('IKEv2'),
  l2tpIpsec('L2TP/IPsec'),
  sstp('SSTP'),
  softether('SoftEther'),
  v2ray('V2Ray');

  const VpnProvider(this.label);
  final String label;
}

/// The actual tunnel protocol. Unsupported values remain in the audit model so
/// saved/imported profiles can be shown honestly; they are not connectable.
enum VpnType {
  wireguard,
  openvpn,
  ikev2,
  l2tpIpsec,
  sstp,
  softether,
  v2ray,
  builtIn,
}

extension VpnTypeProfileX on VpnType {
  /// Stable JSON/history identifier. Do not derive this from DisplayLanguage.
  String get protocolId => switch (this) {
        VpnType.wireguard => 'wireguard',
        VpnType.openvpn => 'openvpn',
        VpnType.ikev2 => 'ikev2',
        VpnType.l2tpIpsec => 'l2tp-ipsec',
        VpnType.sstp => 'sstp',
        VpnType.softether => 'softether',
        VpnType.v2ray => 'v2ray',
        VpnType.builtIn => 'built-in',
      };

  String get displayName => switch (this) {
        VpnType.wireguard => 'WireGuard',
        VpnType.openvpn => 'OpenVPN',
        VpnType.ikev2 => 'IKEv2',
        VpnType.l2tpIpsec => 'L2TP/IPsec',
        VpnType.sstp => 'SSTP',
        VpnType.softether => 'SoftEther',
        VpnType.v2ray => 'V2Ray',
        VpnType.builtIn => 'Built-in',
      };
}

class WireGuardConfig {
  final String privateKey;
  /// Peer public key. The local public key is derived by the WireGuard engine
  /// from [privateKey], so this field must not be confused with that key.
  final String publicKey;
  final String endpoint; // host:port
  final String allowedIPs; // comma separated CIDRs
  final String dns;
  /// Address assigned to the tunnel interface, for example 10.0.0.2/24.
  final String address;
  final String presharedKey;
  final int listenPort;
  final int mtu;
  final int persistentKeepalive;

  const WireGuardConfig({
    required this.privateKey,
    required this.publicKey,
    required this.endpoint,
    required this.allowedIPs,
    required this.dns,
    this.address = '10.0.0.2/24',
    this.presharedKey = '',
    this.listenPort = 0,
    this.mtu = 1420,
    this.persistentKeepalive = 25,
  });

  WireGuardConfig copyWith({
    String? privateKey,
    String? publicKey,
    String? endpoint,
    String? allowedIPs,
    String? dns,
    String? address,
    String? presharedKey,
    int? listenPort,
    int? mtu,
    int? persistentKeepalive,
  }) =>
      WireGuardConfig(
        privateKey: privateKey ?? this.privateKey,
        publicKey: publicKey ?? this.publicKey,
        endpoint: endpoint ?? this.endpoint,
        allowedIPs: allowedIPs ?? this.allowedIPs,
        dns: dns ?? this.dns,
        address: address ?? this.address,
        presharedKey: presharedKey ?? this.presharedKey,
        listenPort: listenPort ?? this.listenPort,
        mtu: mtu ?? this.mtu,
        persistentKeepalive: persistentKeepalive ?? this.persistentKeepalive,
      );

  /// Secrets are opt-in. Normal profile persistence and JSON export must never
  /// serialize private key material; the native connection request opts in and
  /// carries secrets separately in memory.
  Map<String, dynamic> toJson({bool includeSecrets = false}) => {
        'privateKey': includeSecrets ? privateKey : '',
        'publicKey': publicKey,
        'endpoint': endpoint,
        'allowedIPs': allowedIPs,
        'dns': dns,
        'address': address,
        'presharedKey': includeSecrets ? presharedKey : '',
        'listenPort': listenPort,
        'mtu': mtu,
        'persistentKeepalive': persistentKeepalive,
      };

  factory WireGuardConfig.fromJson(Map<String, dynamic> j) => WireGuardConfig(
        privateKey: j['privateKey'] as String? ?? '',
        publicKey: j['publicKey'] as String? ?? '',
        endpoint: j['endpoint'] as String? ?? '',
        allowedIPs: j['allowedIPs'] as String? ?? '',
        dns: j['dns'] as String? ?? '',
        address: j['address'] as String? ?? '10.0.0.2/24',
        presharedKey: j['presharedKey'] as String? ?? '',
        listenPort: (j['listenPort'] as num? ?? 0).toInt(),
        mtu: (j['mtu'] as num? ?? 1420).toInt(),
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

  Map<String, dynamic> toJson({bool includeSecrets = false}) => {
        // OpenVPN is not currently exposed as an engine. Never export inline
        // configuration, certificates or private key material by accident.
        'configText': includeSecrets ? configText : '',
        'caCert': includeSecrets ? caCert : '',
        'clientCert': includeSecrets ? clientCert : '',
        'tlsKey': includeSecrets ? tlsKey : '',
        'authUserPass': authUserPass,
      };

  factory OpenVpnConfig.fromJson(Map<String, dynamic> j) => OpenVpnConfig(
        configText: j['configText'] as String? ?? '',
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

  Map<String, dynamic> toJson({bool includeSecrets = false}) => {
        'server': server,
        'authType': authType,
        'eapIdentity': eapIdentity,
        'psk': includeSecrets ? psk : '',
      };

  factory Ikev2Config.fromJson(Map<String, dynamic> j) => Ikev2Config(
        server: j['server'] as String? ?? '',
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
        isDefault: isDefault ?? this.isDefault,
      );

  Map<String, dynamic> toJson({bool includeSecrets = false}) => {
        'id': id,
        'provider': provider.name,
        'name': name,
        'server': server,
        'vpnType': vpnType.name,
        'username': username,
        'passwordRef': passwordRef,
        'wireguard': wireguard?.toJson(includeSecrets: includeSecrets),
        'openvpn': openvpn?.toJson(includeSecrets: includeSecrets),
        'ikev2': ikev2?.toJson(includeSecrets: includeSecrets),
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
