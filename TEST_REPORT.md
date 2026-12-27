# ESMAIRO V Test and Validation Report

**Updated:** 2026-12-27

**Evidence vocabulary:** `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED`, `DEVICE VERIFIED`, `NOT IMPLEMENTED`, `BLOCKED`.

## Environments

The local Linux sandbox provides Python 3.11 but does not provide Flutter/Dart, Java/Android SDK, CMake/MSVC/Windows SDK, an Android device, a Windows administrator session, or controlled VPN endpoints.

GitHub Actions provides pinned Flutter 3.24.5 Linux/Windows workers, Android tooling, and a Windows 2022 MSVC/Windows SDK worker. It can establish build and unit-test evidence; it is not a VPN device lab.

## Executed evidence

| Scope | Evidence state | Command or artifact |
|---|---|---|
| Python split-policy reference | `TEST VERIFIED` | local `python3 scripts/splittunnel_engine.py` and Actions run `52086392783` |
| Repository source contracts | `TEST VERIFIED` | local `python3 scripts/verify_repository.py` and Actions run `52086392783` |
| Flutter static analysis | `TEST VERIFIED` | Flutter 3.24.5 `flutter analyze`, Actions job `161054729699` |
| Flutter unit tests | `TEST VERIFIED` | Flutter 3.24.5 `flutter test --reporter expanded`, Actions job `161054729699` |
| Windows RAS lifecycle assertions | `TEST VERIFIED` | CTest with `--no-tests=error`, Actions job `161054729673` |
| Android Kotlin/debug APK build | `BUILD VERIFIED` | Actions job `161054729395` |
| Windows Flutter/C++ RAS executable build | `BUILD VERIFIED` | Actions job `161054729673` |

All four jobs in Actions run `52086392783` completed successfully at commit `6b8da39`. The Windows job compiled and linked the RAS engine/plugin and executed the native lifecycle test executable; the Android job compiled the platform-IKEv2 Kotlin source into a debug APK.

The native RAS assertions use an injected fake API. They verify profile strategy, credential calls, IPv4/IPv6 full-tunnel flags, dial-state verification, statistics, disconnect retry/timeout, reconnect, and owned-entry startup cleanup without modifying the runner's phonebook. The source-contract and policy-reference checks are not native transport evidence. Neither the builds nor the fake-API tests are authentication, traffic, route, DNS, leak, or real-device evidence.

## Flutter test coverage that executed

- Routing priority, domain/subdomain matching, IPv4/IPv6 CIDR and range behavior, and invalid-prefix fail-closed behavior.
- Profile metadata secret exclusion and stable identity.
- VPN Gate serialized naming, deletion reuse, exact custom-name preservation, duplicate rejection, restart persistence, contextual default credentials, CSV format detection, and malformed payload handling.
- Connection state-machine valid and invalid transitions.

These areas are `TEST VERIFIED` at the shared Dart layer. They do not establish native policy enforcement.

## Native acceptance matrix

| Capability | Windows evidence | Android evidence | Notes |
|---|---|---|---|
| Native project build | `BUILD VERIFIED` | `BUILD VERIFIED` | Actions run `52086392783` |
| Native profile/lifecycle logic | `TEST VERIFIED` | `IMPLEMENTED`, `BUILD VERIFIED` | Windows injected lifecycle suite; Android has no equivalent native unit suite yet |
| IKEv2 successful connection | `BLOCKED` | `BLOCKED` | controlled endpoint and device required |
| L2TP/IPsec successful connection | `BLOCKED` | `NOT IMPLEMENTED` | Windows RAS only |
| SSTP successful connection | `BLOCKED` | `NOT IMPLEMENTED` | Windows RAS only |
| OpenVPN successful connection | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | no transport integrated |
| WireGuard successful connection | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | no transport integrated |
| SoftEther successful connection | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | no transport integrated |
| Verified disconnect/restoration | `BLOCKED` | `BLOCKED` | requires device route/DNS snapshots |
| Full-tunnel IPv4/IPv6 traffic | `BLOCKED` | `BLOCKED` | source accepts full mode only |
| Per-app split tunnel | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | no native enforcement |
| Domain routing | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | no classifier/proxy |
| IP/CIDR routing | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | no native enforcement |
| DNS leak protection | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | rejected by both current backends |
| Kill switch | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` | non-disabled policy is rejected |
| Reconnection/network change | `BLOCKED` | `BLOCKED` | native device evidence unavailable |
| Crash/reboot cleanup | `BLOCKED` | `BLOCKED` | isolated device lab required |
| VPN Gate compatible connection | `BLOCKED` | `BLOCKED` | public CI must not automate volunteer endpoints |

No capability is currently `DEVICE VERIFIED`.

## Why the baseline results were corrected

The previous report claimed tests without an executed Dart toolchain and described incomplete WFP/Wintun paths as real implementations. This report records only reproducible local or hosted evidence and keeps device-only claims `BLOCKED`.

## CI artifacts

`.github/workflows/ci.yml` publishes separate reports for repository contracts, Flutter analysis/tests, Android native build, and Windows native build. `.github/workflows/connectivity-validation.yml` remains an explicit device-lab gate; it cannot emit synthetic connectivity evidence without an isolated self-hosted lab and controlled endpoints.
