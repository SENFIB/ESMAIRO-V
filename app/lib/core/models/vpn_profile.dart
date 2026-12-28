import 'package:uuid/uuid.dart';

/// The origin of a profile. VPN Gate profiles retain this identity when renamed,
/// duplicated, exported, or synchronized.
enum ProfileKind { manual, vpnGate }

/// Concrete protocols. There is intentionally no generic "built-in" protocol:
/// native backends are selected per protocol and per platform.
enum VpnType {
  l2tpIpsec,
  ikev2,
  sstp,
  openvpn,
  wireguard,
  softEther,
  pptp,
  legacyUnknown,
}

extension VpnTypeX on VpnType {
  String get label => switch (this) {
        VpnType.l2tpIpsec => 'L2TP/IPsec',
        VpnType.ikev2 => 'IKEv2/IPsec',
        VpnType.sstp => 'SSTP',
        VpnType.openvpn => 'OpenVPN',
        VpnType.wireguard => 'WireGuard',
        VpnType.softEther => 'SoftEther VPN',
        VpnType.pptp => 'PPTP (insecure)',
        VpnType.legacyUnknown => 'Legacy profile — select a protocol',
      };
}

/// Non-secret WireGuard settings. The private key is stored only in the OS
/// secure store and is supplied to a native backend for the duration of connect.
class WireGuardConfig {
  final String addresses;
  final String publicKey;
  final String endpoint;
  final String allowedIPs;
  final String dns;
  final int persistentKeepalive;

  const WireGuardConfig({
    required this.addresses,
    required this.publicKey,
    required this.endpoint,
    required this.allowedIPs,
    required this.dns,
    this.persistentKeepalive = 25,
  });

  Map<String, dynamic> toJson() => {
        'addresses': addresses,
        'publicKey': publicKey,
        'endpoint': endpoint,
        'allowedIPs': allowedIPs,
        'dns': dns,
        'persistentKeepalive': persistentKeepalive,
      };

  factory WireGuardConfig.fromJson(Map<String, dynamic> json) => WireGuardConfig(
        addresses: json['addresses'] as String? ?? '',
        publicKey: json['publicKey'] as String? ?? '',
        endpoint: json['endpoint'] as String? ?? '',
        allowedIPs: json['allowedIPs'] as String? ?? '',
        dns: json['dns'] as String? ?? '',
        persistentKeepalive:
            (json['persistentKeepalive'] as num? ?? 25).toInt(),
      );
}

/// Non-secret OpenVPN settings. Sensitive inline blocks are extracted into the
/// OS secure store before this model is persisted. The boolean markers let
/// validation fail closed if a required secure-store value is unavailable.
class OpenVpnConfig {
  final String configText;
  final bool authUserPass;
  final bool hasPrivateKey;
  final bool hasTlsAuthKey;
  final bool hasTlsCryptKey;
  final bool hasPkcs12;

  const OpenVpnConfig({
    required this.configText,
    this.authUserPass = false,
    this.hasPrivateKey = false,
    this.hasTlsAuthKey = false,
    this.hasTlsCryptKey = false,
    this.hasPkcs12 = false,
  });

  Map<String, dynamic> toJson() => {
        'configText': configText,
        'authUserPass': authUserPass,
        'hasPrivateKey': hasPrivateKey,
        'hasTlsAuthKey': hasTlsAuthKey,
        'hasTlsCryptKey': hasTlsCryptKey,
        'hasPkcs12': hasPkcs12,
      };

  factory OpenVpnConfig.fromJson(Map<String, dynamic> json) => OpenVpnConfig(
        configText: json['configText'] as String? ?? '',
        authUserPass: json['authUserPass'] as bool? ?? false,
        hasPrivateKey: json['hasPrivateKey'] as bool? ?? false,
        hasTlsAuthKey: json['hasTlsAuthKey'] as bool? ?? false,
        hasTlsCryptKey: json['hasTlsCryptKey'] as bool? ?? false,
        hasPkcs12: json['hasPkcs12'] as bool? ?? false,
      );
}

/// Non-secret IKEv2 settings. Passwords and PSKs are secure-store values.
class Ikev2Config {
  final String identity;
  final String authType; // eap-mschapv2 | psk | certificate

  const Ikev2Config({
    this.identity = '',
    this.authType = 'eap-mschapv2',
  });

  Map<String, dynamic> toJson() => {
        'identity': identity,
        'authType': authType,
      };

  factory Ikev2Config.fromJson(Map<String, dynamic> json) => Ikev2Config(
        identity:
            json['identity'] as String? ?? json['eapIdentity'] as String? ?? '',
        authType: json['authType'] as String? ?? 'eap-mschapv2',
      );
}

class L2tpConfig {
  /// Whether this is the documented VPN Gate L2TP profile (PSK/username/password
  /// defaults of "vpn" apply only when this is true).
  final bool vpnGateDefaults;

  const L2tpConfig({this.vpnGateDefaults = false});

  Map<String, dynamic> toJson() => {'vpnGateDefaults': vpnGateDefaults};

  factory L2tpConfig.fromJson(Map<String, dynamic> json) => L2tpConfig(
        vpnGateDefaults: json['vpnGateDefaults'] as bool? ?? false,
      );
}

class VpnGateMetadata {
  final String? countryCode;
  final String? countryName;
  final String? publishedIp;
  final List<VpnType> publishedFormats;
  final bool favorite;
  final DateTime? lastSuccessfulConnection;

  const VpnGateMetadata({
    this.countryCode,
    this.countryName,
    this.publishedIp,
    this.publishedFormats = const [],
    this.favorite = false,
    this.lastSuccessfulConnection,
  });

  VpnGateMetadata copyWith({
    bool? favorite,
    DateTime? lastSuccessfulConnection,
  }) =>
      VpnGateMetadata(
        countryCode: countryCode,
        countryName: countryName,
        publishedIp: publishedIp,
        publishedFormats: publishedFormats,
        favorite: favorite ?? this.favorite,
        lastSuccessfulConnection:
            lastSuccessfulConnection ?? this.lastSuccessfulConnection,
      );

  Map<String, dynamic> toJson() => {
        'countryCode': countryCode,
        'countryName': countryName,
        'publishedIp': publishedIp,
        'publishedFormats': publishedFormats.map((e) => e.name).toList(),
        'favorite': favorite,
        'lastSuccessfulConnection': lastSuccessfulConnection?.toIso8601String(),
      };

  factory VpnGateMetadata.fromJson(Map<String, dynamic> json) =>
      VpnGateMetadata(
        countryCode: json['countryCode'] as String?,
        countryName: json['countryName'] as String?,
        publishedIp: json['publishedIp'] as String?,
        publishedFormats: (json['publishedFormats'] as List<dynamic>? ?? const [])
            .map((value) => VpnType.values.where(
                  (type) => type.name == value,
                ))
            .where((matches) => matches.isNotEmpty)
            .map((matches) => matches.first)
            .toList(),
        favorite: json['favorite'] as bool? ?? false,
        lastSuccessfulConnection:
            DateTime.tryParse(json['lastSuccessfulConnection'] as String? ?? ''),
      );
}

/// Persisted profile metadata. No password, PSK, private key, or private client
/// certificate is serialized by this model.
class VpnProfile {
  final String id;
  final ProfileKind kind;
  final String name;
  final String server;
  final int? port;
  final VpnType vpnType;
  final String? username;
  final WireGuardConfig? wireguard;
  final OpenVpnConfig? openvpn;
  final Ikev2Config? ikev2;
  final L2tpConfig? l2tp;
  final VpnGateMetadata? vpnGate;
  final bool isDefault;

  const VpnProfile({
    required this.id,
    required this.kind,
    required this.name,
    required this.server,
    required this.vpnType,
    this.port,
    this.username,
    this.wireguard,
    this.openvpn,
    this.ikev2,
    this.l2tp,
    this.vpnGate,
    this.isDefault = false,
  });

  VpnProfile copyWith({
    ProfileKind? kind,
    String? name,
    String? server,
    int? port,
    bool clearPort = false,
    VpnType? vpnType,
    String? username,
    bool clearUsername = false,
    WireGuardConfig? wireguard,
    bool clearWireguard = false,
    OpenVpnConfig? openvpn,
    bool clearOpenvpn = false,
    Ikev2Config? ikev2,
    bool clearIkev2 = false,
    L2tpConfig? l2tp,
    bool clearL2tp = false,
    VpnGateMetadata? vpnGate,
    bool? isDefault,
  }) =>
      VpnProfile(
        id: id,
        kind: kind ?? this.kind,
        name: name ?? this.name,
        server: server ?? this.server,
        port: clearPort ? null : port ?? this.port,
        vpnType: vpnType ?? this.vpnType,
        username: clearUsername ? null : username ?? this.username,
        wireguard: clearWireguard ? null : wireguard ?? this.wireguard,
        openvpn: clearOpenvpn ? null : openvpn ?? this.openvpn,
        ikev2: clearIkev2 ? null : ikev2 ?? this.ikev2,
        l2tp: clearL2tp ? null : l2tp ?? this.l2tp,
        vpnGate: vpnGate ?? this.vpnGate,
        isDefault: isDefault ?? this.isDefault,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'name': name,
        'server': server,
        'port': port,
        'vpnType': vpnType.name,
        'username': username,
        'wireguard': wireguard?.toJson(),
        'openvpn': openvpn?.toJson(),
        'ikev2': ikev2?.toJson(),
        'l2tp': l2tp?.toJson(),
        'vpnGate': vpnGate?.toJson(),
        'isDefault': isDefault,
      };

  factory VpnProfile.fromJson(Map<String, dynamic> json) {
    // v0.1 used "builtIn" without identifying the actual protocol. Preserve it
    // as an explicit unavailable migration state; never silently substitute a
    // different protocol.
    final rawType = json['vpnType'] as String? ?? 'legacyUnknown';
    final type = VpnType.values.firstWhere(
      (candidate) => candidate.name == rawType,
      orElse: () => VpnType.legacyUnknown,
    );
    final rawKind = json['kind'] as String?;
    return VpnProfile(
      id: json['id'] as String,
      kind: ProfileKind.values.firstWhere(
        (candidate) => candidate.name == rawKind,
        orElse: () => ProfileKind.manual,
      ),
      name: json['name'] as String,
      server: json['server'] as String,
      port: (json['port'] as num?)?.toInt(),
      vpnType: type,
      username: json['username'] as String?,
      wireguard: json['wireguard'] is Map
          ? WireGuardConfig.fromJson(
              Map<String, dynamic>.from(json['wireguard'] as Map),
            )
          : null,
      openvpn: json['openvpn'] is Map
          ? OpenVpnConfig.fromJson(
              Map<String, dynamic>.from(json['openvpn'] as Map),
            )
          : null,
      ikev2: json['ikev2'] is Map
          ? Ikev2Config.fromJson(
              Map<String, dynamic>.from(json['ikev2'] as Map),
            )
          : null,
      l2tp: json['l2tp'] is Map
          ? L2tpConfig.fromJson(
              Map<String, dynamic>.from(json['l2tp'] as Map),
            )
          : null,
      vpnGate: json['vpnGate'] is Map
          ? VpnGateMetadata.fromJson(
              Map<String, dynamic>.from(json['vpnGate'] as Map),
            )
          : null,
      isDefault: json['isDefault'] as bool? ?? false,
    );
  }

  static VpnProfile create({
    required String name,
    required String server,
    required VpnType vpnType,
    ProfileKind kind = ProfileKind.manual,
    int? port,
    String? username,
    WireGuardConfig? wireguard,
    OpenVpnConfig? openvpn,
    Ikev2Config? ikev2,
    L2tpConfig? l2tp,
    VpnGateMetadata? vpnGate,
  }) =>
      VpnProfile(
        id: const Uuid().v4(),
        kind: kind,
        name: name,
        server: server,
        port: port,
        vpnType: vpnType,
        username: username,
        wireguard: wireguard,
        openvpn: openvpn,
        ikev2: ikev2,
        l2tp: l2tp,
        vpnGate: vpnGate,
      );
}
