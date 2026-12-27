# ESMAIRO V Test and Validation Report

**Updated:** 2026-12-27
**Rule:** only executed tests are marked PASS.

Legend: **PASS** executed successfully · **FAIL** executed and failed · **NOT RUN** no evidence yet.

## Audit environment

Linux sandbox with Python 3.11.2. The environment has no Flutter/Dart, Java/Android SDK, CMake/MSVC/Windows SDK, Android device, Windows administrator session, or controlled VPN server.

## Executed in this worktree

| Test | Result | Command/evidence |
|---|---|---|
| Python split-policy reference | PASS | `python3 scripts/splittunnel_engine.py` |
| Repository static contracts | PASS after audit docs created | `python3 scripts/verify_repository.py` |
| Flutter analysis | NOT RUN | Flutter executable unavailable |
| Flutter unit tests | NOT RUN | Flutter executable unavailable |
| Android Kotlin/APK build | NOT RUN | Java/Android/Flutter unavailable |
| Windows C++/Flutter build | NOT RUN | Windows/MSVC/Flutter unavailable |

The static contract check verifies source relationships; it is not build or connectivity evidence.

## Unit tests present but not executed locally

- Routing priority, domain/subdomain matching, IPv4/IPv6 CIDR and range behavior, invalid prefix fail-closed behavior.
- Profile metadata secret exclusion and stable identity.
- VPN Gate concurrent sequential naming, deletion reuse, exact custom-name preservation, duplicate rejection, restart persistence, and contextual default credentials.
- VPN Gate CSV format detection and malformed payload handling.
- Connection state-machine valid and invalid transitions.

These become PASS only if the Flutter CI job executes successfully.

## Native acceptance matrix

| Acceptance test | Windows | Android | Notes |
|---|---|---|---|
| Native project builds | NOT RUN | NOT RUN | separate CI jobs added |
| IKEv2 successful connection | NOT RUN | NOT RUN | controlled server/device required |
| L2TP/IPsec successful connection | NOT RUN | unavailable | Windows RAS only |
| SSTP successful connection | NOT RUN | unavailable | Windows RAS only |
| OpenVPN successful connection | unavailable | unavailable | no backend integrated |
| WireGuard successful connection | unavailable | unavailable | no backend integrated |
| SoftEther successful connection | unavailable | unavailable | no backend integrated |
| Verified disconnect/restoration | NOT RUN | NOT RUN | requires route/DNS snapshots |
| Full tunnel IPv4/IPv6 | NOT RUN | NOT RUN | source accepts full mode only |
| Per-app split tunnel | unavailable | unavailable | no native enforcement |
| Domain routing | unavailable | unavailable | no classifier/proxy |
| IP/CIDR routing | unavailable | unavailable | no native enforcement |
| DNS leak protection | unavailable | unavailable | not advertised by native backend |
| Kill switch | unavailable | unavailable | non-disabled policy is rejected |
| Reconnection/network change | NOT RUN | NOT RUN | no pass claim |
| Crash/reboot cleanup | NOT RUN | NOT RUN | device lab required |
| VPN Gate compatible connection | NOT RUN | NOT RUN | volunteer servers are not public-CI test targets |

## Why the baseline results were corrected

The previous report called a profile round-trip and other Dart tests PASS even though no Dart SDK was available and one test was logically impossible. It also described incomplete WFP/Wintun paths as real implementations. This report removes those unsupported claims.

## CI reports

`.github/workflows/ci.yml` creates separate artifacts for:

1. repository/static policy,
2. Flutter analysis/tests,
3. Android native build,
4. Windows native build.

The real-device workflow remains intentionally disabled until an isolated self-hosted lab and test harness exist; it cannot emit a fake connectivity pass.
