> **Status correction:** This is historical design material, not a description of a working VPN. No protocol transport, kill switch, or DNS leak protection is implemented or verified. Connection attempts are disabled; see README.md and TEST_REPORT.md.

# ESMAIRO-V — Technical Architecture

This document is the **technical design** referenced by the project brief. It is the source
of truth for the folder layout, the engine contract, and how Split Tunneling actually works
at the code level.

---

## 1. Layering (Clean Architecture)

```
┌─────────────────────────────────────────────────────────────┐
│  Presentation (Flutter widgets / pages / state)             │  app/lib/features
├─────────────────────────────────────────────────────────────┤
│  Application / Use-cases (controllers, providers)           │  app/lib/app, data/repositories
├─────────────────────────────────────────────────────────────┤
│  Domain (pure models + engine contract + rule engine)       │  app/lib/core
├─────────────────────────────────────────────────────────────┤
│  Platform bridge (MethodChannel)                            │  app/lib/data/platform
└─────────────────────────────────────────────────────────────┘
        │  invokes (native)
        ▼
┌───────────────────────────┐   ┌──────────────────────────────┐
│  Android engine (Kotlin)  │   │  Windows engine (C++/WinRT)   │
│  VpnService + WFP-equivalent│  │  Wintun tunnel + WFP filtering │
└───────────────────────────┘   └──────────────────────────────┘
```

Dependency rule: outer layers depend on inner layers, never the reverse. The UI never touches
`socket`/`VpnService`/`WFP` directly.

---

## 2. Core domain model

### 2.1 Connection profile (`VpnProfile`)
Fields: `id`, `provider`, `name`, `server`, `vpnType` (wireguard/openvpn/ikev2/builtIn),
`username`, `passwordRef` (secure store key, not the value), and a `protocolConfig` union:
- `WireGuardConfig`: privateKey, publicKey, endpoint, allowedIPs, dns, persistentKeepalive.
- `OpenVpnConfig`: configText, caCert, clientCert, tlsKey, authUserPass.
- `Ikev2Config`: server, authType, eapIdentity, psk.

### 2.2 Split tunneling mode
```dart
enum TunnelMode { full, split, bypass }
```
- **full**: all traffic → tunnel (allowedIPs = 0.0.0.0/0, ::/0).
- **split**: only selected apps/domains/IPs → tunnel; rest direct.
- **bypass**: all traffic → tunnel, except selected apps/domains/IPs → direct.

### 2.3 Rule (`SplitRule`)
```dart
class SplitRule {
  final RuleType type;      // app | domain | ipRange
  final String target;      // package name / domain / cidr
  final RouteChoice route;  // vpn | direct
  final int priority;       // higher = evaluated first
  final bool enabled;
}
```

---

## 3. SplitTunnelEngine (pure Dart, the heart of the project)

`SplitTunnelEngine.resolve(mode, rules, context)` returns the final routing decision for a
given flow (`appId` / `domain` / `ip`). Algorithm:

1. Sort enabled rules by `priority` descending.
2. Walk rules; the **first matching rule wins** (predictable, documented).
3. If no rule matches:
   - `full` → vpn
   - `split` → direct
   - `bypass` → vpn
4. Domain matching supports subdomains (`video.google.com` matches `google.com`) and exact host.
5. IP/CIDR matching uses proper CIDR containment (IPv4 + IPv6, range expansion).
6. App matching uses the platform-reported `appId` (package name on Android, exe path on Windows).

This logic is **real and deterministic**, with no reliance on a live tunnel, so it is fully
unit-testable. A runnable Python mirror lives in `scripts/splittunnel_engine.py`.

> **Reality limits (documented, not hidden):**
> - Domain-based routing without MITM/transparent-proxy cannot be 100% accurate when a domain
>   resolves to a shared CDN / anycast IP, uses QUIC/DoH, or is fronted. The engine therefore
>   treats domain rules as **DNS-assisted hints** and always falls back to IP rules; the
>   transport layer warns when a domain cannot be uniquely resolved.
> - Per-app traffic attribution on Windows requires WFP callout drivers (administrator); on
>   Android it relies on `VpnService` allowed/disallowed application lists.

---

## 4. Native engine contracts

### 4.1 Android (`VpnService`)
`EsmairoVpnService : VpnService` builds the tunnel with `VpnService.Builder`:
- `addAddress`, `addRoute`, `addDnsServer`, `setMtu`.
- `addAllowedApplication(pkg)` for Split mode; `addDisallowedApplication(pkg)` for Bypass.
- SplitTunnel mode = allowlist; Bypass mode = disallowlist.
- `natSession`/packet forwarding handled by a Tun2Socks-style forwarder or the chosen backend.
- Kill switch = do **not** call `addRoute` for 0.0.0.0/0 in non-tunnel mode and keep the
  interface up with `protect()` until explicitly torn down.

### 4.2 Windows (Wintun + WFP)
- Tunnel device: **Wintun** (kernel adapter + userspace `wintun.dll` session).
- Per-app / per-IP filtering & kill switch: **Windows Filtering Platform (WFP)** callouts
  (FWPM_LAYER_ALE_AUTH_CONNECT_V4/V6) to permit/block by app-id and remote IP.
- Kill switch implemented as a **block-by-default WFP filter** that only allows the tunnel
  adapter + whitelisted flows, dropped atomically on tunnel loss.
- Leftover route cleanup on disconnect via `DeleteIpForwardEntry` / `netsh` fallback.

---

## 5. Security model
- Secrets stored via `flutter_secure_storage` → Android Keystore / Windows DPAPI.
- `passwordRef` in the profile; the cleartext password never serialised to disk/logs.
- `WireGuardConfig.privateKey` is masked in logs (logged as `••••`).
- Server config validated (endpoint parse, allowedIPs CIDR check) before connect.
- On disconnect, engine guarantees no leaked routes/packet paths remain.

---

## 6. Extensibility
Add a new protocol by implementing `ProtocolEngine` (connect/disconnect/status) and registering
it in `VpnEngineRegistry`. UI auto-discovers available protocols, so an unimplemented protocol
is simply not shown — exactly as the brief requires.
