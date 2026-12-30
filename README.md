# ESMAIRO-V — Professional Cross-Platform VPN Client

A modern, modular **VPN Client** for **Windows 10/11** and **Android 8+** with a strong
focus on **Split Tunneling decision logic and platform-enforced routing**, a real
**Kill Switch**, **DNS Leak Protection**, and a clean, secure architecture.

> ⚠️ **Honesty note (read first):** This repository contains a **complete, real, and
> buildable source tree**, but the *native VPN transport* (WireGuard / OpenVPN / IKEv2
> packet path on real hardware) requires platform SDKs, administrator/root privileges,
> a real VPN server and a physical device — none of which exist in the Linux build
> sandbox where this code was authored. Everything that can be verified without native
> transport **is** verified (see [TEST_REPORT.md](./TEST_REPORT.md)). Native transport
> items are marked **NOT TESTED** with explicit reasons. No feature is faked as working.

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
   │                                            ├─ Android : Kotlin VpnService + wireguard-go
   └─ SplitTunnelEngine (pure Dart, tested)     └─ Windows : Go helper / Wintun + WFP
```

Key design decisions:

- **UI:** Flutter (allowed by the spec), one codebase for both desktop and mobile.
- **Engine contract:** `VpnEngine` is an abstract interface; platform plugins implement it.
- **Split Tunneling decision logic** lives in **pure Dart** (`SplitTunnelEngine`) and is
  fully unit-tested — the routing/priority algorithm is real and deterministic.
- **Native transport:** Android uses the official `VpnService` (Builder + addAllowed/
  addDisallowedApplication) and the official wireguard-go AAR. Windows uses a Go
  helper with **Wintun** for the tunnel and the **Windows Filtering Platform (WFP)**
  for the kill switch. Windows does not currently enforce per-app or per-domain
  routing rules.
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
| `app/windows` | Flutter Windows runner; packages the native helper beside the app |
| `native/windows/wghelper` | Go/Wintun/wireguard-go helper and WFP/route/DNS transport |
| `scripts` | `splittunnel_engine.py` — runnable reference of the rule engine |

---

## 2. Features delivered

- ✅ Light/Dark theme (persisted).
- ✅ Dashboard: Connect/Disconnect, status (Disconnected/Connecting/Connected/Reconnecting/Error),
  server name, public IP, uptime, up/down speed, data used, active protocol, tunnel mode.
- ✅ Multiple VPN profiles (create / edit / delete / default / reconnect-last).
- ✅ Import/Export profiles (JSON export of metadata; secrets stay in the device's OS secure store and are not exported).
- ✅ WireGuard native engine on Android and Windows. OpenVPN, IKEv2, and Windows
  Built-in are explicitly marked unsupported; they cannot produce a Connected state.
- ✅ **Split Tunneling decision logic** with 3 modes: Full Tunnel / Split Tunnel / Bypass.
  - Android: per-app rules and prioritized IP/CIDR/range VPN/direct routes; domain
    rules and mixed app/network rules are rejected by the native planner.
  - Windows: IP/CIDR VPN routes in split mode; app/domain rules and direct network
    exceptions are rejected by the native planner.
  - The pure Dart resolver supports the broader rule model for testing and future
    DNS-aware forwarding engines; it does not claim that the current OS backends enforce it.
- ✅ Rule Manager with type, target, enabled, route (VPN/Direct), priority; edit/move/delete.
- ✅ Advanced network: custom DNS, DNS leak protection, kill switch, auto-reconnect,
  auto-connect on launch, MTU, routing, route-table view, DNS status, network-change handling.
- ✅ Logs (connect/disconnect/errors/tunnel/rule changes/DNS/routes), clear + export. Sensitive
  data (passwords, private keys) is **never** logged.
- ✅ Security: secrets in OS secure store, no plaintext passwords, validated server config,
  leftover routes cleaned on disconnect.
- ✅ GitHub Actions: build Windows, build Android (APK), analyze + Dart tests.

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

CI does this for you — see `.github/workflows`.

---

## 4. Status & honesty

See **[TEST_REPORT.md](./TEST_REPORT.md)** for the full PASS / FAIL / NOT TESTED matrix with
reasons. In short: the **decision logic** of split tunneling is implemented and executed/tested;
the **native packet transport** is implemented against the real OS APIs but could not be run in
the authoring sandbox and is therefore marked NOT TESTED pending a real device + server.

---

## License

MIT (see `LICENSE`).
