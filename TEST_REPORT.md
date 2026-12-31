# ESMAIRO-V — Test & Validation Report

> **Mandate:** never mark a test PASS without real execution. Automated build success is
> reported separately from physical-device and real-VPN validation.

## Current code validation

The executable IKEv2 changes were validated at commit `17b4351`. CI run `53023227444`
(push) and run `53023234085` (pull request) both passed all four required jobs: Go
request tests and Windows cross-compile, Flutter analyze/unit tests, Android unit
tests/APK, and Windows Flutter build/installer. The final same-commit release publication
job was skipped. These runs do not certify a physical device, real server, live DNS, or
endpoint traffic.

| Area | Result | Evidence / limitation |
|---|---|---|
| Go request and RAS synthetic tests | ✅ PASS locally and in CI | Local `go test ./`, `go test -race ./`, and `go vet ./` passed with Go 1.27.5; CI run `53023227444` also passed at `17b4351`. Synthetic tests are not Windows RAS execution. |
| Windows cross-compile | ✅ PASS in CI | CI run `53023227444` at `17b4351`; the local cross-build had been blocked by unavailable module downloads. |
| Flutter analyze and unit tests | ✅ PASS in CI | CI runs `53023227444` and `53023234085` at `17b4351`. |
| Android unit tests and APK | ✅ PASS in CI | CI runs `53023227444` and `53023234085` at `17b4351`; this includes Kotlin/Java compilation and unit tests, not a physical-device tunnel test. |
| Windows Flutter build and installer | ✅ PASS in CI | CI runs `53023227444` and `53023234085` at `17b4351`; MSI/installer checks passed, but no public release was published. |
| Physical Android/Windows device test | ⛔ NOT TESTED | No physical device, emulator, administrator VPN setup, or real VPN server was available. |
| Real WireGuard endpoint traffic | ⛔ NOT TESTED | Native code is present, but a real handshake and endpoint traffic have not been verified. |
| Real IKEv2 endpoint traffic and DNS | ⛔ NOT TESTED | No Android strongSwan server session, Windows RAS session, traffic capture, or live DNS resolver test has been performed. |

## Protocol capability matrix

“Implemented” means an ESMAIRO-V native engine is registered. “Operational” additionally
requires real endpoint traffic verification on the exact protocol/platform cell. An OS
backend or a third-party product name alone is not an implemented engine.

| Protocol | Android | Windows |
|---|---|---|
| WireGuard | Native engine implemented; endpoint traffic NOT TESTED | Native engine implemented; endpoint traffic NOT TESTED |
| OpenVPN | BLOCKED: OpenVPN 3 Core/native Android adapter is not bundled | BLOCKED: OpenVPN 3 Core/native Windows adapter is not bundled |
| IKEv2 | Native strongSwan adapter implemented, including its existing EAP paths; endpoint traffic NOT TESTED | Native Windows RAS **PSK attempt** implemented; EAP-MSCHAPv2 and other non-PSK methods are rejected before connection; endpoint traffic and RAS-applied DNS NOT TESTED |
| L2TP/IPsec | BLOCKED: no official strongSwan L2TP client/adapter registered | BLOCKED: no ESMAIRO-V VPNv2 adapter registered |
| SSTP | BLOCKED: no official maintained client/adapter registered | BLOCKED: no official maintained client/adapter registered |
| SoftEther | BLOCKED: no stable official native client/adapter integrated | BLOCKED: official client/native adapter is not integrated |
| V2Ray-compatible | BLOCKED: Xray-core TUN adapter is not registered | BLOCKED: Xray-core TUN adapter is not registered |
| Windows built-in | NOT APPLICABLE | BLOCKED: no ESMAIRO-V VPNv2 adapter registered |

The About page exposes this matrix per platform and includes Persian technical blockers.
Unsupported requests are rejected before a native attempt and do not create fake History
rows or Connected states.

## IKEv2 implementation and validation boundary

- **Windows:** PSK is stored through the RAS PSK credential mask and is not duplicated
  into ordinary dial-parameter username/password fields. EAP-MSCHAPv2 is rejected rather
  than attempting an incomplete identity/dial flow. This is a fail-closed implementation
  decision, not a claim that Windows RAS inherently lacks EAP-MSCHAPv2 support.
- **Windows DNS:** custom servers are placed in the RAS phone-book entry before dialing.
  The redundant post-connect interface `SetDNS` rewrite was removed because the available
  API cannot restore the complete prior DNS configuration, including search domains.
  RAS-entry acceptance is not proof that the live resolver uses those servers.
- **Android:** the existing EAP behavior is intentionally unchanged. Application selection
  now keeps VPN and direct-bypass applications separate, and terminal errors cannot be
  cleared by a stale `CONNECTED` callback.
- **Connected state:** a native `Connected` event is not inferred from a method response,
  a started service, or a successful dial. It still does not certify real traffic.
- **RAS layouts:** synthetic pack(4) tests are not Windows ABI certification or a live-RAS
  test. The earlier status endpoint layout remains unverified.

## Required device validation before an operational claim

1. Install a CI-built APK/MSI on physical Android and Windows devices.
2. Configure test WireGuard and IKEv2 endpoints; verify cryptographic handshakes,
   routes, DNS, disconnect/reconnect, and no leftover routes or RAS entries.
3. Repeat full-tunnel, supported split-route, Kill Switch, network-change and app
   closure checks on both platforms. For Windows IKEv2, verify PSK success/failure,
   explicit rejection of EAP configurations, cancellation, cleanup errors, and the
   standard UDP/500 limitation. Verify actual RAS-applied DNS with a resolver query.
4. Record actual results in this report before changing any protocol to `operational`.

## Older CI evidence and artifacts

- CI runs `53016382472` and `53016390736` passed the four required jobs at commit
  `a502e0a`; final publish jobs were skipped. They predate the current edits.
- Earlier run `53014432453` at commit `daaee2e` passed Go request/RAS tests, Windows
  cross-compilation, Flutter build/tests, Android build/tests, and Windows MSI/installer
  scenarios. It is historical evidence only.
- Baseline raw artifacts remain `ESMAIRO-V-Portable.zip` SHA256
  `DA888841A3C7C4E77EF8557DA946EB9B639733726A587759F9746088BB9A62A5` and
  `ESMAIRO-V-Setup.msi` SHA256
  `4E4E229272D68F24DE7C82157DF4E110DA3F77A221CBA97A704882E4E585E999`.
  Neither is a newly published release.

No release publication, merge, device/server verification, DNS verification, or real
traffic verification is claimed by this report. CI artifacts are not automatically a
public release.
