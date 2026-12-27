# ESMAIRO V

Cross-platform Flutter VPN client under active engineering for Windows 10/11 x64 and Android 8+.

> **Current release status: not production-ready.** The repository refuses unsupported protocols and removes the previous false connection paths. Windows RAS, Windows domain/IP route policy, Android platform IKEv2, and Android WireGuard builds pass hosted CI; deterministic host tests cover their policy/lifecycle logic, but no native transport or route policy has real-device connectivity evidence.

## Current capabilities

- Versioned Flutter/Kotlin/C++ platform interface with structured errors.
- Formal connection lifecycle; only native verification may emit `connected`.
- Unified profiles with OS-backed secret references and legacy-secret migration.
- Dedicated VPN Gate discovery/manual/saved-profile flow.
- Atomic VPN Gate default names (`VPN 1`, `VPN 2`, lowest unused positive number).
- Official VPN Gate CSV parsing without a proprietary API.
- Pure Dart priority resolver and validation for app/domain/IPv4/IPv6/CIDR/range rules.
- Persian locale and RTL by default with localized primary feature flows; English switch available.
- Windows native backend: RAS for L2TP/IPsec, IKEv2 EAP, and SSTP, with full/split/bypass domain and IP/CIDR/range route-table policy.
- Android native backends: official WireGuard GoBackend on Android 8/API 26+ and platform IKEv2 on Android 11/API 30+.
- Android WireGuard application allow/exclude rules and genuine per-tunnel transfer counters; connected state waits for a WireGuard handshake.

## Not yet available

- OpenVPN and SoftEther packet transports, plus Windows WireGuard.
- Windows per-application routing and Android domain/IP policy enforcement. Windows domain rules currently use a connect-time DNS snapshot, not dynamic hostname/flow classification.
- Audited DNS leak protection and kill switch.
- Production signing, installer, and completed real-device matrix.

The UI does not silently replace any of these with another protocol.

## Repository map

- `app/lib/core` — profile/routing/lifecycle/error domain models.
- `app/lib/data` — secure profile repository, VPN Gate discovery, native bridge.
- `app/lib/features` — dashboard, profiles, VPN Gate, routing, DNS/settings, logs.
- `app/android` — Kotlin platform IKEv2 integration.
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

The official Gradle 8.3 wrapper and `app/pubspec.lock` are committed; CI enforces the locked Flutter dependency graph. Production release still requires signing identities, device validation, and installer/package review.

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
- [Persian user guide](docs/USER_GUIDE_FA.md)
- [Third-party notices](docs/THIRD_PARTY_NOTICES.md)

## License

MIT for ESMAIRO V source. Future protocol engines require their own license review and notices before distribution.
