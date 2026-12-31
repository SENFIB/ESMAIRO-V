# ESMAIRO-V — Professional Cross-Platform VPN Client

A modern, modular **VPN Client** for **Windows 10/11** and **Android 8+** with a strong
focus on **Split Tunneling decision logic and platform-enforced routing**, a real
**Kill Switch**, **DNS Leak Protection**, and a clean, secure architecture.

> ⚠️ **Honesty note (read first):** This repository contains a real WireGuard native
> packet path on Android and Windows. OpenVPN, IKEv2, L2TP/IPsec, SSTP, SoftEther,
> V2Ray and the Windows built-in VPN are **not integrated engines** in this build;
> they can be selected and configured, but are shown as blocked with platform-specific
> technical explanations. A backend
> name in an operating system or in documentation does not make a protocol usable.
> No simulated connection or successful History session is created. Native transport,
> installer behavior and endpoint traffic still require real-device/server validation
> (see [TEST_REPORT.md](./TEST_REPORT.md)).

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
- **Protocol configuration:** every listed protocol has a stable identifier, an editable
  form and secure per-protocol settings. Configuration availability is independent of
  native engine availability; saving a profile never implies an operational tunnel.
- **Engine contract:** `VpnEngine` is an abstract interface; platform plugins implement it.
- **Split Tunneling decision logic** lives in **pure Dart** (`SplitTunnelEngine`) and is
  fully unit-tested — the routing/priority algorithm is real and deterministic.
- **Native transport:** Android uses the official `VpnService` (Builder + addAllowed/
  addDisallowedApplication) and the official wireguard-go AAR for WireGuard only.
  Windows uses a Go helper with **Wintun** for the WireGuard tunnel and the
  **Windows Filtering Platform (WFP)** for the kill switch. Windows does not currently
  enforce per-app or per-domain routing rules. Other protocol names remain blocked
  until a real native adapter is registered.
- **Persistent History:** real connection attempts and native terminal events are stored
  locally with profile, protocol, platform, start/end, duration and sanitized result.
  History supports search, filters, confirmed clearing, restart persistence and
  English/Persian/Arabic RTL/LTR presentation. It contains no credentials.
- **Capability audit:** the About page lists every displayed protocol separately for
  Android and Windows. Implemented-but-unverified WireGuard is not called operational
  until real endpoint traffic has been tested on a physical device.
- **Secure storage:** `flutter_secure_storage` → Android Keystore / Windows DPAPI / Credential Manager.

### Folder map

| Path | Purpose |
|------|---------|
| `app/lib/app` | Theme (dark/light), routing, dependency wiring |
| `app/lib/core/models` | Connection profiles, rules, settings (freezed-style immutable models) |
| `app/lib/core/engine` | `VpnEngine` interface + `SplitTunnelEngine` (pure Dart) |
| `app/lib/data` | Repositories, secure storage, native platform bridge |
| `app/lib/features/*` | UI sections (dashboard, connections, History, split tunneling, rules, network settings, logs, about) |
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
- ✅ WireGuard native engine on Android and Windows. Every listed protocol can be
  selected, configured, saved and reopened. OpenVPN, IKEv2, L2TP/IPsec, SSTP,
  SoftEther, V2Ray and Windows Built-in remain configuration-only: their Connect
  actions are blocked and they cannot produce a Connected state or fabricated History event.
- ✅ Persistent History page with real events, search/filtering, confirmed clearing,
  restart persistence and trilingual RTL/LTR support.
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
reasons. The split-tunneling decision logic and persistent History logic have automated
checks. The WireGuard native packet path is implemented against real OS APIs but has not
been run on a physical device or against a real VPN endpoint in the authoring sandbox;
it is therefore NOT TESTED for operational traffic. OpenVPN/IKEv2 and the other audited
protocols remain configuration-only and blocked for connection rather than being presented as working.

---

## License

MIT (see `LICENSE`).
