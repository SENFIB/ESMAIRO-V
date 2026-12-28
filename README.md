# ESMAIRO V

Cross-platform Flutter VPN client under active engineering for Windows 10/11 x64 and Android 8+.

> **Current release status: not production-ready.** Unsupported protocols fail closed. Hosted [CI 52261918784](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52261918784) passed repository contracts, Flutter analysis/tests, Android debug/JVM tests, and Windows native build for `e61c4bd`; unsigned [release run 52262716100](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52262716100) produced APK/AAB/ZIP/MSI/SBOM candidates and passed hosted MSI install/uninstall for that commit. OpenVPN requires a separately installed authorized engine. No transport, route, firewall, DNS, or leak behavior is `DEVICE VERIFIED`, and production signatures are unavailable. Fresh artifact IDs and archive SHA-256 digests are recorded in `docs/RELEASE_NOTES.md`.

## Current capabilities

- Versioned Flutter/Kotlin/C++ platform interface with structured errors.
- Formal connection lifecycle; only native verification may emit `connected`.
- Unified profiles with OS-backed secret references and legacy-secret migration.
- Dedicated VPN Gate discovery/manual/saved-profile flow.
- Atomic VPN Gate default names (`VPN 1`, `VPN 2`, lowest unused positive number).
- Official VPN Gate CSV parsing without a proprietary API.
- Pure Dart priority resolver and validation for app/domain/IPv4/IPv6/CIDR/range rules.
- Persian locale and RTL by default with localized primary feature flows; English switch available.
- Windows native backend: RAS for L2TP/IPsec, IKEv2 EAP, and SSTP, with full/split/bypass domain and IP/CIDR/range route-table policy; OpenVPN Community is detected at runtime and driven through its real process/tunnel verification when installed.
- Android native backends: official WireGuard GoBackend on Android 8/API 26+, platform IKEv2 on Android 11/API 30+, and the external OpenVPN for Android AIDL adapter when that authorized app is installed.
- OpenVPN adapters are external-dependency adapters, not bundled packet engines; missing dependencies and unsupported Always-on/route/DNS combinations fail closed with accurate errors.
- Android WireGuard application allow/exclude rules and genuine per-tunnel transfer counters; connected state waits for a current-attempt handshake.
- Windows persistent dual-stack WFP strict/unexpected-disconnect protection and bounded classic DNS port-53 egress control.
- Android protection gate for user-enabled system Always-on VPN lockdown, restricted to full tunnels without direct exceptions.
- Unsigned Android APK/AAB and Windows ZIP/WiX MSI release candidates, checksums, CycloneDX SBOM, and hosted clean MSI lifecycle validation.

## Not yet available

- SoftEther packet transports and Windows WireGuard. OpenVPN is available only through the external-dependency adapters described above; its real authentication, traffic, route, and recovery behavior remains `NOT VERIFIED` without an authorized engine/server/device lab.
- Windows per-application routing, Android domain routing, and Android IKEv2 policy routes. Windows domain rules use a connect-time DNS snapshot, not dynamic hostname/flow classification.
- DoH/DoT/private-resolver protection and real-device leak/crash/reboot proof; Windows protection currently covers WFP egress and classic TCP/UDP DNS only.
- Production signing, upgrade/downgrade validation, and the real-device matrix.

The UI does not silently replace any of these with another protocol.

## Repository map

- `app/lib/core` — profile/routing/lifecycle/error domain models.
- `app/lib/data` — secure profile repository, VPN Gate discovery, native bridge.
- `app/lib/features` — dashboard, profiles, VPN Gate, routing, DNS/settings, logs.
- `app/android` — Kotlin IKEv2, WireGuard, and external OpenVPN adapters.
- `native/windows` — Windows RAS engine and Flutter plugin.
- `app/windows` — standard Flutter Windows runner and native build wiring.
- `docs` — audit, roadmap, and compatibility source of truth.
- `.github/workflows` — separate Flutter, Android, Windows, and static reports.

## Build

Prerequisites: Flutter 3.24.5, Java 17 + Android SDK for Android, and Visual Studio 2022 with Windows SDK for Windows.

```bash
cd app
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
# on Windows:
flutter build windows --debug
```

The official Gradle 8.3 wrapper and `app/pubspec.lock` are committed; CI enforces the locked Flutter dependency graph. Production release still requires signing identities, authorized device validation, and upgrade/security/provenance review.

## Documentation

- [Engineering audit](docs/ENGINEERING_AUDIT.md)
- [Implementation roadmap](docs/IMPLEMENTATION_ROADMAP.md)
- [Platform compatibility](docs/PLATFORM_COMPATIBILITY.md)
- [Architecture](ARCHITECTURE.md)
- [Executed test report](docs/TEST_REPORT.md)
- [Android native backend](docs/ANDROID_NATIVE.md)
- [VPN Gate integration](docs/VPN_GATE.md)
- [Security model](docs/SECURITY.md)
- [Build and release guide](docs/BUILD_AND_RELEASE.md)
- [Unsigned release-candidate notes](docs/RELEASE_NOTES.md)
- [Persian user guide](docs/USER_GUIDE_FA.md)
- [Third-party notices](docs/THIRD_PARTY_NOTICES.md)

## License

MIT for ESMAIRO V source. Future protocol engines require their own license review and notices before distribution.
