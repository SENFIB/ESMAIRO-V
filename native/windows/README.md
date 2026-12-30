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

## MSI installation and shortcuts

The WiX package installs the complete Flutter release, `esmairo-vpn-helper.exe`,
`wintun.dll`, and `esmairo_v_icon.ico` into `Program Files\ESMAIRO-V` on x64
Windows. It creates a Start Menu shortcut and an App Paths entry for
`esmairo_v.exe`. A Desktop shortcut is created by default in the Public Desktop
(`C:\Users\Public\Desktop`) because this is a per-machine installation; the Start Menu
shortcut is also in the common Programs folder.

To disable the Desktop shortcut during installation, pass the public MSI property
`DESKTOP_SHORTCUT=0` (use `DESKTOP_SHORTCUT=1` to enable it explicitly):

```bat
msiexec /i ESMAIRO-V-Setup.msi DESKTOP_SHORTCUT=0
```

The Start Menu shortcut is always installed. Uninstall removes the managed
application files and shortcuts. `native/windows/test_msi.ps1` verifies the
installed file set against the Flutter release, shortcut targets/icons, the
executable icon resource, Wintun loading, helper startup, application launch,
and uninstall cleanup. CI runs both the default and `DESKTOP_SHORTCUT=0`
scenarios. A visual check on the user's physical Windows computer is still
required; a CI smoke test is not a substitute for that check.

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
