# ESMAIRO V Test and Validation Report

**Updated:** 2026-12-27

**Validated stabilization-code source/build/test run:** [GitHub Actions 52163461798](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52163461798), commit `d7f0fa3`

**Latest successful unsigned release-candidate run:** [GitHub Actions 52163973546](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52163973546), commit `d7f0fa3`

**Evidence vocabulary:** `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED`, `DEVICE VERIFIED`, `NOT IMPLEMENTED`, `BLOCKED`.

## Environment boundary

The local Linux workspace provides Python and Git tooling, but not Flutter/Dart, Java/Android SDK, MSVC/Windows SDK, a physical Android device, a Windows administrator device, signing identities, or controlled VPN endpoints.

Hosted GitHub Actions provides pinned Flutter 3.24.5, Android tooling, Windows 2022/MSVC, WiX 3, and disposable hosted machines. It establishes build, deterministic host-test, package-generation, and clean hosted MSI install/uninstall evidence. It is not a VPN device lab. No transport, route, DNS, leak, or public-address behavior is `DEVICE VERIFIED`.

## Executed evidence

| Scope | Evidence state | Run/job |
|---|---|---|
| Repository contracts and Python routing reference | `TEST VERIFIED` | run `52163461798`, repository-contract job |
| Flutter analysis and unit tests | `TEST VERIFIED` | run `52163461798`, Flutter job |
| Android debug APK, Kotlin, IKEv2, WireGuard compilation | `BUILD VERIFIED` | run `52163461798`, Android job |
| Android JVM capability/routing/lockdown/retry tests | `TEST VERIFIED` | run `52163461798`, Android job |
| Windows Flutter/C++ RAS/routes/WFP/recovery build | `BUILD VERIFIED` | run `52163461798`, Windows job |
| Windows RAS, route, and WFP lifecycle CTest suites | `TEST VERIFIED` | run `52163461798`, Windows job |
| Unsigned release APK and AAB | `BUILD VERIFIED` | run `52163973546`, job `161303191824` |
| Windows unsigned ZIP and WiX MSI | `BUILD VERIFIED` | run `52163973546`, job `161303191833` |
| Windows recovery utility on a clean host | `TEST VERIFIED` | run `52163973546`, job `161303191833` |
| Silent clean MSI install, deployed cleanup utility, uninstall, and removal check | `TEST VERIFIED` | run `52163973546`, job `161303191833` |
| CycloneDX 1.5 SBOM from locked pub + Android runtime dependencies | `BUILD VERIFIED` | run `52163973546`, job `161303191824` |

Local `git diff --check`, `python3 scripts/verify_repository.py`, and `python3 scripts/splittunnel_engine.py` pass. Static contracts and host tests do not establish VPN connectivity.

## Release artifacts

The following immutable Actions artifact-archive digests were reported by run `52163973546`. Each package artifact also contains workflow-generated payload SHA-256 manifests where applicable.

| Artifact | ID | Stored bytes | Actions archive SHA-256 |
|---|---:|---:|---|
| `ESMAIRO-V-android-unsigned` (APK + AAB) | `17997766979` | 56,252,378 | `3826e480becf6b2cbe1ad02d0a67ef67834f305d993c753664adfdfe7f58b830` |
| `ESMAIRO-V-windows-x64-unsigned` (ZIP + MSI) | `17997218789` | 21,760,588 | `efe9557cd243934e128931c6d963915973b55a93dae311c818abf139a4c5fcc5` |
| `ESMAIRO-V-sbom` | `17997756669` | 8,401 | `ba945f01cae1f55653d74e30ace44f10490573adaa57f2dbd06cbe6351f3c8a0` |
| `windows-msi-validation-logs` | `17997683137` | 26,721 | `437772a9c88bffe60da13cd4a99ae331ffb72b2efbf6278a41eaabc9ce8c3be6` |
| `windows-release-candidate-report` | `17997927282` | 1,012 | `8f29b3dfccf7c63ed1a28c71ab145080a1ad1ad8e1aa40a50e929031de0c6073` |
| `android-release-candidate-report` | `17996844797` | 9,433 | `db50e0f4e0ff7b488aac56afe12d8c4d0cb140f63b7d5a49aff0ed80f235b91d` |

These artifacts are unsigned engineering candidates. MSI install/uninstall on a disposable hosted Windows machine is not upgrade/downgrade, reboot, SmartScreen, or physical-device evidence.

## Deterministic coverage

### Shared Flutter/Dart

- state-machine transitions and invalid-transition rejection;
- profile validation, identity, unique naming, serialization, secure-secret exclusion, mutation rollback, and injected secure-storage failure;
- protocol-change cleanup of incompatible secrets;
- log redaction for credentials, authorization values, private-key blocks, and legacy logs;
- capability preflight and fail-closed unsupported combinations, including a fresh native capability query before every connect so Android lockdown changes are not authorized from cache;
- app/domain/subdomain and IPv4/IPv6 host/CIDR/range priority logic;
- VPN Gate CSV parsing, format detection, bounded malformed payloads, favorites/history, contextual credentials, and persistent naming.

### Android JVM policy

- API 26–29 WireGuard capability and API 30+ platform IKEv2 capability;
- WireGuard app allow/exclude and dual-stack host/CIDR/range policy;
- bounded range expansion, split intersection, bypass subtraction, malformed/disjoint/overlap rejection;
- rejection of domain and mixed unsupported selectors;
- system-lockdown protection accepted only when Android lockdown is reported active, the tunnel is full, and there are no direct exceptions;
- protected WireGuard family routes require `0.0.0.0/0` and/or `::/0`, and DNS protection requires an in-tunnel DNS address;
- bounded 1/2/4-second reconnect and current-attempt handshake predicates;
- API 33+ platform-IKEv2 restoration and network confirmation predicates require an app-owned `VpnProfileState`; API 30–32 retains the framework VPN-network fallback.

These tests do not invoke Android framework services and are not connectivity evidence.

### Windows CTest and package tests

- RAS IKEv2, L2TP/IPsec, and SSTP strategies, credentials, connected-state verification, statistics, monitor loss, reconnect, timeout, owned-entry cleanup, and route cleanup ordering;
- IPv4/IPv6 host/CIDR/range and connect-time domain snapshots, overlap rejection, rollback, exact ownership journals, stale recovery, and cleanup retry;
- WFP strict pre-connect, full/split/bypass connected rules, endpoint/direct/tunnel permits, dual-stack family blocking, classic DNS TCP/UDP 53 policy, atomic replacement, and cleanup;
- idempotent recovery when the WFP provider does not yet exist, plus a repository contract requiring stale RAS/routes to be cleaned before persistent WFP protection is removed;
- Release build + CTest, WiX link, silent clean install, presence of the cleanup utility, silent uninstall, and removal verification.

These are deterministic control-flow and hosted packaging results, not authentication, packet steering, DNS/leak, crash, reboot, or real-device proof.

## Capability matrix

| Capability | Windows | Android | Device status |
|---|---|---|---|
| IKEv2 transport | `IMPLEMENTED`, `BUILD VERIFIED` | API 30+: `IMPLEMENTED`, `BUILD VERIFIED` | `BLOCKED` |
| L2TP/IPsec and SSTP | `IMPLEMENTED`, `BUILD VERIFIED` | `NOT IMPLEMENTED` | Windows `BLOCKED` |
| WireGuard | `NOT IMPLEMENTED` | `IMPLEMENTED`, `BUILD VERIFIED`; policy `TEST VERIFIED` | Android `BLOCKED` |
| OpenVPN / SoftEther | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | no transport bundled |
| Per-app routing | `NOT IMPLEMENTED` | WireGuard `IMPLEMENTED`, `BUILD VERIFIED` | Android proof `BLOCKED` |
| Domain routing | connect-time A/AAAA snapshot: `IMPLEMENTED`, `BUILD VERIFIED`, host logic `TEST VERIFIED` | `NOT IMPLEMENTED` | Windows proof `BLOCKED` |
| IP/CIDR/range routing | `IMPLEMENTED`, `BUILD VERIFIED`, host logic `TEST VERIFIED` | WireGuard `IMPLEMENTED`, `BUILD VERIFIED`, policy `TEST VERIFIED` | `BLOCKED` |
| Kill switch | WFP policy `IMPLEMENTED`, `BUILD VERIFIED`, planner/lifecycle `TEST VERIFIED` | system Always-on lockdown gate `IMPLEMENTED`, `BUILD VERIFIED`, policy `TEST VERIFIED` | `BLOCKED` |
| DNS protection | classic DNS egress WFP `IMPLEMENTED`, `BUILD VERIFIED`, planner `TEST VERIFIED`; custom DNS assignment `NOT IMPLEMENTED` | WireGuard in-tunnel DNS + system lockdown gate `IMPLEMENTED`, `BUILD VERIFIED`, policy `TEST VERIFIED`; IKEv2 custom DNS `NOT IMPLEMENTED` | leak proof `BLOCKED` |
| Real counters | RAS `IMPLEMENTED`, `BUILD VERIFIED` | WireGuard `IMPLEMENTED`, `BUILD VERIFIED`; IKEv2 `NOT IMPLEMENTED` | `BLOCKED` |
| MSI install/uninstall | `IMPLEMENTED`, `BUILD VERIFIED`, hosted clean lifecycle `TEST VERIFIED` | n/a | clean Windows 10/11 matrix `BLOCKED` |
| Signed packages | `BLOCKED` | `BLOCKED` | signing identities unavailable |

No capability is `DEVICE VERIFIED`.

## Exact blockers

- no controlled IKEv2 EAP/PSK, L2TP/IPsec, SSTP, or WireGuard endpoints and credentials;
- no physical Android API 30/current matrix or Windows 10/11 administrator matrix;
- no code-signing/Android signing identities;
- Windows per-app forwarding, Android domain routing, dynamic DNS classification, DoH/DoT controls, and platform-IKEv2 policy routes remain absent;
- OpenVPN, SoftEther, and Windows WireGuard transports are not integrated;
- Android certificate/KeyChain IKEv2 is not integrated;
- upgrade/downgrade, reboot, crash, sleep, network-change, leak, and restoration device suites have not run.

`.github/workflows/connectivity-validation.yml` and its Windows/Android harnesses are `IMPLEMENTED`, but execution is `BLOCKED` without authorized self-hosted devices, provisioned profiles, and probe endpoints. They cannot report a synthetic pass.
