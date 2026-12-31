# ESMAIRO-V — Test & Validation Report

> **Mandate:** never mark a test PASS without real execution. Automated build success is
> reported separately from physical-device and real-VPN validation.

## Current validation status

| Area | Result | Evidence / limitation |
|---|---|---|
| Go engine capability/lifecycle and request tests | ✅ PASS in CI | CI run `53014432453`, commit `daaee2e`: `native/engines` tests plus `native/windows/wghelper` request/RAS tests and Windows cross-compile passed. |
| Flutter analyze and unit tests | ✅ PASS in CI | CI run `53014432453`, commit `daaee2e`: `flutter analyze` and the full `flutter test` suite passed, including History, capability, localization, and secret-masking tests. |
| Android unit tests and APK | ✅ PASS in CI | CI run `53014432453`: Android unit tests, Kotlin endpoint tests, JNI/Java compilation, and release APK build passed. |
| Windows Flutter build, MSI and Portable ZIP | ✅ PASS in CI | CI run `53014432453`: Windows release build, native helper tests, MSI/ZIP packaging and installer smoke tests passed. |
| Protocol selection and persistence UI tests | ✅ PASS in CI | Same run: selection, create/edit/reopen/delete, form switching, Android/Windows differences, dashboard Connect gating and no-fake-Connected/History checks passed. |
| Physical Android/Windows device test | ⛔ NOT TESTED | No device, emulator, administrator VPN setup or real VPN server was available. |
| Real WireGuard endpoint traffic | ⛔ NOT TESTED | Native code is present, but a real handshake and endpoint traffic have not been verified. |
| OpenVPN / other audited protocols | ⛔ CONFIGURATION ONLY | Forms and secure settings can be saved and reopened; no native engine or operational tunnel is claimed. |
| IKEv2 native integration | ✅ IMPLEMENTED; ⛔ TRAFFIC NOT TESTED | Android strongSwan and Windows RAS backends compile and their automated tests pass; no physical-device/server tunnel or live-DNS verification has occurred. |

The validation rows above identify the exact CI run and commit. They are not a
physical-device or real-VPN certification. No new public Release is claimed by this
report; CI artifacts are not automatically a public release.

## Protocol capability matrix

“Implemented” means an ESMAIRO-V native engine is registered. “Operational” additionally
requires real endpoint traffic verification on the exact protocol/platform cell. An OS
backend or a third-party product name alone is not an implemented engine.

| Protocol | Android | Windows |
|---|---|---|
| WireGuard | Native engine implemented; endpoint traffic NOT TESTED | Native engine implemented; endpoint traffic NOT TESTED |
| OpenVPN | BLOCKED: OpenVPN 3 Core/native Android adapter is not bundled | BLOCKED: OpenVPN 3 Core/native Windows adapter is not bundled |
| IKEv2 | Native strongSwan adapter implemented; endpoint traffic NOT TESTED | Native Windows RAS adapter implemented; endpoint traffic NOT TESTED |
| L2TP/IPsec | BLOCKED: no official strongSwan L2TP client/adapter registered | BLOCKED: no ESMAIRO-V VPNv2 adapter registered |
| SSTP | BLOCKED: no official maintained client/adapter registered | BLOCKED: no ESMAIRO-V VPNv2 adapter registered |
| SoftEther | BLOCKED: no stable official native client/adapter integrated | BLOCKED: official client/native adapter is not integrated |
| V2Ray-compatible | BLOCKED: Xray-core TUN adapter is not registered | BLOCKED: Xray-core TUN adapter is not registered |
| Windows built-in | NOT APPLICABLE | BLOCKED: no ESMAIRO-V VPNv2 adapter registered |

The About page exposes this matrix per platform and includes Persian technical blockers.
Unsupported requests are rejected before a native attempt and do not create fake History
rows or Connected states.

## Protocol selection and persistence fix

The root cause was a conflation of configuration availability with connection-engine
availability: capability-disabled dropdown items, save-time engine rejection,
blocker-only non-WireGuard forms, unconditional WireGuard validation/configuration,
and silent fallback to `builtIn` for unknown or missing `vpnType` values.

The fix keeps stable `protocolId` values and per-protocol settings separate from
native engine support. Every listed protocol has an editable form and secure
persistence for reopening/editing; protocol switching clears obsolete typed
configuration. Connections and dashboard actions still use the platform capability
matrix, and unsupported requests are rejected before native IPC or History creation.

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

These tests passed in the full Flutter job of CI run `53014432453` on commit
`daaee2e`; the result was read from the completed job, not inferred from the presence
of the test files.

## Previously executed portable logic checks

- `scripts/splittunnel_engine.py` reference checks passed for full/split/bypass modes,
  app and domain matching, CIDR containment, IPv6 and priority resolution.
- CI run `53014432453`: `native/windows/wghelper` request/RAS tests, Windows
  cross-compile, and `native/engines` tests passed.
- `git diff --check` passed locally after the edits.
- The final authoring sandbox did not provide local Flutter/Dart or Go executables;
  no additional local execution is claimed beyond the commands actually run.

## Known limitations

1. No physical device, emulator, real VPN server, Windows administrator session or
   endpoint traffic capture was available in the authoring sandbox.
2. WireGuard and IKEv2 are implemented but not claimed operational until real
   handshakes and endpoint tests pass on Android and Windows.
3. OpenVPN, L2TP/IPsec, SSTP, SoftEther, V2Ray and built-in Windows VPN are not
   operational in this build. Their configurations can be saved and reopened, but no
   successful tunnel is claimed and Connect actions remain blocked. IKEv2 Connect
   actions are enabled for its native backends, with verification still pending.
4. Domain rules and several split-routing combinations remain rejected by the native
   planners; the pure Dart resolver does not imply OS enforcement.
5. CI builds and installer smoke tests do not replace real-device and real-server tests.

## IKEv2 validation boundary

The CI evidence covers Kotlin endpoint parsing, Android unit tests, Java/JNI and
APK compilation, Go request/RAS layout tests, Windows cross-compilation, and the
Windows Flutter/installer build. The RAS layout probes use synthetic pack(4)
structures; they are not a Windows ABI or live-RAS certification. No physical
Android device, Windows RAS session, IKEv2 server, traffic capture, or live DNS
resolver test has been performed.

## Required device validation before an operational claim

1. Install the CI-built APK/MSI on physical Android and Windows devices.
2. Configure test WireGuard and IKEv2 endpoints; verify cryptographic handshakes,
   routes, DNS, disconnect/reconnect, and no leftover routes or RAS entries.
3. Repeat the full tunnel, supported split-route, Kill Switch, network-change and app
   closure checks on both platforms. For Windows IKEv2, also verify cancellation,
   cleanup errors, EAP/PSK authentication, and the standard UDP/500 limitation.
4. Record actual results in this report before changing any protocol to `operational`.
