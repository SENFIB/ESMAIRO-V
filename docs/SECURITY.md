# Security Model and Review

## Release posture

ESMAIRO V is **not production-ready**. Native transports have build evidence, but no transport has `DEVICE VERIFIED` connectivity, route, DNS, leak, or restoration evidence. DNS leak protection and kill switch are `NOT IMPLEMENTED` and requested policies are rejected.

## Assets and trust boundaries

Protected assets include passwords, PSKs, WireGuard private keys, profile identity, tunnel state, routing policy, and diagnostic output. The primary boundaries are:

- persisted metadata versus platform secure storage;
- Flutter/Dart versus native Kotlin/C++;
- application versus operating-system VPN APIs;
- untrusted imported JSON/VPN Gate data versus validated profiles;
- command acceptance versus OS-confirmed connected state.

## Implemented controls

### Secret handling

- Profile JSON and export schemas contain no password, PSK, or WireGuard private key.
- Production secrets use `flutter_secure_storage` through `SecretStore`.
- Legacy plaintext keys are migrated into secure storage and metadata is rewritten.
- Only secrets compatible with the selected protocol/authentication method are retained or sent to native code.
- Protocol/authentication changes delete incompatible secret entries.
- Windows password/PSK working buffers are zeroed after use. Monitored-loss recovery re-dials the existing ephemeral RAS entry through Windows-managed credentials and retains only non-secret route rules in process memory.
- Android WireGuard retains the parsed native `Config` only while a tunnel may reconnect; successful stop releases the reference, and configuration/private keys are never logged or persisted by the engine.
- Diagnostic messages redact common credential assignments, authorization headers, and private-key blocks before persistence; legacy persisted logs are sanitized during load.

### Capability and lifecycle integrity

- Unsupported protocol, routing, DNS, and kill-switch requests fail closed.
- Effective direct split-routing exceptions cannot be silently ignored in full-tunnel mode.
- Only an OS-confirmed RAS state, Android platform `TRANSPORT_VPN` network, or current-attempt WireGuard peer handshake can produce `connected`.
- PPTP is disabled because its security is obsolete.
- Android does not request `QUERY_ALL_PACKAGES` and disables application-data backup so secure-storage material is not copied through the app backup channel.
- Windows recovery only enumerates/deletes ESMAIRO V-owned `ESMAIRO-V-` RAS resources.

### Input and persistence controls

- Hosts, ports, protocols, authentication types, CIDRs, ranges, names, and OpenVPN private-material references are validated.
- Repository mutation is serialized and uses an OS lock plus persisted-state reload for safe naming.
- Import isolates malformed items and rejects unsupported future schemas and duplicate identities/names.
- VPN Gate parsing has response limits and validates fields before profile creation.

## Known security gaps

| Gap | State | Current safe behavior |
|---|---|---|
| Kill switch/firewall lockdown | `NOT IMPLEMENTED` | non-disabled request rejected |
| DNS leak protection/custom DNS | `NOT IMPLEMENTED` | request rejected by current native backends |
| Per-app/domain/IP enforcement | Windows RAS domain/IP route policy plus Android WireGuard app and static dual-stack IP rules: `IMPLEMENTED`, `BUILD VERIFIED`; Windows app rules and Android domain rules: `NOT IMPLEMENTED` | unsupported/mixed combinations rejected; Windows domain semantics are a connect-time address snapshot; Android IP policy is bounded `AllowedIPs` algebra |
| Android API 26–29 IKEv2 transport | `NOT IMPLEMENTED` | WireGuard is available; IKEv2 is rejected below API 30 |
| OpenVPN/SoftEther and Windows WireGuard | `NOT IMPLEMENTED` | connect rejected; no protocol substitution |
| Android WireGuard device validation | `BLOCKED` | connected waits for a native handshake; no device claim |
| Android certificate/KeyChain IKEv2 | `NOT IMPLEMENTED` | certificate auth rejected |
| Real-device route/DNS cleanup proof | `BLOCKED` | no device claim |
| Binary signing and installer trust | `BLOCKED` | only unsigned development/release-candidate artifacts |

## Threats requiring device validation

- DNS or IPv6 escape during connect/reconnect/disconnect.
- Firewall gaps during process crash, service death, reboot, sleep, and network changes.
- Captive portal and hostile local-network behavior.
- Server identity/certificate mismatch and downgrade resistance.
- RAS phonebook/credential lifetime and restoration on supported Windows versions.
- Android OEM behavior around `VpnManager` provisioning and background lifecycle.

## Logging and incident data

Logs are bounded, structured, and intended for local diagnostics. They must never include credentials or private keys. Host names, server addresses, profile names, timestamps, and native error codes can still be sensitive metadata; users should review exported logs before sharing them.

## Dependency and license review

See `docs/THIRD_PARTY_NOTICES.md`. Android bundles the official Apache-2.0 WireGuard tunnel library at an exact version. No OpenVPN, SoftEther, Windows WireGuard, Wintun, or WFP third-party packet engine is currently bundled. Any future native dependency requires pinned provenance, checksum/signature verification, vulnerability review, license compatibility review, notices, SBOM inclusion, and platform-specific update ownership before merge.

## Reporting vulnerabilities

Do not place credentials, private profiles, or exploitable device details in a public issue. Until a private security contact is published by the repository owner, provide a minimal non-sensitive report and request a private channel. A production release must define and publish a supported security-reporting address and response policy.
