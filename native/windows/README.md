# ESMAIRO-V — Windows native engine

The Windows application uses a real **Go helper process** for WireGuard transport.
The helper owns Wintun, wireguard-go, Windows routes/DNS, upstream socket pinning,
and the optional WFP Kill Switch. Flutter communicates with it through a small
newline-delimited JSON process protocol in `app/lib/data/platform/`.

There is no separate Flutter C++ VPN plugin in the release build. The runner under
`app/windows/runner/` hosts Flutter and the generated plugin registrant; the helper
is built from `native/windows/wghelper/` and copied beside `esmairo_v.exe` by CI.

## Implemented and explicitly limited

- WireGuard and IKEv2 have native backends. OpenVPN and the Windows built-in
  backend are not implemented and must not be reported as connected.
- Wintun + wireguard-go provide WireGuard packet transport. Upstream sockets are
  pinned to the pre-tunnel interface before routes are changed.
- IKEv2 uses a Windows RAS phone-book entry and the VPNv2/IKEv2 device. The current
  adapter supports **PSK attempts only**. EAP-MSCHAPv2, certificate, EAP-GTC and
  EAP-MD5 configurations are rejected before creating a RAS entry or dialing; this
  is an implementation limitation, not a claim that Windows RAS cannot support EAP.
  Custom RAS ports are also rejected. A Connected event requires RAS to report a
  connected tunnel and the helper to configure its interface; it is not inferred
  from dialing alone and is not proof of endpoint traffic.
- Custom DNS servers are written into the RAS phone-book entry before dialing. The
  helper does not perform a post-connect `SetDNS` rewrite, because the available
  DNS API cannot preserve the complete previous configuration (including search
  domains). Acceptance of the RAS entry is not live resolver verification.
- Windows split mode supports numeric IP/CIDR/range VPN routes. Domain rules,
  per-application rules, mixed app/network rules, and direct network exceptions
  are rejected by the current Windows planner rather than silently ignored.
- Kill Switch is available only for a full tunnel. DNS leak protection requires
  that Kill Switch. A failed teardown is reported as an error and can be retried;
  it is not reported as a clean disconnect.
- `Connected` is emitted only after wireguard-go reports a real peer handshake.

## Build prerequisites

1. Go 1.23+ and Flutter 3.35.7 (the versions used by CI).
2. Windows 10/11 x64 with Visual Studio 2022, the Windows SDK, and the C++ desktop
   workload for the Flutter runner.
3. Administrator privileges at runtime for Wintun and WFP.
4. WiX Toolset v3 for MSI packaging and the installer smoke tests.

From the repository root on Windows:

```powershell
New-Item -ItemType Directory -Force -Path native/windows/wghelper/bin
Push-Location native/windows/wghelper
go build -o bin/esmairo-vpn-helper.exe .
pop-location
pwsh -File native/windows/fetch_wintun.ps1 -Destination native/windows/wghelper/bin
Push-Location app
flutter pub get
flutter build windows --release
pop-location
Copy-Item native/windows/wghelper/bin/esmairo-vpn-helper.exe app/build/windows/x64/runner/Release
Copy-Item native/windows/wghelper/bin/wintun.dll app/build/windows/x64/runner/Release
```

CI run `53014432453` at commit `daaee2e` passed the earlier Go tests, Windows
cross-compile, Flutter build/tests, Android build/tests, and Windows MSI/installer
scenarios. It does **not** validate the current PSK-only, cleanup, Android callback,
or editor changes. Those changes require a new CI run and, where applicable, a
physical Windows computer and real WireGuard and IKEv2 servers to validate packet
transport, DNS, IPv6, Kill Switch behavior, RAS cleanup, and the UI. Synthetic RAS
layout tests are not a substitute for that test.

## MSI installation and shortcuts

The WiX package installs the complete Flutter release, `esmairo-vpn-helper.exe`,
`wintun.dll`, and `esmairo_v_icon.ico` into `Program Files\ESMAIRO-V` on x64
Windows. It creates Start Menu and App Paths entries. A Public Desktop shortcut
is created by default for this per-machine package; pass
`DESKTOP_SHORTCUT=0` to suppress it:

```bat
msiexec /i ESMAIRO-V-Setup.msi DESKTOP_SHORTCUT=0
```

`native/windows/test_msi.ps1` verifies installed files, shortcut targets/icons,
native library loading, helper startup, application launch, repair/upgrade, and
uninstall cleanup. These are automated Windows-runner checks, not a substitute
for a visual check on the user's physical computer.
