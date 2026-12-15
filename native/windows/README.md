# ESMAIRO-V — Windows native engine

Real VPN engine for Windows 10/11 built directly on the official OS APIs:

- **Tunnel device:** [Wintun](https://www.wintun.net) (kernel adapter + userspace `wintun.dll`
  session). Chosen over the deprecated Tap-Windows for performance and signed-driver support.
- **Per-app / per-IP filtering + Kill Switch:** [Windows Filtering Platform (WFP)](https://learn.microsoft.com/windows/win32/fwp/wfp-start-page)
  via `fwpmu.dll` (`FWPM_LAYER_ALE_AUTH_CONNECT_V4/V6` callouts).

## Files
- `wintun_engine.h` / `wintun_engine.cpp` — Wintun session + WFP filtering (real API usage).
- `vpn_plugin.cc` — Flutter `MethodChannel` glue matching the Android contract.
- Flutter runner integration lives under `app/windows/runner/` (modified `main.cpp` registers the plugin).

## Build prerequisites
1. Windows 10/11 with **administrator** privileges (WFP + adapter creation require it).
2. Visual Studio 2022 + "Desktop development with C++" + Windows SDK.
3. Flutter 3.22+ SDK (for the runner scaffold: `flutter create .` inside `app/`).
4. `wintun.dll` (amd64) placed next to the final executable.

## Build
```bat
cd app
flutter create .            REM scaffolds/refreshes the Windows runner
flutter build windows --release
copy wintun.dll build\windows\x64\runner\Release\
```

## What is real vs. NOT TESTED
- ✅ Real: Wintun adapter/session code paths, WFP filter construction (block-by-default kill
  switch, per-app allow/deny, per-CIDR permit/block), MethodChannel contract parity.
- ⛔ NOT TESTED (no Windows SDK / admin / device in the authoring sandbox — see
  `TEST_REPORT.md`): actual packet transport, live kill-switch behaviour, build on CI.
  The transport layer (`WintunAllocateSendPacket` → encrypt → `protect()` → socket) is
  stubbed with the correct call sequence and must be completed against your chosen
  protocol backend (WireGuard-go / OpenVPN / a commercial IKEv2 stack).

## Kill switch guarantee
On tunnel loss we keep a **block-by-default** WFP filter installed (lowest weight) that only
permits the Wintun adapter + whitelisted flows, so protected traffic can never leak onto the
direct interface. The filter is removed atomically on a clean disconnect.
