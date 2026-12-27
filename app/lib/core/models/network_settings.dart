enum DnsMode { automatic, custom, throughVpn }

enum KillSwitchMode { disabled, onUnexpectedDisconnect, strict }

class NetworkSettings {
  final DnsMode dnsMode;
  final List<String> customDns;
  final bool dnsLeakProtection;
  final KillSwitchMode killSwitchMode;
  final bool autoReconnect;
  final bool autoConnectOnLaunch;
  final int mtu;
  final bool ipv4;
  final bool ipv6;
  final bool blockOnNetworkChange;

  const NetworkSettings({
    this.dnsMode = DnsMode.automatic,
    this.customDns = const [],
    this.dnsLeakProtection = false,
    this.killSwitchMode = KillSwitchMode.disabled,
    this.autoReconnect = true,
    this.autoConnectOnLaunch = false,
    this.mtu = 1400,
    this.ipv4 = true,
    this.ipv6 = true,
    this.blockOnNetworkChange = true,
  });

  NetworkSettings copyWith({
    DnsMode? dnsMode,
    List<String>? customDns,
    bool? dnsLeakProtection,
    KillSwitchMode? killSwitchMode,
    bool? autoReconnect,
    bool? autoConnectOnLaunch,
    int? mtu,
    bool? ipv4,
    bool? ipv6,
    bool? blockOnNetworkChange,
  }) =>
      NetworkSettings(
        dnsMode: dnsMode ?? this.dnsMode,
        customDns: customDns ?? this.customDns,
        dnsLeakProtection: dnsLeakProtection ?? this.dnsLeakProtection,
        killSwitchMode: killSwitchMode ?? this.killSwitchMode,
        autoReconnect: autoReconnect ?? this.autoReconnect,
        autoConnectOnLaunch: autoConnectOnLaunch ?? this.autoConnectOnLaunch,
        mtu: mtu ?? this.mtu,
        ipv4: ipv4 ?? this.ipv4,
        ipv6: ipv6 ?? this.ipv6,
        blockOnNetworkChange:
            blockOnNetworkChange ?? this.blockOnNetworkChange,
      );

  Map<String, dynamic> toJson() => {
        'dnsMode': dnsMode.name,
        'customDns': customDns,
        'dnsLeakProtection': dnsLeakProtection,
        'killSwitchMode': killSwitchMode.name,
        'autoReconnect': autoReconnect,
        'autoConnectOnLaunch': autoConnectOnLaunch,
        'mtu': mtu,
        'ipv4': ipv4,
        'ipv6': ipv6,
        'blockOnNetworkChange': blockOnNetworkChange,
      };

  factory NetworkSettings.fromJson(Map<String, dynamic> json) {
    final legacyKillSwitch = json['killSwitch'] as bool?;
    return NetworkSettings(
      dnsMode: DnsMode.values.firstWhere(
        (value) => value.name == json['dnsMode'],
        orElse: () => (json['customDns'] as List<dynamic>? ?? const []).isEmpty
            ? DnsMode.automatic
            : DnsMode.custom,
      ),
      customDns: (json['customDns'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
      dnsLeakProtection: json['dnsLeakProtection'] as bool? ?? false,
      killSwitchMode: KillSwitchMode.values.firstWhere(
        (value) => value.name == json['killSwitchMode'],
        orElse: () => legacyKillSwitch == true
            ? KillSwitchMode.onUnexpectedDisconnect
            : KillSwitchMode.disabled,
      ),
      autoReconnect: json['autoReconnect'] as bool? ?? true,
      autoConnectOnLaunch: json['autoConnectOnLaunch'] as bool? ?? false,
      mtu: (json['mtu'] as num? ?? 1400).toInt().clamp(576, 1500).toInt(),
      ipv4: json['ipv4'] as bool? ?? true,
      ipv6: json['ipv6'] as bool? ?? true,
      blockOnNetworkChange: json['blockOnNetworkChange'] as bool? ?? true,
    );
  }
}
