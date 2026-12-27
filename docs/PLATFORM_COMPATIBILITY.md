# Platform Compatibility

This matrix separates source, build, test, and device evidence. `BUILD VERIFIED` is not a connectivity-test result.

## Operating systems

| Capability | Windows 10/11 x64 | Android 8–10 (API 26–29) | Android 11+ (API 30+) |
|---|---|---|---|
| Flutter UI/profile storage | `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED` | `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED` | `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED` |
| Native VPN transport | RAS for selected protocols: `IMPLEMENTED`, `BUILD VERIFIED` | WireGuard GoBackend: `IMPLEMENTED`, `BUILD VERIFIED` | WireGuard and platform IKEv2: `IMPLEMENTED`, `BUILD VERIFIED` |
| Full/split/bypass tunnel modes | L2TP/IKEv2/SSTP: full plus domain/IP route-table split/bypass `IMPLEMENTED`, `BUILD VERIFIED` | WireGuard: full plus per-app or static-IP split/bypass `IMPLEMENTED`, `BUILD VERIFIED` | WireGuard: full plus per-app or static-IP split/bypass; IKEv2: full only |
| Profile/lifecycle coordination | RAS strategy, credentials, reconnect, cleanup, restart recovery: `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED` | WireGuard underlay-loss/backend restart: `IMPLEMENTED`, `BUILD VERIFIED`; retry policy `TEST VERIFIED` | WireGuard underlay-loss/backend restart and platform IKEv2 reconnect: `IMPLEMENTED`, `BUILD VERIFIED`; pure retry/capability policy `TEST VERIFIED` |
| Per-app routing | `NOT IMPLEMENTED`; WFP redirect/callout required | WireGuard app allow/exclude: `IMPLEMENTED`; IKEv2 unavailable | WireGuard app allow/exclude: `IMPLEMENTED`; IKEv2 unavailable |
| Domain routing | connect-time A/AAAA route snapshot: `IMPLEMENTED`, `BUILD VERIFIED`, host logic `TEST VERIFIED`; device evidence `BLOCKED` | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` |
| IP/CIDR/range policy routing | native IPv4/IPv6 IP Helper routes: `IMPLEMENTED`, `BUILD VERIFIED`, host logic `TEST VERIFIED`; device evidence `BLOCKED` | WireGuard `AllowedIPs` intersection/subtraction: `IMPLEMENTED`, `BUILD VERIFIED`, policy `TEST VERIFIED`; device evidence `BLOCKED` | WireGuard: same; platform IKEv2: `NOT IMPLEMENTED` |
| Custom DNS | `NOT IMPLEMENTED`; rejected by current backend | WireGuard: `IMPLEMENTED`; leak protection not audited | WireGuard: `IMPLEMENTED`; IKEv2: gateway DNS only |
| Kill switch | `NOT IMPLEMENTED`; rejected | `NOT IMPLEMENTED` | `NOT IMPLEMENTED`; app cannot programmatically enforce Always-on lockdown |
| Secure secrets | `IMPLEMENTED`, `BUILD VERIFIED`; device behavior `BLOCKED` | `IMPLEMENTED`, `BUILD VERIFIED`; device behavior `BLOCKED` | `IMPLEMENTED`, `BUILD VERIFIED`; device behavior `BLOCKED` |

## Protocol registry

| Protocol | Windows backend/status | Android backend/status | Authentication currently modeled | Limitations |
|---|---|---|---|---|
| L2TP/IPsec | RAS: `IMPLEMENTED`, `BUILD VERIFIED` | `NOT IMPLEMENTED` | username/password + PSK | Windows full/split/bypass domain/IP routes; device validation `BLOCKED` |
| IKEv2/IPsec | RAS: `IMPLEMENTED`, `BUILD VERIFIED` | `VpnManager` API 30+: `IMPLEMENTED`, `BUILD VERIFIED` | EAP username/password; Android PSK; certificate model pending | Windows full/split/bypass domain/IP routes; Android full only; Windows PSK rejected; device validation `BLOCKED` |
| SSTP | RAS: `IMPLEMENTED`, `BUILD VERIFIED` | `NOT IMPLEMENTED` | username/password | Windows full/split/bypass domain/IP routes; device validation `BLOCKED` |
| OpenVPN | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | public `.ovpn` config and credential reference | VPN Gate profiles can be saved but connect is rejected |
| WireGuard | `NOT IMPLEMENTED` | official Android tunnel GoBackend on API 26+: `IMPLEMENTED`, `BUILD VERIFIED` | interface addresses + public peer config + secure private-key reference | app + static dual-stack IP policy; domain/mixed split selectors rejected; Android device evidence blocked; Windows rejected |
| SoftEther VPN | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | metadata only | connect is rejected |
| PPTP | `NOT IMPLEMENTED` by policy | `NOT IMPLEMENTED` by policy | none | obsolete security design |

## VPN Gate

- Official discovery endpoint: `https://www.vpngate.net/api/iphone/` at application runtime.
- The parser displays only data returned by that endpoint. Published ping is shown as published latency, not as a fresh measurement.
- OpenVPN is listed only when a valid Base64 configuration exists in the row.
- SoftEther is listed because the official API enumerates SoftEther VPN Gate relay servers; no embedded SoftEther transport is currently available.
- OpenVPN profiles containing the official `auth-user-pass` directive receive username/password `vpn` in secure storage. Manual L2TP can apply `vpn` / `vpn` and PSK `vpn` only when the user explicitly marks the address as a documented standard VPN Gate server.
- On Windows, such an L2TP profile can use the RAS backend. On Android it is rejected because no L2TP transport is integrated.

## Domain-routing limitations

Windows RAS advertises a bounded connect-time domain-routing mode: it resolves A/AAAA records before dial and installs host routes for that snapshot. It does not monitor TTL/cache changes or classify later flows by hostname. Shared CDN addresses, encrypted DNS, ECH, QUIC, and applications with private resolvers prevent a general promise of perfect hostname attribution; current semantics necessarily route the resolved shared address and are documented rather than presented as tenant-level attribution. Opposite overlapping VPN/direct prefixes fail closed.

## Build versus runtime

A successful Flutter analysis does not prove Kotlin or C++ compiles. A successful APK/EXE build does not prove authentication, routes, DNS, or leak protection. Injected RAS lifecycle tests and Android JVM policy tests verify deterministic host logic but do not call a real VPN endpoint. Device results are reported separately in `docs/TEST_REPORT.md`.
