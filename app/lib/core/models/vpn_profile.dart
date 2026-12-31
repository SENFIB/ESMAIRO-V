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

/// The actual tunnel protocol.
///
/// Profile configuration and connection-engine support are deliberately
/// separate. A profile may be editable even when its native engine is blocked.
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

  VpnProvider get provider => switch (this) {
        VpnType.wireguard => VpnProvider.wireguard,
        VpnType.openvpn => VpnProvider.openvpn,
        VpnType.ikev2 => VpnProvider.ikev2,
        VpnType.l2tpIpsec => VpnProvider.l2tpIpsec,
        VpnType.sstp => VpnProvider.sstp,
        VpnType.softether => VpnProvider.softether,
        VpnType.v2ray => VpnProvider.v2ray,
        VpnType.builtIn => VpnProvider.windowsBuiltIn,
      };
}

/// Parse both the stable protocol id and the legacy enum name used by older
/// saved profiles. Unknown values are rejected instead of silently becoming a
/// different protocol (which previously could look like a selection reset).
VpnType vpnTypeFromId(String id) {
  for (final type in VpnType.values) {
    if (type.name == id || type.protocolId == id || type.displayName == id) {
      return type;
    }
  }
  if (id == 'l2tpipsec') return VpnType.l2tpIpsec;
  if (id == 'builtin') return VpnType.builtIn;
  throw FormatException('Unknown VPN protocol: $id');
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
        // Configuration and key material are opt-in when exporting. The
        // repository also keeps a secure copy for reopening profiles.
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
  /// Authentication method. The legacy/Android default is EAP-MSCHAPv2;
  /// eap-gtc and eap-md5 are also accepted by the Android request parser.
  /// Windows rejects every non-PSK value before starting a native attempt.
  final String authType;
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

// These values can contain credentials or key material. They are omitted from
// ordinary JSON and are stored by ProfileRepository in SecureStorage instead.
const _secretProtocolSettingKeys = <String>{
  'configText',
  'caCert',
  'clientCert',
  'tlsKey',
  'psk',
  'presharedKey',
  'privateKey',
  'password',
  'userId',
  'token',
  'secret',
};

Map<String, String> _readProtocolSettings(dynamic value) {
  if (value is! Map) return const <String, String>{};
  return value.map<String, String>(
    (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
  );
}

Map<String, dynamic> _writeProtocolSettings(
  Map<String, String> settings,
  bool includeSecrets,
) =>
    <String, dynamic>{
      for (final entry in settings.entries)
        entry.key: includeSecrets || !_secretProtocolSettingKeys.contains(entry.key)
            ? entry.value
            : '',
    };

Map<String, String> _legacyProtocolSettings(
  VpnType type,
  OpenVpnConfig? openvpn,
  Ikev2Config? ikev2,
) {
  switch (type) {
    case VpnType.openvpn:
      if (openvpn == null) return const <String, String>{};
      return <String, String>{
        'configText': openvpn.configText,
        'caCert': openvpn.caCert,
        'clientCert': openvpn.clientCert,
        'tlsKey': openvpn.tlsKey,
        'authUserPass': openvpn.authUserPass.toString(),
      };
    case VpnType.ikev2:
      if (ikev2 == null) return const <String, String>{};
      return <String, String>{
        'server': ikev2.server,
        'authType': ikev2.authType,
        'eapIdentity': ikev2.eapIdentity,
        'psk': ikev2.psk,
      };
    default:
      return const <String, String>{};
  }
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

  /// Protocol-specific values. The repository persists a secure copy and JSON
  /// serialization omits values in [_secretProtocolSettingKeys].
  final Map<String, String> protocolSettings;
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
    this.protocolSettings = const <String, String>{},
    this.isDefault = false,
  });

  /// Includes values from profiles saved by the older typed OpenVPN/IKEv2
  /// model, while keeping the new generic settings representation canonical.
  Map<String, String> get effectiveProtocolSettings {
    if (protocolSettings.isNotEmpty) return protocolSettings;
    return _legacyProtocolSettings(vpnType, openvpn, ikev2);
  }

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
    Map<String, String>? protocolSettings,
    bool? isDefault,
  }) {
    final nextType = vpnType ?? this.vpnType;
    final sameType = nextType == this.vpnType;
    return VpnProfile(
      id: id,
      provider: provider ?? (sameType ? this.provider : nextType.provider),
      name: name ?? this.name,
      server: server ?? this.server,
      vpnType: nextType,
      username: username ?? this.username,
      passwordRef: passwordRef ?? this.passwordRef,
      wireguard: wireguard ?? (sameType ? this.wireguard : null),
      openvpn: openvpn ?? (sameType ? this.openvpn : null),
      ikev2: ikev2 ?? (sameType ? this.ikev2 : null),
      protocolSettings: protocolSettings ??
          (sameType ? this.protocolSettings : const <String, String>{}),
      isDefault: isDefault ?? this.isDefault,
    );
  }

  Map<String, dynamic> toJson({bool includeSecrets = false}) => {
        'id': id,
        'provider': provider.name,
        'name': name,
        'server': server,
        // Use the stable id, while fromJson accepts legacy enum names too.
        'vpnType': vpnType.protocolId,
        'username': username,
        'passwordRef': passwordRef,
        'wireguard': wireguard?.toJson(includeSecrets: includeSecrets),
        'openvpn': openvpn?.toJson(includeSecrets: includeSecrets),
        'ikev2': ikev2?.toJson(includeSecrets: includeSecrets),
        'protocolSettings': _writeProtocolSettings(
          effectiveProtocolSettings,
          includeSecrets,
        ),
        'isDefault': isDefault,
      };

  factory VpnProfile.fromJson(Map<String, dynamic> j) {
    final type = vpnTypeFromId(j['vpnType']?.toString() ?? '');
    final openvpnJson = j['openvpn'] as Map<String, dynamic>?;
    final ikev2Json = j['ikev2'] as Map<String, dynamic>?;
    final openvpn = openvpnJson == null
        ? null
        : OpenVpnConfig.fromJson(openvpnJson);
    final ikev2 = ikev2Json == null ? null : Ikev2Config.fromJson(ikev2Json);
    final storedSettings = _readProtocolSettings(j['protocolSettings']);
    final settings = storedSettings.isEmpty
        ? _legacyProtocolSettings(type, openvpn, ikev2)
        : storedSettings;
    return VpnProfile(
      id: j['id'] as String,
      // Provider is derived from the actual protocol, not independently trusted
      // from an editable JSON field.
      provider: type.provider,
      name: j['name'] as String,
      server: j['server'] as String,
      vpnType: type,
      username: j['username'] as String?,
      passwordRef: j['passwordRef'] as String?,
      wireguard: (j['wireguard'] as Map<String, dynamic>?) != null
          ? WireGuardConfig.fromJson(j['wireguard'] as Map<String, dynamic>)
          : null,
      openvpn: openvpn,
      ikev2: ikev2,
      protocolSettings: settings,
      isDefault: j['isDefault'] as bool? ?? false,
    );
  }

  static VpnProfile create({
    required VpnProvider provider,
    required String name,
    required String server,
    required VpnType vpnType,
    String? username,
    Map<String, String>? protocolSettings,
  }) =>
      VpnProfile(
        id: const Uuid().v4(),
        provider: provider,
        name: name,
        server: server,
        vpnType: vpnType,
        username: username,
        protocolSettings: protocolSettings ?? const <String, String>{},
      );
}
