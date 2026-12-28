# Security Model and Review

## Release posture

ESMAIRO V is **not production-ready**. Native transports, policy planners, recovery logic, unsigned packages, and hosted MSI install/uninstall have build/test evidence, but no transport, route, firewall, DNS, leak, crash, reboot, or restoration behavior is `DEVICE VERIFIED`. Production signatures and authorized device-lab evidence are unavailable.

## Assets and trust boundaries

Protected assets include passwords, PSKs, WireGuard private keys, profile identity, tunnel state, routing/firewall policy, and diagnostics. Primary boundaries are persisted metadata versus platform secure storage, Flutter versus native code, application versus operating-system VPN APIs, untrusted imports versus validated models, and command acceptance versus OS-confirmed tunnel state.

## Implemented controls

### Secret handling

- Profile/export JSON excludes passwords, PSKs, WireGuard private keys, and private certificates.
- Secrets use `flutter_secure_storage`; legacy plaintext fields are migrated and metadata rewritten.
- Profile mutation snapshots metadata/secrets and rolls both back when secure-storage or preferences persistence fails.
- Protocol/auth changes delete incompatible secret records.
- Windows secret buffers are zeroed after use. Reconnect uses the ephemeral RAS entry's Windows-managed credentials rather than retaining plaintext.
- Android WireGuard retains parsed native configuration only while recovery may need it; it is released after successful stop.
- Logs redact credential assignments, authorization values, and private-key blocks before persistence; legacy logs are sanitized during load.

### Capability and lifecycle integrity

- Unsupported transports and policy combinations fail closed; no transport substitution is allowed. The Dart bridge refreshes volatile native capabilities for each connect instead of authorizing from a cached Android lockdown snapshot.
- Only engine-confirmed states can emit `connected`: RAS `RASCS_Connected`; a current-attempt Android `TRANSPORT_VPN` network for platform IKEv2; a current-attempt WireGuard handshake; or, for external OpenVPN, an accepted attempt's start/connecting status, engine `LEVEL_CONNECTED`, a new VPN network, and a DNS response bound to that network. External status replays are baselined by profile UUID, and a different profile invalidates ownership. On Android API 33+, platform IKEv2 additionally requires this app's `VpnProfileState.STATE_CONNECTED`; API 30–32 lacks that ownership API and retains network-callback verification. A command acceptance or a UI transition alone never emits `connected`.
- Android external OpenVPN cleanup calls the external app's global `disconnect()` only after Binder accepts that adapter's `startVPN`, while the attempt is active and still owns the remote session. Pre-start failures, attempts whose remote session has already ended, duplicate connects, and repeated disconnects do not call it; a failure while an accepted attempt still owns the session may request cleanup. An observed profile UUID change invalidates ownership instead of disconnecting the other profile.
- PPTP remains disabled.
- Android avoids `QUERY_ALL_PACKAGES` and disables app-data backup.
- Windows cleanup enumerates only ESMAIRO V-owned WFP provider/sublayer/filters, exact journaled routes, and `ESMAIRO-V-` RAS entries.
- Persistent Windows WFP state is atomically replaced and survives process failure; explicit disconnect and the elevated cleanup utility remove owned state. Startup/retry recovery cleans stale routes and RAS entries before removing the persistent WFP barrier, preventing an avoidable fail-open cleanup interval.
- WFP cleanup treats an absent provider/never-match enumeration as an idempotent clean state; release CI executes the utility on a clean Windows host.

### Routing and protection boundaries

- Windows RAS route policy supports bounded dual-stack host/CIDR/range and connect-time domain snapshots with exact ownership journals and rollback.
- Windows strict and unexpected-disconnect protection uses IPv4/IPv6 WFP filters with endpoint, loopback, tunnel-interface, direct-prefix, and selected-prefix conditions.
- Windows DNS protection covers classic TCP/UDP port 53 off-tunnel egress only. It is not represented as DoH/DoT/private-resolver protection.
- Android protection requires system Always-on VPN lockdown already enabled by the user. The app detects but cannot silently enable this system policy.
- Android protected mode is restricted to full tunnel without direct exceptions; WireGuard requires default routes for enabled families and an in-tunnel DNS address when DNS protection is requested.
- Windows per-application routing and Android domain routing remain unavailable rather than being approximated with unrelated route entries.

### Input and persistence controls

- Hosts, ports, protocols, authentication types, CIDRs, ranges, names, and OpenVPN private-material references are validated.
- Profile mutation is serialized and uses an OS lock plus persisted-state reload for safe naming.
- Imports isolate malformed items and reject future schemas, duplicate identities, and duplicate names.
- VPN Gate parsing is size-bounded and validates fields before profile creation.

## Known security gaps

| Gap | State | Safe behavior |
|---|---|---|
| Windows WFP kill switch | `IMPLEMENTED`, `BUILD VERIFIED`, planner/lifecycle `TEST VERIFIED`; device proof `BLOCKED` | fail closed when interface/endpoint discovery fails; no `DEVICE VERIFIED` claim |
| Android lockdown gate | `IMPLEMENTED`, `BUILD VERIFIED`, policy `TEST VERIFIED`; device proof `BLOCKED` | protection rejected unless system lockdown is detected and tunnel is full |
| DNS protection | Windows classic DNS and Android locked WireGuard DNS are `IMPLEMENTED`; leak suite `BLOCKED` | no DoH/DoT/private-resolver claim; unsupported combinations rejected |
| Custom DNS | Android WireGuard `IMPLEMENTED`; Windows and Android IKEv2 `NOT IMPLEMENTED` | unsupported assignment rejected or gateway DNS used explicitly |
| Per-app/domain/IP enforcement | Windows domain/IP + Android WireGuard app/static-IP `IMPLEMENTED`; Windows app and Android domain `NOT IMPLEMENTED` | unsupported/mixed combinations rejected |
| OpenVPN external adapters | `IMPLEMENTED`, `BUILD VERIFIED`; engine/dependency and real device/server evidence `BLOCKED` | requires an authorized installed engine; unsupported policy fails closed; no provider-auth bypass |
| SoftEther/Windows WireGuard | `NOT IMPLEMENTED` | connect rejected; profiles are not transport claims |
| Android certificate/KeyChain IKEv2 | `NOT IMPLEMENTED` | certificate auth rejected |
| Device connectivity/restoration | `BLOCKED` | no device claim |
| Binary signing/trust | `BLOCKED` | artifacts are explicitly unsigned candidates |

## Threats requiring device validation

- IPv4/IPv6 or DNS escape during connect, reconnect, disconnect, and route transitions;
- firewall gaps during process crash, service death, reboot, sleep, and network changes;
- captive portals and hostile local networks;
- server certificate/identity mismatch and downgrade resistance;
- RAS phonebook/credential lifetime across Windows versions;
- Android OEM behavior for `VpnManager`, GoBackend, Always-on lockdown, and background lifecycle;
- clean upgrade/downgrade and uninstall while an owned tunnel/firewall policy is active.

## Packaging and supply chain

The release workflow emits unsigned APK, AAB, Windows ZIP, WiX MSI, SHA-256 manifests, logs, and a CycloneDX 1.5 dependency SBOM. CI silently installs and uninstalls the MSI on a disposable hosted Windows machine and verifies cleanup-utility deployment/removal. This is `TEST VERIFIED` packaging evidence, not publisher trust, production signing, SmartScreen reputation, vulnerability attestation, or a clean-device matrix.

See `docs/THIRD_PARTY_NOTICES.md`. Android pins the official Apache-2.0 WireGuard tunnel library. No OpenVPN, SoftEther, Windows WireGuard, Wintun, DNS-proxy, or WFP third-party packet engine is bundled. The repository contains only the OpenVPN external-API client declarations and adapters; the Windows OpenVPN Community executable/driver and Android OpenVPN for Android application remain separate authorized dependencies.

## Logging and reporting

Logs are bounded and structured but can contain sensitive metadata such as hosts, profile names, timestamps, and native error codes. Users should review exports before sharing. Do not publish credentials or exploitable device details. A production release must publish a private security-reporting address and response policy.
