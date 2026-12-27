# Build and Release Guide

## Pinned toolchain

- Flutter 3.24.5 stable (bundled Dart)
- Java 17
- Android Gradle Plugin 8.1.0 / Kotlin 1.9.22 / Gradle wrapper 8.3
- Windows Server 2022 / Visual Studio 2022 / MSVC / Windows SDK / WiX 3.14

`app/pubspec.lock`, the Gradle wrapper, and GitHub Actions are committed and pinned. CI uses `--enforce-lockfile`. Dependency/action updates require separate review.

## Verification commands

```bash
python3 scripts/verify_repository.py
python3 scripts/splittunnel_engine.py

cd app
flutter pub get --enforce-lockfile
flutter analyze
flutter test --reporter expanded
flutter build apk --debug
cd android && ./gradlew testDebugUnitTest --no-daemon
```

Windows Developer PowerShell:

```powershell
cd app
flutter config --enable-windows-desktop
flutter pub get --enforce-lockfile
flutter build windows --debug
ctest --test-dir build/windows/x64 -C Debug --output-on-failure --no-tests=error
```

A build or host unit test does not establish connectivity.

## Android release candidate

Signing is read only from environment variables:

- `ESMAIRO_ANDROID_KEYSTORE`
- `ESMAIRO_ANDROID_STORE_PASSWORD`
- `ESMAIRO_ANDROID_KEY_ALIAS`
- `ESMAIRO_ANDROID_KEY_PASSWORD`

Never commit signing material. Without all four values, the workflow emits explicitly unsigned APK/AAB candidates. Production additionally requires organization ownership, Play signing/policy review, version finalization, and device validation.

```bash
cd app
flutter build apk --release
flutter build appbundle --release
```

## Windows release candidate

`.github/workflows/release-candidate.yml` performs:

1. Windows Release build and all CTest suites;
2. clean-host execution of `esmairo_v_cleanup.exe` to prove idempotent recovery;
3. unsigned portable ZIP creation;
4. WiX harvesting/linking of a per-machine x64 MSI;
5. silent MSI install with verbose log;
6. verification that the cleanup utility was deployed;
7. silent uninstall and verification that it was removed;
8. SHA-256 manifest generation and artifact upload.

Equivalent build/test commands are:

```powershell
cd app
flutter build windows --release
ctest --test-dir build/windows/x64 -C Release --output-on-failure --no-tests=error
```

The MSI schedules the elevated cleanup utility before file removal so owned RAS/routes/WFP recovery runs while binaries still exist. Hosted clean install/uninstall is `TEST VERIFIED`; upgrade/downgrade, active-policy uninstall, reboot, rollback, SmartScreen, and clean Windows 10/11 device matrices remain `BLOCKED`.

`packaging/windows/Sign-Artifacts.ps1` is signing preparation only. Production requires an organization-owned Authenticode certificate/timestamp policy and signature verification.

## Successful current release evidence

[GitHub Actions run 52160388747](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52160388747) completed for commit `860127c`.

| Artifact | ID | Stored bytes | Actions archive SHA-256 |
|---|---:|---:|---|
| `ESMAIRO-V-android-unsigned` | `17996468092` | 56,249,527 | `b1ece2dbdecdc03b4635863ad26deb5bef5d42de3d516d58143dfafaccb68a30` |
| `ESMAIRO-V-windows-x64-unsigned` | `17995989657` | 21,764,108 | `c1d0a02e58b7c27e24384c4b5160ae738bc120a0d5c6bd88810afb8ed8833c7d` |
| `ESMAIRO-V-sbom` | `17996731621` | 8,401 | `e7bf572f49e700a08c368e88e5185955f7cd59b56217e7aa66ac98802aaeac21` |
| `windows-msi-validation-logs` | `17995869958` | 26,690 | `9970bcfb358268167b8cd3afdbae2a5be743977736a077934015fa103cd5cb36` |

The archive digest is GitHub Actions' artifact-archive digest; package payloads carry their own `SHA256SUMS.txt`. These outputs are unsigned and not production releases.

## Signing preparation

Windows:

```powershell
./packaging/windows/Sign-Artifacts.ps1 `
  -InputDirectory ./release/windows `
  -CertificateThumbprint '<organization certificate thumbprint>' `
  -TimestampUrl '<approved RFC3161 timestamp URL>'
```

Android signing values must be injected by a protected release environment. The workflow must then verify signatures before publication. Signing identity, secrets, and timestamp service are `BLOCKED` in this environment.

## Production release checklist

1. Required capabilities have intended evidence; critical behavior is not merely compiled.
2. Authorized endpoint/device matrix, route/DNS/leak/crash/reboot evidence, and restoration snapshots are archived.
3. Versions/changelog and Android/Windows package metadata match.
4. APK/AAB, EXE/DLL, and MSI are signed and independently verified.
5. Upgrade/downgrade/rollback/uninstall and active-policy recovery pass on clean Windows 10/11.
6. SBOM, checksums, signatures, provenance, vulnerability triage, notices, and rollback instructions are retained.
7. Persian RTL/English accessibility and manual device review pass.
8. Security reporting, privacy disclosure, support lifecycle, and dependency ownership are published.

Until these gates pass, packages must remain labeled unsigned release candidates, not production-ready.
