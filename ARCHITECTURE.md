# ESMAIRO V Architecture

## Trust boundary

```text
Flutter UI/controllers
       |
       | esmairo_v/vpn interface v1
       | profile metadata + ephemeral credentials
       v
Platform capability/validation boundary
       +-- Windows: protocol-specific RAS + IP Helper routes + owned WFP policy
       |   + external OpenVPN Community process adapter (engine not bundled)
       +-- Android: official WireGuard GoBackend (API 26+) or VpnManager/Ikev2VpnProfile (API 30+)
           + external OpenVPN for Android AIDL adapter (engine not bundled)
```

A method-channel command is only command acceptance. The application becomes connected only after a native state event confirms the operating-system tunnel and the engine-specific proof required by that transport (RAS/platform tunnel state, current WireGuard handshake, or OpenVPN network plus bound-DNS verification).

## Shared domain

- `VpnProfile` has stable identity, explicit `ProfileKind`, and concrete `VpnType`.
- Profile JSON excludes passwords, PSKs, and WireGuard private keys; protocol/auth changes remove incompatible secret entries.
- `ProfileRepository` serializes mutations, uses an OS file lock plus persisted-metadata reload for cross-process name allocation, enforces unique names, migrates legacy secrets, and owns VPN Gate default-name allocation.
- `ProtocolRegistry` records per-platform backend/build truth. Runtime `getCapabilities` narrows it by OS version.
- `ConnectionStateMachine` validates lifecycle transitions.
- `VpnFailure` carries a stable code, component, message, details, and retryability.
- `SplitTunnelEngine` resolves shared priority policy. Native capability negotiation permits only the rule types each backend actually enforces; Windows RAS now consumes domain/IP rules, while Windows app rules remain unavailable.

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

The engine sets credentials, calls synchronous `RasDialW` on a worker, verifies `RASCS_Connected`, obtains `RasGetConnectionStatistics`, hangs up, and deletes the entry. Password/PSK buffers are zeroed after use. A statistics failure enters `reconnecting` when automatic reconnect is enabled; the plugin permits three re-dials after 1/2/4-second delays. When it is disabled, monitoring failure proceeds directly to structured failure and cleanup. `RasEngine::Reconnect` removes active owned routes, tears down the stale handle, re-dials the existing ephemeral entry using credentials retained by Windows RAS rather than plaintext process buffers, re-resolves policy targets, and reinstalls routes transactionally. Exhaustion performs full cleanup and emits a structured failure.

RAS accepts full, split, and bypass modes for native domain/IP/CIDR/range route-table rules. Before dialing, `RoutePolicy` validates targets, resolves domains, and snapshots direct paths. After `RASCS_Connected`, it identifies the RAS interface and transactionally installs IPv4/IPv6 routes through IP Helper; partial failure rolls back, and disconnect removes owned routes before hang-up. Exact non-secret ownership is journaled before mutation; startup removes stale rows before stale RAS teardown and retains failures for retry. Domain resolution is a connect-time snapshot, not continuous classification.

`WfpPolicy` owns a persistent provider, sublayer, and dual-stack filters. Strict pre-connect permits loopback and resolved endpoint prefixes before default block. Connected full/bypass permits endpoint, verified tunnel interface, and explicit direct prefixes; split blocks selected VPN prefixes when they attempt off-tunnel egress. DNS protection permits classic TCP/UDP port 53 only on the verified tunnel interface. Replacement is transactional; startup, explicit disconnect, and `esmairo_v_cleanup.exe` remove only owned state. The cleanup utility is integrated into MSI uninstall and treats absent provider state as idempotently clean. Per-application routing still requires a signed redirect/callout plus forwarding path, and Windows custom DNS assignment is not implemented.

## Android

On API 26+, `WireGuardEngine` uses WireGuard's official Android tunnel library and userspace `GoBackend`. It builds an in-memory wg-quick configuration from non-secret profile metadata plus the secure private key, obtains Android VPN consent, starts the genuine WireGuard packet transport, and waits for a peer handshake timestamp belonging to the current attempt before emitting `connected`. It exposes backend tunnel byte counters and applies package allow/exclude rules through the library's `VpnService.Builder` integration. A non-VPN network callback drives a bounded three-attempt 1/2/4-second backend restart after an unexpected tunnel stop or complete underlying-network loss/return; recovery must establish a fresh handshake within 45 seconds or the backend fails closed and attempts cleanup.

On API 30+, `PlatformIkev2Engine` builds an `Ikev2VpnProfile`, provisions it through `VpnManager`, handles user consent, starts it, and waits for a new `ConnectivityManager` VPN network not present before startup. Loss of the verified network enters `reconnecting` while Android keeps the provisioned profile active; a replacement VPN network restores `connected`, while a 45-second timeout fails and stops the profile. Stop failures are reported and retained for cleanup retry instead of emitting a false disconnected state.

Platform IKEv2 accepts only full tunnel and gateway DNS. WireGuard supports application rules plus IPv4/IPv6 host, CIDR, and inclusive range rules while rejecting domains. Split VPN inclusions are intersected with peer cryptokey routes; full/bypass exceptions are subtracted into a bounded prefix set. Mixed app+IP split inclusions and overlapping opposite-choice rules fail closed.

`OpenVpnExternalEngine` uses the separately installed OpenVPN for Android application's external AIDL API. It validates an ephemeral inline profile, requests external-API/VPN consent with bounded stage deadlines, tracks only a newly created VPN network, and emits `connected` after an accepted attempt's start/connecting status, engine `LEVEL_CONNECTED`, and a DNS response bound to that network. The application-wide status replay is baselined by profile UUID; a different profile invalidates ownership. Global external disconnect is used only after Binder accepts this adapter's `startVPN` and never for a pre-start, already-ended, duplicate, or already-disconnecting attempt; a failure while the accepted attempt still owns the session may request cleanup. Duplicate connects return `INVALID_STATE_TRANSITION` without disturbing the active attempt. The adapter rejects ESMAIRO V-owned Always-on lockdown and unsupported kill-switch/DNS/split/app-routing overrides. The external engine and Windscribe/provider authentication are not bundled or bypassed; live compatibility remains device/server `NOT VERIFIED`.

Android kill-switch/DNS protection requests require ESMAIRO V to be detected as the system Always-on VPN with “Block connections without VPN” active. The app does not claim to enable this setting. Protection is restricted to full tunnel without direct exceptions; WireGuard also requires default routes for enabled families and an in-tunnel DNS server. Pure Kotlin tests cover these predicates, but framework/OEM behavior remains device-blocked.

The former packet-dropping `VpnService` was removed. The in-process Android `VpnService` is supplied by the official WireGuard library and forwards packets through WireGuard rather than discarding them. OpenVPN uses the separate OpenVPN for Android application's own VpnService through its external API; ESMAIRO V does not bundle that engine.

## VPN Gate

`VpnGateService` fetches the official public CSV endpoint with timeout and size limits. The parser validates server IPs, parses quoted CSV, decodes published OpenVPN configuration, and never synthesizes server details. Profiles retain VPN Gate identity and published metadata when renamed/exported.

Standard `vpn` credentials and PSK are written only for a manually confirmed VPN Gate L2TP-compatible profile. OpenVPN receives the documented `vpn` username/password only when its published inline profile explicitly contains a standalone `auth-user-pass` directive; other protocols receive no implicit provider credentials.

## Routing policy

`SplitTunnelEngine` applies enabled rules by descending priority; first match wins. Mode fallback is full→VPN, split→direct, bypass→VPN. Input validation rejects malformed and system-critical routes.

Windows RAS advertises native domain and IP routing for L2TP/IPsec, IKEv2, and SSTP. It maps split-mode VPN inclusions and full/bypass direct exceptions to owned IP Helper routes with IPv4/IPv6 parity. Opposite-choice overlapping prefixes are rejected because a route table cannot preserve per-flow priority semantics. Domain names are resolved once before connection; DNS changes after connection are not monitored.

Android WireGuard advertises application and static IP routing, but not domain routing. Remaining implementation requires:

- Windows WFP classification plus an actual redirect/compartment/tunnel path for executable identity; route-table entries are intentionally not described as app routing.
- Additional genuine Android protocol transports before package rules can apply beyond WireGuard.
- Dynamic DNS proxy/flow correlation if conservative hostname routing beyond the current connect-time snapshot is required.
- Device route-table, traffic, reconnect, and cleanup evidence for the Windows route engine.

## Security

- Secrets live behind `SecretStore` (`flutter_secure_storage` in production).
- Export/import excludes secrets and preserves profile identity.
- Native calls receive only protocol-compatible credentials for connection establishment.
- Capability preflight prevents backends from silently ignoring effective routing or protection policy.
- Persistent logs redact credential assignments, authorization values, and private-key blocks, including legacy entries loaded from storage.
- Unsupported protocol or security capability is an explicit error.
- PPTP is disabled by policy.
- Windows WFP and Android system-lockdown protection default off and activate only after their platform prerequisites are verified; neither has device leak evidence.

## Build/test separation

CI reports Flutter, Android, and Windows builds separately. Unit/static reports are not connectivity evidence. Real connection and leak tests require isolated self-hosted device labs and controlled VPN servers.
