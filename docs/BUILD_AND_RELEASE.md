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
2. اجرای واقعی portable EXE تا first-frame main interface با startup marker و deadline؛
3. clean-host execution of `esmairo_v_cleanup.exe` to prove idempotent recovery;
4. unsigned portable ZIP creation;
5. WiX harvesting/linking of a per-machine x64 MSI همراه `WixUI_InstallDir`؛
6. silent MSI install with verbose log و کنترل exit code؛
7. کنترل deployment فایل اصلی، cleanup utility و Start Menu shortcut؛
8. اجرای واقعی `%ProgramFiles%\ESMAIRO V\esmairo_v.exe` تا first-frame marker؛
9. silent uninstall و بررسی حذف EXE/cleanup/shortcut؛
10. SHA-256 manifest generation and artifact upload.

Equivalent build/test commands are:

```powershell
cd app
flutter build windows --release
ctest --test-dir build/windows/x64 -C Release --output-on-failure --no-tests=error
```

The MSI schedules the elevated cleanup utility before file removal so owned RAS/routes/WFP recovery runs while binaries still exist. نصب، اجرای executable واقعاً نصب‌شده، startup marker، shortcut، حذف و نبود residue در run `52244693155` برابر `TEST VERIFIED` است؛ upgrade/downgrade، active-policy uninstall، reboot، rollback، SmartScreen و clean Windows 10/11 device matrices همچنان `BLOCKED` هستند.

`packaging/windows/Sign-Artifacts.ps1` is signing preparation only. Production requires an organization-owned Authenticode certificate/timestamp policy and signature verification.

## Evidence نامزد جاری

نامزد تاریخی بسته‌بندی‌شده `2b19f8b919c2c4d6653fc6b8d5cca5c59e3f824d` است. [source run 52244691061](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52244691061) و [release run 52244693155](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52244693155) موفق‌اند. **Addendum 2026-12-27:** [source run 52261918784](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52261918784) و [unsigned release run 52262716100](https://github.com/SENFIB/ESMAIRO-V/actions/runs/52262716100) برای commit `e61c4bd4cc7453e02bfb806806ee4dddee6a3489` موفق‌اند. ID، direct link، stored bytes و Actions archive SHA-256 تازه برای همین commit در `RELEASE_NOTES.md` ثبت شده‌اند؛ این artifacts به commit بعدی فقط مستندات نسبت داده نمی‌شوند. package payloadها `SHA256SUMS.txt` داخلی دارند. تمام خروجی‌ها unsigned و غیر production هستند و connectivity واقعی دستگاه/سرور `NOT VERIFIED` است.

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
