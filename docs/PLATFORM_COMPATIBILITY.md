# Platform Compatibility

This matrix describes code that is present in the repository. “Integrated” is not a connectivity-test result.

## Operating systems

| Capability | Windows 10/11 x64 | Android 8–10 (API 26–29) | Android 11+ (API 30+) |
|---|---|---|---|
| Flutter UI/profile storage | expected; build pending CI | expected; build pending CI | expected; build pending CI |
| Native VPN transport | Windows RAS for selected protocols | none integrated | Android platform IKEv2 |
| Full tunnel | RAS: L2TP/IKEv2/SSTP | unavailable | IKEv2 only |
| Per-app routing | unavailable; WFP redirect/callout required | unavailable | unavailable with `PlatformVpnProfile`; requires `VpnService` transport |
| Domain routing | unavailable | unavailable | unavailable |
| IP/CIDR policy routing | unavailable | unavailable | unavailable |
| Custom DNS | rejected by current backend | unavailable | rejected by current backend; gateway DNS only |
| Kill switch | unavailable/rejected | unavailable | app cannot programmatically enforce Always-on lockdown; rejected |
| Secure secrets | `flutter_secure_storage` Windows backend; build test pending | Android secure backend; build test pending | Android secure backend; build test pending |

## Protocol registry

| Protocol | Windows backend/status | Android backend/status | Authentication currently modeled | Limitations |
|---|---|---|---|---|
| L2TP/IPsec | Windows RAS, integrated source | unavailable | username/password + PSK | Windows full tunnel only; device test pending |
| IKEv2/IPsec | Windows RAS, integrated source | `VpnManager` + `Ikev2VpnProfile`, API 30+ | EAP username/password; Android PSK; certificate model pending | full tunnel only; Windows PSK is rejected |
| SSTP | Windows RAS, integrated source | unavailable | username/password | Windows full tunnel only |
| OpenVPN | no transport | no transport | public `.ovpn` config and credential reference | VPN Gate profiles can be saved but connect is rejected |
| WireGuard | no WireGuardNT backend | no WireGuard tunnel library | public peer config + secure private-key reference | connect is rejected |
| SoftEther VPN | no client integration | no maintained embedded client integrated | metadata only | connect is rejected |
| PPTP | disabled | disabled | none | obsolete security design |

## VPN Gate

- Official discovery endpoint: `https://www.vpngate.net/api/iphone/` at application runtime.
- The parser displays only data returned by that endpoint. Published ping is shown as published latency, not as a fresh measurement.
- OpenVPN is listed only when a valid Base64 configuration exists in the row.
- SoftEther is listed because the official API enumerates SoftEther VPN Gate relay servers; no embedded SoftEther transport is currently available.
- OpenVPN profiles containing the official `auth-user-pass` directive receive username/password `vpn` in secure storage. Manual L2TP can apply `vpn` / `vpn` and PSK `vpn` only when the user explicitly marks the address as a documented standard VPN Gate server.
- On Windows, such an L2TP profile can use the RAS backend. On Android it is rejected because no L2TP transport is integrated.

## Domain-routing limitations

No current native backend advertises domain routing. A future implementation must combine a controlled DNS resolver with per-flow classification and conservative fallbacks. Shared CDN addresses, encrypted DNS, ECH, QUIC, and applications with private resolvers prevent a general promise of perfect hostname attribution. ESMAIRO V must never route all tenants of a shared IP merely to satisfy one domain rule.

## Build versus runtime

A successful Flutter analysis does not prove Kotlin or C++ compiles. A successful APK/EXE build does not prove authentication, routes, DNS, leak protection, recovery, or cleanup. Those results are reported separately in `TEST_REPORT.md`.
