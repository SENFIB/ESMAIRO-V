# ESMAIRO V Test and Validation Report

**Updated:** 2026-12-27  
**Latest fully successful evidence run at time of this report:** [GitHub Actions 52105734730](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52105734730), commit `3d8bb98`.

**Evidence vocabulary:** `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED`, `DEVICE VERIFIED`, `NOT IMPLEMENTED`, `BLOCKED`.

## Environment boundary

The local Linux workspace provides Python but not Flutter/Dart, Java/Android SDK, MSVC/Windows SDK, a physical Android device, a Windows administrator device, signing identities, or controlled VPN endpoints.

Hosted GitHub Actions provides pinned Flutter 3.24.5 workers, Android tooling, and Windows 2022/MSVC. It establishes debug/release build and deterministic host-test evidence only. It is not a VPN device lab. Release artifacts are unsigned engineering candidates, not production packages.

## Executed evidence

| Scope | Evidence state | Run/job |
|---|---|---|
| Repository contracts and Python routing reference | `TEST VERIFIED` | run `52105734730`, job `161116934241` |
| Flutter static analysis and shared unit tests | `TEST VERIFIED` | run `52105734730`, job `161116934258` |
| Android debug APK/Kotlin/WireGuard compilation | `BUILD VERIFIED` | run `52105734730`, job `161116933874` |
| Android pure JVM capability/policy suite | `TEST VERIFIED` | run `52105734730`, job `161116933874` |
| Windows Flutter/C++/RAS/route-policy build | `BUILD VERIFIED` | run `52105734730`, job `161116934157` |
| Windows injected RAS lifecycle and route-policy suites | `TEST VERIFIED` | run `52105734730`, job `161116934157` |
| Android minified unsigned release APK packaging | `BUILD VERIFIED` | run `52105734730`, job `161116934185` |
| Windows Release executable/tests/unsigned ZIP packaging | `BUILD VERIFIED`, `TEST VERIFIED` | run `52105734730`, job `161116934172` |
| CycloneDX 1.5 SBOM from locked pub packages + Android release runtime classpath | `BUILD VERIFIED` | run `52105734730`, job `161116934185` |

Local `python3 scripts/verify_repository.py`, `python3 scripts/splittunnel_engine.py`, XML parsing, and `git diff --check` also pass for the current documentation increment. The successful workflow produced SHA-256-indexed `ESMAIRO-V-android-unsigned`, `ESMAIRO-V-windows-x64-unsigned`, and `ESMAIRO-V-sbom` artifacts. These checks and packages are not signing or connectivity evidence.

## Deterministic coverage

### Shared Flutter/Dart

- state-machine transitions and rejection of invalid transitions;
- profile identity, serialization, validation, and secret exclusion;
- protocol-change cleanup of incompatible secure-storage entries;
- log redaction for credentials, authorization values, private-key blocks, and legacy persisted logs;
- capability preflight rejection for unsupported routing and kill-switch policies;
- routing priority, app/domain/subdomain, IPv4/IPv6 CIDR/range, and fail-closed malformed inputs;
- VPN Gate CSV parsing, format detection, bounded malformed payload handling, serialized lowest-unused naming, duplicates, restart persistence, and contextual credentials.

### Android JVM policy

- API 26–29 advertise WireGuard but no platform IKEv2;
- API 30+ advertises WireGuard and IKEv2;
- unsupported protocols and unsupported routing combinations are rejected;
- WireGuard app rules and dual-stack host/CIDR/range rules are accepted while domain rules are rejected;
- WireGuard range expansion, split intersection, full/bypass prefix subtraction, disjoint/malformed rejection, and opposite-choice overlap rejection;
- enabled IKEv2 exceptions cannot be silently ignored;
- unsupported DNS protection/custom DNS/kill switch are rejected;
- WireGuard reconnect attempts are bounded with 1/2/4-second backoff;
- stale handshakes from before the current WireGuard attempt are rejected.

This suite does not call `VpnManager` or `GoBackend` and is not Android lifecycle or connectivity evidence. The compiled Android implementation now enters `reconnecting` after loss of its verified IKEv2 network, accepts a replacement VPN network within 45 seconds, fails/stops on timeout, requires a WireGuard handshake from the current start/restart attempt, and reports native stop failures for retry. WireGuard also monitors non-VPN underlay availability and, when automatic reconnect is enabled, performs at most three backend restarts with deterministic 1/2/4-second backoff; WireGuard, platform IKEv2, and Windows RAS fail/clean up without native retries when that policy is disabled. The pure routing/retry/handshake predicates are `TEST VERIFIED`; Android callbacks and backend operations are `BUILD VERIFIED` only, not `TEST VERIFIED` or `DEVICE VERIFIED`.

### Windows native CTest

The RAS suite uses injected fake RAS and route APIs and does not alter the runner phonebook or route table. It covers IKEv2, L2TP/IPsec and SSTP strategy; credentials; full/split IPv4/IPv6 gateway flags; state verification; genuine statistics plumbing; dial/disconnect errors and timeouts; cleanup retry; complete reconnect lifecycles; monitored-loss re-dial using the existing Windows-managed credential entry without plaintext `RasDial` credentials; route removal/reinstallation; startup failure; owned-state cleanup; route-before-hang-up ordering; and fail-closed route cleanup.

The route-policy suite covers IPv4/IPv6 hosts and CIDRs, range-to-prefix expansion, connect-time dual-stack domain snapshots, direct-path snapshots, overlap rejection, transactional rollback, durable exact-row ownership journaling, restart recovery, journal-write failure, and cleanup retry.

This is deterministic lifecycle/control-flow evidence, not authentication, actual traffic steering, live DNS behavior, leak testing, or device route-table evidence.

## Capability matrix

| Capability | Windows | Android | Device status |
|---|---|---|---|
| Native project build | `BUILD VERIFIED` | `BUILD VERIFIED` | no device claim |
| Native lifecycle/policy host logic | `TEST VERIFIED` | `TEST VERIFIED` | no device claim |
| IKEv2 successful connection | `BLOCKED` | `BLOCKED` | endpoint + device required |
| L2TP/IPsec successful connection | `BLOCKED` | `NOT IMPLEMENTED` | Windows endpoint + device required |
| SSTP successful connection | `BLOCKED` | `NOT IMPLEMENTED` | Windows endpoint + device required |
| Android API 26–29 transport | n/a | WireGuard: `IMPLEMENTED`; IKEv2: `NOT IMPLEMENTED` | device evidence required |
| OpenVPN | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | no transport bundled |
| WireGuard | `NOT IMPLEMENTED` | `IMPLEMENTED`, `BUILD VERIFIED` | Android device evidence remains blocked |
| SoftEther | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | no transport bundled |
| Per-app split tunnel | `NOT IMPLEMENTED` | WireGuard: `IMPLEMENTED`; IKEv2: `NOT IMPLEMENTED` | Android device traffic proof required |
| Domain enforcement | `IMPLEMENTED`, `BUILD VERIFIED`, host logic `TEST VERIFIED` | `NOT IMPLEMENTED` | Windows device route/traffic proof required; domains are connect-time snapshots |
| IP/CIDR/range enforcement | `IMPLEMENTED`, `BUILD VERIFIED`, host logic `TEST VERIFIED` | WireGuard: `IMPLEMENTED`, `BUILD VERIFIED`, policy `TEST VERIFIED`; IKEv2: `NOT IMPLEMENTED` | device route/traffic proof required |
| DNS leak protection | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | requests rejected |
| Kill switch | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | requests rejected |
| Real tunnel counters | `IMPLEMENTED`, `BUILD VERIFIED` through RAS | WireGuard: `IMPLEMENTED`; IKEv2: `NOT IMPLEMENTED` | values not device-validated |
| Disconnect/route/DNS restoration | `BLOCKED` | `BLOCKED` | device snapshots required |
| Crash/reboot/network-change recovery | `BLOCKED` | `BLOCKED` | isolated lab required |
| VPN Gate connection | `BLOCKED` | `BLOCKED` | authorized/manual endpoint only |

No capability is `DEVICE VERIFIED`.

## Exact blockers

- no controlled IKEv2 EAP/PSK, L2TP/IPsec, or SSTP endpoints and credentials;
- no physical/suitable Android API 30/current device matrix;
- no Windows 10/11 administrator device matrix;
- no code-signing/Android signing identities;
- no Windows WFP application routing, Android domain routing, dynamic DNS proxy/classifier, leak protection, or kill switch;
- no integrated OpenVPN, SoftEther, Windows WireGuard, Android IKEv2 API 26–29, or cross-protocol app-routing transport;
- no production installer/uninstaller or completed SBOM pipeline.

`.github/workflows/connectivity-validation.yml` remains an explicit disabled gate. It cannot report a synthetic pass without the named lab inputs.
