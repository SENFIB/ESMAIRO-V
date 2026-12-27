# ESMAIRO V Architecture

## Trust boundary

```text
Flutter UI/controllers
       |
       | esmairo_v/vpn interface v1
       | profile metadata + ephemeral credentials
       v
Platform capability/validation boundary
       +-- Windows: protocol-specific RAS backend
       +-- Android: VpnManager/Ikev2VpnProfile (API 30+)
```

A method-channel command is only command acceptance. The application becomes connected only after a native state event confirms the operating-system tunnel.

## Shared domain

- `VpnProfile` has stable identity, explicit `ProfileKind`, and concrete `VpnType`.
- Profile JSON excludes passwords, PSKs, and WireGuard private keys; protocol/auth changes remove incompatible secret entries.
- `ProfileRepository` serializes mutations, uses an OS file lock plus persisted-metadata reload for cross-process name allocation, enforces unique names, migrates legacy secrets, and owns VPN Gate default-name allocation.
- `ProtocolRegistry` records per-platform backend/build truth. Runtime `getCapabilities` narrows it by OS version.
- `ConnectionStateMachine` validates lifecycle transitions.
- `VpnFailure` carries a stable code, component, message, details, and retryability.
- `SplitTunnelEngine` resolves priority policy only; it is not represented as native packet enforcement.

## Native interface v1

### Methods

- `getCapabilities`
- `connect`
- `disconnect`
- `listApps`
- `getRouteTable`
- `getDnsStatus`

### Event streams

- `esmairo_v/vpn/state` — lifecycle and structured failure data.
- `esmairo_v/vpn/stats` — only tunnel-specific counters; no synthetic values.

Every command except the initial capability query carries `interfaceVersion: 1`.

## Windows

`native/windows/ras_engine.*` creates an ephemeral, stable-name RAS phonebook entry and selects exactly one RAS strategy:

- L2TP/IPsec: `VS_L2tpOnly`
- IKEv2/IPsec: `VS_Ikev2Only`
- SSTP: `VS_SstpOnly`

The engine sets credentials, calls synchronous `RasDialW` on a worker, verifies `RASCS_Connected`, obtains `RasGetConnectionStatistics`, hangs up, and deletes the entry. Password/PSK buffers are zeroed after use.

Only full tunnel and server-provided DNS are accepted. WFP policy routing and kill switch are not integrated; requests are rejected.

## Android

On API 30+, `PlatformIkev2Engine` builds an `Ikev2VpnProfile`, provisions it through `VpnManager`, handles user consent, starts it, and waits for a `ConnectivityManager` network with `TRANSPORT_VPN`. A timeout or network loss becomes a structured failure.

The platform profile backend does not support `VpnService.Builder` app lists or arbitrary route/DNS policy, so it accepts only full tunnel and automatic gateway DNS. A pure Kotlin policy gate has deterministic JVM tests and rejects unsupported API levels, protocols, effective direct rules, DNS protection, and kill-switch requests before framework dispatch. API 26–29 currently has no transport.

The former `VpnService` packet sink was removed because creating a TUN and dropping packets is not a VPN engine.

## VPN Gate

`VpnGateService` fetches the official public CSV endpoint with timeout and size limits. The parser validates server IPs, parses quoted CSV, decodes published OpenVPN configuration, and never synthesizes server details. Profiles retain VPN Gate identity and published metadata when renamed/exported.

Standard `vpn` credentials and PSK are written only for a manually confirmed VPN Gate L2TP-compatible profile.

## Routing policy

`SplitTunnelEngine` applies enabled rules by descending priority; first match wins. Mode fallback is full→VPN, split→direct, bypass→VPN. Input validation rejects malformed and system-critical routes.

Native backends currently advertise no policy routing. Future implementation requires:

- Windows WFP classification plus an actual redirect/compartment/tunnel path, not route-table-only app rules.
- Android `VpnService` with a genuine protocol packet transport for package allow/exclude.
- DNS proxy/flow correlation for conservative hostname routing.

## Security

- Secrets live behind `SecretStore` (`flutter_secure_storage` in production).
- Export/import excludes secrets and preserves profile identity.
- Native calls receive only protocol-compatible credentials for connection establishment.
- Capability preflight prevents current backends from silently ignoring effective routing or kill-switch policy.
- Persistent logs redact credential assignments, authorization values, and private-key blocks, including legacy entries loaded from storage.
- Unsupported protocol or security capability is an explicit error.
- PPTP is disabled by policy.
- Kill switch defaults off until a tested native firewall implementation exists.

## Build/test separation

CI reports Flutter, Android, and Windows builds separately. Unit/static reports are not connectivity evidence. Real connection and leak tests require isolated self-hosted device labs and controlled VPN servers.
