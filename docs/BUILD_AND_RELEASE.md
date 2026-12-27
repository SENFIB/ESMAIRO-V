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

[GitHub Actions source run 52163461798](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52163461798) passed repository contracts, Flutter analysis/tests, Android debug/JVM tests, and Windows debug/CTest for commit `d7f0fa3`.

[GitHub Actions release-candidate run 52163973546](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52163973546) completed release analysis/tests, Android APK/AAB/SBOM generation, Windows Release/CTest/ZIP/MSI generation, clean-host recovery, and silent MSI install/uninstall for the same commit.

| Artifact | ID | Stored bytes | Actions archive SHA-256 |
|---|---:|---:|---|
| `ESMAIRO-V-android-unsigned` | `17997766979` | 56,252,378 | `3826e480becf6b2cbe1ad02d0a67ef67834f305d993c753664adfdfe7f58b830` |
| `ESMAIRO-V-windows-x64-unsigned` | `17997218789` | 21,760,588 | `efe9557cd243934e128931c6d963915973b55a93dae311c818abf139a4c5fcc5` |
| `ESMAIRO-V-sbom` | `17997756669` | 8,401 | `ba945f01cae1f55653d74e30ace44f10490573adaa57f2dbd06cbe6351f3c8a0` |
| `windows-msi-validation-logs` | `17997683137` | 26,721 | `437772a9c88bffe60da13cd4a99ae331ffb72b2efbf6278a41eaabc9ce8c3be6` |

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

Until these gates pass, packages must remain labeled unsigned release candidates, not production-ready. Candidate-specific changes, install/removal instructions, artifact links, and known limitations are recorded in `docs/RELEASE_NOTES.md`.
