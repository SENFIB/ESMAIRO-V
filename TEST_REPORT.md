# ESMAIRO-V — Test & Validation Report

> **Mandate:** never mark a test PASS without real execution. Automated build success is
> reported separately from physical-device and real-VPN validation.

## Current validation status

| Area | Result | Evidence / limitation |
|---|---|---|
| Go engine capability and lifecycle tests | ✅ PASS (executed locally) | `native/engines`: `go test ./...` passed after the capability-matrix update. |
| Go request tests and Windows cross-compile | ✅ PASS in CI | CI run `52955027498`, commit `b2493d3`: request tests, engine tests and Windows cross-compile passed. |
| Flutter analyze and unit tests | ✅ PASS in CI | CI run `52955027498`, commit `b2493d3`: `flutter analyze` and `flutter test` both passed, including History and capability tests. |
| Android unit tests and APK | ✅ PASS in CI | CI run `52955027498`: Android unit tests and release APK build passed. |
| Windows Flutter build, MSI and Portable ZIP | ✅ PASS in CI | CI run `52955027498`: Windows release build, MSI packaging, Portable ZIP packaging and installer smoke tests passed. |
| Physical Android/Windows device test | ⛔ NOT TESTED | No device, emulator, administrator VPN setup or real VPN server was available. |
| Real WireGuard endpoint traffic | ⛔ NOT TESTED | Native code is present, but a real handshake and endpoint traffic have not been verified. |
| OpenVPN / IKEv2 / other audited protocols | ⛔ BLOCKED | No real ESMAIRO-V adapter is integrated; the UI and native parsers reject them honestly. |

The release-enabled workflow must be run on the commit containing this report. No
release asset from the earlier validation commit `b2493d3` is claimed by this report;
the final run and its public Release URLs are reported separately.

## Protocol capability matrix

“Implemented” means an ESMAIRO-V native engine is registered. “Operational” additionally
requires real endpoint traffic verification on the exact protocol/platform cell. An OS
backend or a third-party product name alone is not an implemented engine.

| Protocol | Android | Windows |
|---|---|---|
| WireGuard | Native engine implemented; endpoint traffic NOT TESTED | Native engine implemented; endpoint traffic NOT TESTED |
| OpenVPN | BLOCKED: OpenVPN 3 Core/native Android adapter is not bundled | BLOCKED: OpenVPN 3 Core/native Windows adapter is not bundled |
| IKEv2 | BLOCKED: strongSwan/native adapter is not integrated | BLOCKED: VPNv2/strongSwan adapter is not integrated |
| L2TP/IPsec | BLOCKED: no official strongSwan L2TP client/adapter registered | BLOCKED: no ESMAIRO-V VPNv2 adapter registered |
| SSTP | BLOCKED: no official maintained client/adapter registered | BLOCKED: no ESMAIRO-V VPNv2 adapter registered |
| SoftEther | BLOCKED: no stable official native client/adapter integrated | BLOCKED: official client/native adapter is not integrated |
| V2Ray-compatible | BLOCKED: Xray-core TUN adapter is not registered | BLOCKED: Xray-core TUN adapter is not registered |
| Windows built-in | NOT APPLICABLE | BLOCKED: no ESMAIRO-V VPNv2 adapter registered |

The About page exposes this matrix per platform and includes Persian technical blockers.
Unsupported requests are rejected before a native attempt and do not create fake History
rows or Connected states.

## History implementation checks

Automated tests were added for:

- JSON round-trip, duration calculation and secret masking;
- terminal-session persistence across a new `HistoryStore` instance;
- restart marking stale active sessions `interrupted`, never `connected`;
- canonical search/result/protocol/platform filters and persistent clearing;
- native connected/disconnected event recording without inferring Connected from a
  successful bridge response;
- unsupported protocol rejection without a native call or History row;
- History page search, filtering, confirmed clearing and Persian RTL rendering.

These tests passed in CI run `52955027498` on commit `b2493d3`; the result was read
from the completed Flutter job, not inferred from the presence of the test files.

## Previously executed portable logic checks

- `scripts/splittunnel_engine.py` reference checks passed for full/split/bypass modes,
  app and domain matching, CIDR containment, IPv6 and priority resolution.
- `native/windows/wghelper`: `go test ./` passed locally and in CI.
- `native/engines`: `go test ./...` passed locally and in CI.
- `git diff --check` passed locally after the edits.

## Known limitations

1. No physical device, emulator, real VPN server, Windows administrator session or
   endpoint traffic capture was available in the authoring sandbox.
2. WireGuard is implemented but not claimed operational until a real handshake and
   endpoint test pass on Android and Windows.
3. OpenVPN, IKEv2, L2TP/IPsec, SSTP, SoftEther, V2Ray and built-in Windows VPN are not
   operational in this build. Their forms/options cannot produce a successful tunnel.
4. Domain rules and several split-routing combinations remain rejected by the native
   planners; the pure Dart resolver does not imply OS enforcement.
5. CI builds and installer smoke tests do not replace real-device and real-server tests.

## Required device validation before an operational claim

1. Install the CI-built APK/MSI on physical Android and Windows devices.
2. Configure a test WireGuard endpoint and verify a cryptographic handshake, routes,
   DNS, disconnect/reconnect and no leftover routes.
3. Repeat the full tunnel, supported split-route, Kill Switch, network-change and app
   closure checks on both platforms.
4. Record actual results in this report before changing any protocol to `operational`.
