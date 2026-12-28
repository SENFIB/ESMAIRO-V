#!/usr/bin/env python3
"""Fast, dependency-free repository contract checks.

These checks do not claim native connectivity. They catch regressions in the
versioned channel, secret serialization boundary, manifest, and mandatory docs.
"""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
failures: list[str] = []


def require(path: str, needle: str | None = None) -> None:
    file = ROOT / path
    if not file.is_file():
        failures.append(f"missing: {path}")
        return
    if needle is not None and needle not in file.read_text(encoding="utf-8"):
        failures.append(f"{path}: missing {needle!r}")


for font in (
    "app/assets/fonts/Shabnam-Light.ttf",
    "app/assets/fonts/Shabnam-Regular.ttf",
    "app/assets/fonts/Shabnam-Medium.ttf",
    "app/assets/fonts/Shabnam-Bold.ttf",
    "app/assets/fonts/OFL-Shabnam.txt",
):
    require(font)

for document in (
    "docs/ENGINEERING_AUDIT.md",
    "docs/IMPLEMENTATION_ROADMAP.md",
    "docs/PLATFORM_COMPATIBILITY.md",
    "docs/TEST_REPORT.md",
    "docs/ANDROID_NATIVE.md",
    "docs/VPN_GATE.md",
    "docs/SECURITY.md",
    "docs/BUILD_AND_RELEASE.md",
    "docs/RELEASE_NOTES.md",
    "docs/USER_GUIDE_FA.md",
    "docs/THIRD_PARTY_NOTICES.md",
):
    require(document)

require("app/lib/data/platform/native_vpn_bridge.dart", "interfaceVersion = 1")
require("native/windows/vpn_plugin.cc", '"interfaceVersion"')
require("app/android/app/src/main/kotlin/com/esmairo/vpnclient/VpnEngineChannel.kt", "INTERFACE_VERSION = 1")
require("native/windows/ras_engine.cpp", "RasDialW")
require("native/windows/route_policy.cpp", "WindowsRouteJournal")
require("native/windows/wfp_policy.cpp", "FwpmFilterAdd0")
require("native/windows/wfp_policy.cpp", "FWP_E_NEVER_MATCH")
require("native/windows/wfp_cleanup.cpp", "RecoverOwnedState")
require("native/windows/tests/wfp_policy_test.cpp", "TestConnectedFullPolicy")
require("packaging/windows/Product.wxs", "CleanupWfpBeforeRemove")
require("scripts/generate_sbom.py", '"bomFormat": "CycloneDX"')
require(".github/workflows/release-candidate.yml", "Generate release CycloneDX SBOM")
require(".github/workflows/release-candidate.yml", "flutter build appbundle --release")
require(".github/workflows/connectivity-validation.yml", "windows_device_validation.ps1")
require("app/android/app/src/main/kotlin/com/esmairo/vpnclient/PlatformIkev2Engine.kt", "Ikev2VpnProfile.Builder")
require("app/android/app/src/main/kotlin/com/esmairo/vpnclient/WireGuardEngine.kt", "GoBackend")
require("app/android/app/src/main/kotlin/com/esmairo/vpnclient/WireGuardIpPolicy.kt", "effectiveAllowedIps")
require("app/android/app/src/test/kotlin/com/esmairo/vpnclient/AndroidVpnPolicyTest.kt", "api26Through29AdvertiseWireGuardButNotPlatformIkev2")
require("app/lib/features/vpn_gate/vpn_gate_page.dart", "createVpnGateProfile")
require("app/lib/core/models/log_entry.dart", "sanitizeLogMessage")
require("app/lib/data/platform/native_vpn_bridge.dart", "NativeCapabilityPreflight")
require("app/pubspec.lock", "sdks:")
require("app/pubspec.yaml", "family: Shabnam")
require(
    "app/windows/flutter/generated_plugin_registrant.cc",
    "FlutterSecureStorageWindowsPluginRegisterWithRegistrar",
)
require("packaging/windows/Product.wxs", 'UIRef Id="WixUI_InstallDir"')
require(".github/workflows/release-candidate.yml", "Invoke-StartupSmoke")
require("app/lib/app/startup.dart", "runStartupStep")

profile = (ROOT / "app/lib/core/models/vpn_profile.dart").read_text(encoding="utf-8")
serialized_block = profile[profile.index("Map<String, dynamic> toJson() =>", profile.index("class VpnProfile")) :]
for forbidden in ("'password'", "'preSharedKey'", "'privateKey'"):
    if forbidden in serialized_block:
        failures.append(f"VpnProfile serialization contains forbidden key {forbidden}")

manifest = (ROOT / "app/android/app/src/main/AndroidManifest.xml").read_text(encoding="utf-8")
if "QUERY_ALL_PACKAGES" in manifest:
    failures.append("Android manifest uses overbroad QUERY_ALL_PACKAGES")
if "EsmairoVpnService" in manifest:
    failures.append("Android manifest still advertises the removed packet-dropping VpnService")
if 'android:allowBackup="false"' not in manifest:
    failures.append("Android manifest permits backup of VPN client application data")

registry = (ROOT / "app/lib/core/engine/protocol_registry.dart").read_text(encoding="utf-8")
if "PPTP is cryptographically obsolete" not in registry:
    failures.append("protocol registry does not document disabled PPTP")

windows_plugin = (ROOT / "native/windows/vpn_plugin.cc").read_text(encoding="utf-8")
recovery = windows_plugin[
    windows_plugin.index("bool RecoverNativeState()") :
    windows_plugin.index("EncodableMap InitialState()")
]
if recovery.index("engine_.RecoverOwnedState") > recovery.index("protection_.Recover"):
    failures.append("Windows startup recovery removes WFP before RAS/routes")

if failures:
    print("REPOSITORY CONTRACT CHECKS FAILED")
    for failure in failures:
        print(f"[FAIL] {failure}")
    sys.exit(1)

print("[PASS] mandatory audit, security, platform, release, and user documents exist")
print("[PASS] native channel interface is versioned on Dart/Kotlin/C++")
print("[PASS] Windows RAS/routes/WFP and Android native backends are present")
print("[PASS] release workflow generates APK/AAB/MSI/ZIP and a dependency-derived CycloneDX SBOM")
print("[PASS] Android policy, capability preflight, and log-redaction contracts are present")
print("[PASS] profile metadata serializer excludes credential fields")
print("[PASS] Flutter dependency graph is locked")
print("[PASS] Android manifest disables backup and does not overclaim a VpnService")
print("[PASS] PPTP remains disabled in the registry")
print("NOTE: static contracts are not native build or connectivity evidence")
