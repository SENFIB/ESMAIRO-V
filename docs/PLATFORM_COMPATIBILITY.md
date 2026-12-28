# Platform Compatibility

This matrix separates source, build, host-test, and device evidence. `BUILD VERIFIED` is not connectivity evidence.

## Operating systems

| Capability | Windows 10/11 x64 | Android 8–10 (API 26–29) | Android 11+ (API 30+) |
|---|---|---|---|
| Flutter UI/profile storage | `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED` | same | same |
| Native VPN transport | RAS: `IMPLEMENTED`, `BUILD VERIFIED` | WireGuard: `IMPLEMENTED`, `BUILD VERIFIED` | WireGuard + platform IKEv2: `IMPLEMENTED`, `BUILD VERIFIED` |
| Full/split/bypass modes | RAS L2TP/IKEv2/SSTP full + domain/IP split/bypass | WireGuard full + per-app or static-IP split/bypass | WireGuard same; IKEv2 full only |
| Lifecycle/recovery | RAS reconnect, cleanup, route-before-WFP startup recovery: `IMPLEMENTED`, `BUILD VERIFIED`, host/contract `TEST VERIFIED` | WireGuard bounded recovery: `IMPLEMENTED`, `BUILD VERIFIED`, policy `TEST VERIFIED` | WireGuard + IKEv2 recovery: `IMPLEMENTED`, `BUILD VERIFIED`; API 33+ IKEv2 ownership-state policy `TEST VERIFIED` |
| Per-app routing | `NOT IMPLEMENTED`; route tables/WFP permit-block filters cannot redirect applications | WireGuard package allow/exclude `IMPLEMENTED`, `BUILD VERIFIED` | WireGuard only; IKEv2 `NOT IMPLEMENTED` |
| Domain routing | connect-time A/AAAA route snapshot `IMPLEMENTED`, `BUILD VERIFIED`, host `TEST VERIFIED` | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` |
| IP/CIDR/range routing | native dual-stack routes `IMPLEMENTED`, `BUILD VERIFIED`, host `TEST VERIFIED` | WireGuard `AllowedIPs` algebra `IMPLEMENTED`, `BUILD VERIFIED`, policy `TEST VERIFIED` | WireGuard same; IKEv2 `NOT IMPLEMENTED` |
| Custom DNS assignment | `NOT IMPLEMENTED` | WireGuard `IMPLEMENTED` | WireGuard `IMPLEMENTED`; IKEv2 gateway DNS only |
| DNS protection | classic TCP/UDP 53 off-tunnel WFP policy `IMPLEMENTED`, `BUILD VERIFIED`, planner `TEST VERIFIED` | WireGuard in-tunnel DNS requires Android system lockdown: `IMPLEMENTED`, `BUILD VERIFIED`, policy `TEST VERIFIED` | same; IKEv2 uses gateway DNS and system lockdown gate |
| Kill switch | persistent WFP strict/unexpected-disconnect policy `IMPLEMENTED`, `BUILD VERIFIED`, planner/lifecycle `TEST VERIFIED` | Android Always-on + “Block connections without VPN” is required and detected; full tunnel only | same |
| Secure secrets | `IMPLEMENTED`, `BUILD VERIFIED` | `IMPLEMENTED`, `BUILD VERIFIED` | `IMPLEMENTED`, `BUILD VERIFIED` |
| Device evidence | `BLOCKED` | `BLOCKED` | `BLOCKED` |

Windows DNS protection is intentionally described as **classic DNS egress protection**, not a DoH/DoT guarantee. Android protection is system-owned lockdown, not a claim that the app can programmatically enable lockdown.

## Protocol registry

| Protocol | Windows backend/status | Android backend/status | Authentication modeled | Limitations |
|---|---|---|---|---|
| L2TP/IPsec | RAS `IMPLEMENTED`, `BUILD VERIFIED` | `NOT IMPLEMENTED` | username/password + PSK | Windows domain/IP routing; device validation `BLOCKED` |
| IKEv2/IPsec | RAS `IMPLEMENTED`, `BUILD VERIFIED` | `VpnManager` API 30+ `IMPLEMENTED`, `BUILD VERIFIED` | EAP username/password; Android PSK | Android full only; certificate/KeyChain pending; device validation `BLOCKED` |
| SSTP | RAS `IMPLEMENTED`, `BUILD VERIFIED` | `NOT IMPLEMENTED` | username/password | Windows domain/IP routing; device validation `BLOCKED` |
| OpenVPN | external OpenVPN Community process adapter `IMPLEMENTED`, `BUILD VERIFIED`; engine not bundled | external OpenVPN for Android AIDL adapter `IMPLEMENTED`, `BUILD VERIFIED`; engine not bundled | inline `.ovpn` + secure credential references | requires an authorized installed engine and compatible TUN/VPN permission; real auth/traffic/route/recovery `NOT VERIFIED` |
| WireGuard | `NOT IMPLEMENTED` | official GoBackend API 26+ `IMPLEMENTED`, `BUILD VERIFIED` | public peer config + secure private-key reference | app/static dual-stack IP policy; domain/mixed selectors rejected |
| SoftEther VPN | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | metadata only | connect rejected |
| PPTP | `NOT IMPLEMENTED` by policy | `NOT IMPLEMENTED` by policy | none | obsolete security design |

## Protection semantics

### Windows

- Strict mode resolves and permits the outer endpoint before dialing, permits loopback, then blocks remaining IPv4/IPv6 egress until a verified tunnel exists.
- Connected full/bypass policies permit the verified tunnel interface and explicit direct prefixes before the default block. Split mode blocks selected VPN prefixes when they attempt to leave outside the tunnel while leaving unrelated direct traffic available.
- Unexpected-disconnect filters are persistent; explicit disconnect removes owned filters. Recovery/uninstall removes only ESMAIRO V provider, sublayer, filters, routes, and `ESMAIRO-V-` RAS entries.
- DNS protection permits TCP/UDP port 53 only on the verified tunnel interface and blocks classic port-53 egress elsewhere. It does not identify arbitrary DoH, DoT, QUIC, or application-private resolvers.

### Android

- ESMAIRO V does not claim to enable lockdown itself. The user must select the app as Android Always-on VPN and enable “Block connections without VPN.”
- The Dart bridge refreshes native capabilities before every connect; the native channel reads system lockdown state at connect time and fails closed when protection is requested but inactive.
- Protection is accepted only for a full tunnel without direct exceptions. WireGuard additionally requires a default route for each enabled address family; DNS protection requires an in-tunnel DNS server.
- On API 33+, a VPN network is reported connected only after this app's `VpnProfileState` also reports `STATE_CONNECTED`; stale restored ownership is discarded on disconnected/absent state and terminal platform failure is surfaced. API 30–32 relies on the new VPN-network callback because the ownership state API is unavailable.
- Framework callback, profile-state timing, and OEM behavior remain `BLOCKED` pending device validation.

## VPN Gate

- Runtime discovery uses the official `https://www.vpngate.net/api/iphone/` endpoint.
- Published ping is labeled as published metadata, not a fresh measurement.
- OpenVPN is listed only when valid Base64 configuration is present; SoftEther remains metadata because no transport is bundled.
- Contextual `vpn` credentials are placed in secure storage only for documented compatible profiles.
- Windows VPN Gate L2TP can use RAS. OpenVPN profiles can use the external Windows/Android adapters when their engines are installed; Android L2TP and SoftEther connections remain rejected. No Windscribe or other provider authentication bypass is implemented.

## Domain-routing limitations

Windows domain rules resolve A/AAAA records before dial and install routes for that snapshot. They do not monitor TTL changes or classify later flows by hostname. Shared CDNs, encrypted DNS, ECH, QUIC, and private resolvers prevent tenant-level attribution. Opposite overlapping VPN/direct prefixes fail closed.

## Build versus runtime

Successful analysis, APK/EXE/MSI generation, host CTest, and silent hosted MSI install/uninstall do not prove authentication, packet routing, DNS/leak behavior, or restoration on a user device. Device results remain separate in `docs/TEST_REPORT.md`.
