# ESMAIRO V Test and Validation Report

**Updated:** 2026-12-27

**Latest successful source/build/test run:** [GitHub Actions 52159737712](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52159737712), commit `860127c`

**Latest successful unsigned release-candidate run:** [GitHub Actions 52160388747](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52160388747), commit `860127c`

**Evidence vocabulary:** `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED`, `DEVICE VERIFIED`, `NOT IMPLEMENTED`, `BLOCKED`.

## Environment boundary

The local Linux workspace provides Python and Git tooling, but not Flutter/Dart, Java/Android SDK, MSVC/Windows SDK, a physical Android device, a Windows administrator device, signing identities, or controlled VPN endpoints.

Hosted GitHub Actions provides pinned Flutter 3.24.5, Android tooling, Windows 2022/MSVC, WiX 3, and disposable hosted machines. It establishes build, deterministic host-test, package-generation, and clean hosted MSI install/uninstall evidence. It is not a VPN device lab. No transport, route, DNS, leak, or public-address behavior is `DEVICE VERIFIED`.

## Executed evidence

| Scope | Evidence state | Run/job |
|---|---|---|
| Repository contracts and Python routing reference | `TEST VERIFIED` | run `52159737712`, repository-contract job |
| Flutter analysis and unit tests | `TEST VERIFIED` | run `52159737712`, Flutter job |
| Android debug APK, Kotlin, IKEv2, WireGuard compilation | `BUILD VERIFIED` | run `52159737712`, Android job |
| Android JVM capability/routing/lockdown/retry tests | `TEST VERIFIED` | run `52159737712`, Android job |
| Windows Flutter/C++ RAS/routes/WFP/recovery build | `BUILD VERIFIED` | run `52159737712`, Windows job |
| Windows RAS, route, and WFP lifecycle CTest suites | `TEST VERIFIED` | run `52159737712`, Windows job |
| Unsigned release APK and AAB | `BUILD VERIFIED` | run `52160388747`, job `161291704112` |
| Windows unsigned ZIP and WiX MSI | `BUILD VERIFIED` | run `52160388747`, job `161291704121` |
| Windows recovery utility on a clean host | `TEST VERIFIED` | run `52160388747`, job `161291704121` |
| Silent clean MSI install, deployed cleanup utility, uninstall, and removal check | `TEST VERIFIED` | run `52160388747`, job `161291704121` |
| CycloneDX 1.5 SBOM from locked pub + Android runtime dependencies | `BUILD VERIFIED` | run `52160388747`, job `161291704112` |

Local `git diff --check`, `python3 scripts/verify_repository.py`, and `python3 scripts/splittunnel_engine.py` pass. Static contracts and host tests do not establish VPN connectivity.

## Release artifacts

The following immutable Actions artifact-archive digests were reported by run `52160388747`. Each package artifact also contains workflow-generated payload SHA-256 manifests where applicable.

| Artifact | ID | Stored bytes | Actions archive SHA-256 |
|---|---:|---:|---|
| `ESMAIRO-V-android-unsigned` (APK + AAB) | `17996468092` | 56,249,527 | `b1ece2dbdecdc03b4635863ad26deb5bef5d42de3d516d58143dfafaccb68a30` |
| `ESMAIRO-V-windows-x64-unsigned` (ZIP + MSI) | `17995989657` | 21,764,108 | `c1d0a02e58b7c27e24384c4b5160ae738bc120a0d5c6bd88810afb8ed8833c7d` |
| `ESMAIRO-V-sbom` | `17996731621` | 8,401 | `e7bf572f49e700a08c368e88e5185955f7cd59b56217e7aa66ac98802aaeac21` |
| `windows-msi-validation-logs` | `17995869958` | 26,690 | `9970bcfb358268167b8cd3afdbae2a5be743977736a077934015fa103cd5cb36` |
| `windows-release-candidate-report` | `17996412790` | 1,012 | `649ee3c04125cb1d1f53e97b70541345def649132b5e1c7965f0c224f797a2b5` |
| `android-release-candidate-report` | `17996332205` | 9,433 | `47d93d7b61152b3d56f3a9e28f08d2c525813983cb3563c178e31aec7a8497ca` |

These artifacts are unsigned engineering candidates. MSI install/uninstall on a disposable hosted Windows machine is not upgrade/downgrade, reboot, SmartScreen, or physical-device evidence.

## Deterministic coverage

### Shared Flutter/Dart

- state-machine transitions and invalid-transition rejection;
- profile validation, identity, unique naming, serialization, secure-secret exclusion, mutation rollback, and injected secure-storage failure;
- protocol-change cleanup of incompatible secrets;
- log redaction for credentials, authorization values, private-key blocks, and legacy logs;
- capability preflight and fail-closed unsupported combinations;
- app/domain/subdomain and IPv4/IPv6 host/CIDR/range priority logic;
- VPN Gate CSV parsing, format detection, bounded malformed payloads, favorites/history, contextual credentials, and persistent naming.

### Android JVM policy

- API 26–29 WireGuard capability and API 30+ platform IKEv2 capability;
- WireGuard app allow/exclude and dual-stack host/CIDR/range policy;
- bounded range expansion, split intersection, bypass subtraction, malformed/disjoint/overlap rejection;
- rejection of domain and mixed unsupported selectors;
- system-lockdown protection accepted only when Android lockdown is reported active, the tunnel is full, and there are no direct exceptions;
- protected WireGuard family routes require `0.0.0.0/0` and/or `::/0`, and DNS protection requires an in-tunnel DNS address;
- bounded 1/2/4-second reconnect and current-attempt handshake predicates.

These tests do not invoke Android framework services and are not connectivity evidence.

### Windows CTest and package tests

- RAS IKEv2, L2TP/IPsec, and SSTP strategies, credentials, connected-state verification, statistics, monitor loss, reconnect, timeout, owned-entry cleanup, and route cleanup ordering;
- IPv4/IPv6 host/CIDR/range and connect-time domain snapshots, overlap rejection, rollback, exact ownership journals, stale recovery, and cleanup retry;
- WFP strict pre-connect, full/split/bypass connected rules, endpoint/direct/tunnel permits, dual-stack family blocking, classic DNS TCP/UDP 53 policy, atomic replacement, and cleanup;
- idempotent recovery when the WFP provider does not yet exist;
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
