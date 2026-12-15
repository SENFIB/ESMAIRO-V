# ESMAIRO-V — Professional Cross-Platform VPN Client

A modern, modular **VPN Client** for **Windows 10/11** and **Android 8+** with a strong
focus on **real, working Split Tunneling** (per-app, per-domain, per-IP/CIDR), a real
**Kill Switch**, **DNS Leak Protection**, and a clean, secure architecture.

> ⚠️ **Current implementation status:** This repository is an early Flutter/native
> scaffold, **not yet a usable VPN client**. No complete WireGuard, OpenVPN, or IKEv2
> packet transport is linked; the Windows plugin is not integrated into the Flutter
> runner. The Android `VpnService` scaffold cannot tunnel packets on its own. Connect
> therefore fails closed on Android, and protocol availability is intentionally empty.
> Do not use this build to protect network traffic. Real-device transport, routing,
> kill-switch and leak tests have not been performed. See [TEST_REPORT.md](./TEST_REPORT.md).

---

## 1. Architecture overview

The project strictly separates the **UI layer** from the **network engine**, so the UI is
fully testable and the engine can be swapped/extended per platform.

```
 Flutter UI (lib/features/*)                ← presentation, platform-agnostic, unit-tested
        │  uses
        ▼
 Core (lib/core/*)                          ← models + pure-Dart VPN engine contract
        │  calls
        ▼
 VpnEngine (abstract)  ── MethodChannel ──►  Native implementation
   │                                            ├─ Android : Kotlin VpnService (VpnService API)
   └─ SplitTunnelEngine (pure Dart, tested)     └─ Windows : C++ / Wintun + WFP
```

Key design decisions:

- **UI:** Flutter (allowed by the spec), one codebase for both desktop and mobile.
- **Engine contract:** `VpnEngine` is an abstract interface; platform plugins implement it.
- **Split Tunneling decision logic** lives in **pure Dart** (`SplitTunnelEngine`) and is
  fully unit-tested — the routing/priority algorithm is real and deterministic.
- **Native transport:** Android uses the official `VpnService` (Builder + addAllowed/
  addDisallowedApplication). Windows uses **Wintun** for the tunnel and the
  **Windows Filtering Platform (WFP)** for per-app filtering and the kill switch.
- **Secure storage:** `flutter_secure_storage` → Android Keystore / Windows DPAPI / Credential Manager.

### Folder map

| Path | Purpose |
|------|---------|
| `app/lib/app` | Theme (dark/light), routing, dependency wiring |
| `app/lib/core/models` | Connection profiles, rules, settings (freezed-style immutable models) |
| `app/lib/core/engine` | `VpnEngine` interface + `SplitTunnelEngine` (pure Dart) |
| `app/lib/data` | Repositories, secure storage, native platform bridge |
| `app/lib/features/*` | The 9 UI sections (dashboard, connections, split tunneling, rules, network settings, logs, about) |
| `app/android` | Flutter Android project + Kotlin `VpnService` native engine |
| `app/windows` | Flutter Windows project + C++ Wintun/WFP native engine |
| `native/*` | Stand-alone native engine reference/specs |
| `scripts` | `splittunnel_engine.py` — runnable reference of the rule engine |

---

## 2. Existing scaffold (not a feature-completion claim)

The checkout contains Flutter screens and domain models for profiles, split-rule decisions,
settings and logs, plus an Android `VpnService` skeleton and experimental Windows C++ files.
These UI/model surfaces do not enforce traffic policy by themselves. Only rule-decision
logic has a platform-independent implementation; the native transports, OS routing,
kill switch, DNS protections, secure protocol credential handling, and real connectivity
remain incomplete. The Android bridge deliberately rejects connect requests until a real
packet transport is integrated. UI controls for unfinished behavior are not proof that the
underlying capability works.

---

## 3. Building

> Requires Flutter 3.x SDK, Android SDK (for APK), Visual Studio + Windows SDK (for Windows exe).

```bash
cd app
flutter pub get
flutter analyze          # static checks
flutter test             # runs Dart unit tests (SplitTunnelEngine, models, ...)
flutter build apk        # Android
flutter build windows    # Windows
```

These commands require the relevant SDKs. A successful UI build would not indicate that a VPN transport is implemented or safe to use.

---

## 4. Status & honesty

See **[TEST_REPORT.md](./TEST_REPORT.md)** for the current validation record. The pure-Dart
rule evaluator and Python reference are not packet routing engines. No Windows or Android
VPN traffic has been tunneled or validated, and no release APK/Windows binary is provided.

---

## License

MIT (see `LICENSE`).
