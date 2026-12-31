/// Advanced network & security settings (persisted, non-secret).
///
/// The defaults are shared with WireGuard and are intentionally not changed per
/// protocol. IKEv2 currently rejects attempts while Kill Switch or DNS leak
/// protection is enabled; the user must explicitly disable those options rather
/// than silently weakening the saved security settings.
class NetworkSettings {
  final List<String> customDns;
  final bool dnsLeakProtection;
  final bool killSwitch;
  final bool autoReconnect;
  final bool autoConnectOnLaunch;
  final int mtu;
  final bool ipv4;
  final bool ipv6;
  final bool blockOnNetworkChange;

  const NetworkSettings({
    this.customDns = const ['1.1.1.1', '9.9.9.9'],
    this.dnsLeakProtection = true,
    this.killSwitch = true,
    this.autoReconnect = true,
    this.autoConnectOnLaunch = false,
    this.mtu = 1420,
    this.ipv4 = true,
    this.ipv6 = true,
    this.blockOnNetworkChange = true,
  });

  NetworkSettings copyWith({
    List<String>? customDns,
    bool? dnsLeakProtection,
    bool? killSwitch,
    bool? autoReconnect,
    bool? autoConnectOnLaunch,
    int? mtu,
    bool? ipv4,
    bool? ipv6,
    bool? blockOnNetworkChange,
  }) =>
      NetworkSettings(
        customDns: customDns ?? this.customDns,
        dnsLeakProtection: dnsLeakProtection ?? this.dnsLeakProtection,
        killSwitch: killSwitch ?? this.killSwitch,
        autoReconnect: autoReconnect ?? this.autoReconnect,
        autoConnectOnLaunch: autoConnectOnLaunch ?? this.autoConnectOnLaunch,
        mtu: mtu ?? this.mtu,
        ipv4: ipv4 ?? this.ipv4,
        ipv6: ipv6 ?? this.ipv6,
        blockOnNetworkChange: blockOnNetworkChange ?? this.blockOnNetworkChange,
      );

  Map<String, dynamic> toJson() => {
        'customDns': customDns,
        'dnsLeakProtection': dnsLeakProtection,
        'killSwitch': killSwitch,
        'autoReconnect': autoReconnect,
        'autoConnectOnLaunch': autoConnectOnLaunch,
        'mtu': mtu,
        'ipv4': ipv4,
        'ipv6': ipv6,
        'blockOnNetworkChange': blockOnNetworkChange,
      };

  factory NetworkSettings.fromJson(Map<String, dynamic> j) => NetworkSettings(
        customDns: (j['customDns'] as List<dynamic>? ?? ['1.1.1.1', '9.9.9.9'])
            .map((e) => e as String)
            .toList(),
        dnsLeakProtection: j['dnsLeakProtection'] as bool? ?? true,
        killSwitch: j['killSwitch'] as bool? ?? true,
        autoReconnect: j['autoReconnect'] as bool? ?? true,
        autoConnectOnLaunch: j['autoConnectOnLaunch'] as bool? ?? false,
        mtu: (j['mtu'] as num? ?? 1420).toInt(),
        ipv4: j['ipv4'] as bool? ?? true,
        ipv6: j['ipv6'] as bool? ?? true,
        blockOnNetworkChange: j['blockOnNetworkChange'] as bool? ?? true,
      );
}
