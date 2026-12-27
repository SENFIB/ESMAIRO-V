# ESMAIRO V Unsigned Release-Candidate Notes

**Candidate date:** 2026-12-27  
**Release workflow:** [GitHub Actions 52163973546](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52163973546)  
**Packaged code commit:** `d7f0fa39b3ad7af770dca60aa2e923a68322da16`

## Status

This is an **unsigned engineering release candidate**, not a production release. Native code, deterministic host tests, release builds, package generation, and clean hosted MSI install/uninstall are `BUILD VERIFIED` or `TEST VERIFIED` as recorded in `TEST_REPORT.md`. Connectivity, traffic routing, DNS/leak behavior, recovery on physical devices, upgrade paths, and signing remain `BLOCKED`. Nothing is `DEVICE VERIFIED`.

## Implemented in this candidate

- Windows RAS transports for IKEv2 EAP, L2TP/IPsec PSK, and SSTP, with real RAS status/counters and bounded reconnect.
- Windows dual-stack host/CIDR/range routes and connect-time A/AAAA domain snapshots for full, split, and bypass modes.
- Persistent owned WFP strict/unexpected-disconnect protection and classic TCP/UDP port-53 egress protection.
- Fail-closed Windows startup recovery that cleans stale owned routes/RAS entries before removing the persistent WFP barrier.
- Android WireGuard through the official GoBackend on API 26+, including app routing, bounded static dual-stack IP policy, handshake-gated state, counters, and bounded recovery.
- Android platform IKEv2 EAP/PSK full tunnel on API 30+; API 33+ corroborates VPN-network state with the calling app's `VpnProfileState` and rejects stale restored ownership.
- Fresh native capability negotiation before every connect, preventing stale Android lockdown capability from authorizing a protected connection.
- Secure secret references, rollback-safe profile mutations, stable profile IDs, lowest-unused `VPN N` naming, custom-name preservation, VPN Gate discovery/profile management, Persian RTL default, and English selection.
- Unsigned APK, AAB, Windows portable ZIP, per-machine WiX MSI, SHA-256 manifests, validation logs, and CycloneDX 1.5 SBOM.

## Installation and removal

### Windows x64

1. Download `ESMAIRO-V-windows-x64-unsigned` from the artifact link below and verify the Actions archive digest plus the included `SHA256SUMS.txt`.
2. Either extract the portable ZIP or run the MSI from an administrator account. The package is unsigned, so Windows publisher/reputation warnings are expected.
3. Disconnect any active tunnel before removal. Uninstall the MSI from Windows Installed Apps or with `msiexec /x <path-to-msi>`. The MSI runs the elevated owned-state cleanup utility before deleting files.

A silent clean install/uninstall passed on a disposable Windows Server 2022 runner. In-place upgrade/downgrade, rollback, active-tunnel uninstall, reboot, SmartScreen, and clean Windows 10/11 matrices are `BLOCKED`; do not treat this candidate as upgrade-safe.

### Android

1. Download `ESMAIRO-V-android-unsigned`, verify its archive digest and included checksums, and sideload the unsigned APK only on a test device that permits unknown-source installation.
2. The AAB is a bundle input for controlled testing/distribution tooling and is not directly installable.
3. Before uninstalling, disconnect, disable ESMAIRO V as Always-on VPN, and disable “Block connections without VPN” in Android VPN settings.

The APK/AAB compiled and host policy tests passed. Installation, permission flow, IKEv2/WireGuard connectivity, OEM background behavior, upgrade, and uninstall are not device-verified. A later signed build will not necessarily upgrade an unsigned build unless signing identities match.

## Artifact evidence

| Artifact | Direct Actions link | Stored bytes | Actions archive SHA-256 |
|---|---|---:|---|
| Android unsigned APK + AAB | [artifact 17997766979](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52163973546/artifacts/17997766979) | 56,252,378 | `3826e480becf6b2cbe1ad02d0a67ef67834f305d993c753664adfdfe7f58b830` |
| Windows x64 unsigned ZIP + MSI | [artifact 17997218789](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52163973546/artifacts/17997218789) | 21,760,588 | `efe9557cd243934e128931c6d963915973b55a93dae311c818abf139a4c5fcc5` |
| CycloneDX SBOM | [artifact 17997756669](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52163973546/artifacts/17997756669) | 8,401 | `ba945f01cae1f55653d74e30ace44f10490573adaa57f2dbd06cbe6351f3c8a0` |
| Windows MSI validation logs | [artifact 17997683137](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52163973546/artifacts/17997683137) | 26,721 | `437772a9c88bffe60da13cd4a99ae331ffb72b2efbf6278a41eaabc9ce8c3be6` |

Actions artifacts are retention-limited. Their archive digests describe GitHub's stored ZIP archives; verify the package payloads against the included checksum manifests after extraction.

## Explicit limitations

- Windows WireGuard, OpenVPN, SoftEther, and per-application forwarding: `NOT IMPLEMENTED`.
- Android OpenVPN, SoftEther, domain routing, platform-IKEv2 policy routes, and certificate/KeyChain authentication: `NOT IMPLEMENTED`.
- Dynamic Windows domain classification, custom Windows/IKEv2 DNS assignment, and DoH/DoT/private-resolver enforcement: `NOT IMPLEMENTED`.
- Real endpoint connectivity, public-IP and DNS/leak tests, crash/reboot/sleep/network-change recovery, MSI upgrade/active-tunnel uninstall, physical Windows/Android matrices, Authenticode, and production Android signing: `BLOCKED`.

See `PLATFORM_COMPATIBILITY.md`, `SECURITY.md`, `BUILD_AND_RELEASE.md`, and `TEST_REPORT.md` for the exact evidence boundary.
