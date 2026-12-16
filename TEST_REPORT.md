# ESMAIRO-V — Validation status

This report distinguishes executable rule-logic checks from real OS networking. A rule
resolver PASS is not evidence that packets used a VPN. No test is reported as a successful
VPN transport test unless it was actually run against a real backend and endpoint.

## Current environment

- Workspace host: Linux sandbox.
- Flutter and Dart SDKs are not installed in this environment.
- No Windows SDK/device, Android device/emulator, VPN server, or privileged packet-routing
  environment is available.
- The Android bridge now returns `BACKEND_UNAVAILABLE` intentionally: the checked-in
  service has no protocol packet transport and must not claim a connected black-hole tunnel.
- Windows `vpn_plugin.cc` is not registered by `app/windows/runner`; its experimental
  Wintun/WFP implementation is incomplete and must not be considered usable.

## Results

| Test | Result | Evidence / limitation |
|---|---|---|
| Python split-rule reference scenarios | PASS | Executed `python3 scripts/splittunnel_engine.py`; all listed assertions passed. |
| Dart split-rule unit tests | NOT TESTED | Flutter/Dart SDK unavailable. New malformed CIDR/IPv6 cases added but not executed. |
| Android APK build | NOT TESTED | Android/Flutter SDK unavailable. |
| Windows build | NOT TESTED | Windows/Flutter SDK unavailable; plugin is not runner-integrated. |
| WireGuard connection (either platform) | NOT TESTED | No protocol transport/server/device. |
| OpenVPN connection (either platform) | NOT TESTED | No protocol transport/server/device. |
| Disconnect/reconnect | NOT TESTED | Requires a functioning transport. |
| Full/split/bypass packet routing | NOT TESTED | Pure rule resolution does not route packets. |
| Per-app, domain and IP/CIDR routing | NOT TESTED | No native enforcement path is complete. |
| DNS, IPv4/IPv6, DNS leak protection | NOT TESTED | Requires live OS tunnel and DNS testing. |
| Kill switch / sudden internet loss / network change | NOT TESTED | No complete OS-level enforcement implementation. |
| App shutdown / stale-route cleanup / leak checks | NOT TESTED | Requires privileged real-device tests. |

## Executed command

```text
$ python3 scripts/splittunnel_engine.py
[OK] full tunnel routes all to vpn
[OK] split: allowed app -> vpn
[OK] split: unknown app -> direct
[OK] bypass: blocked app -> direct
[OK] bypass: other app -> vpn
[OK] subdomain matches parent domain
[OK] 10.0.0.5 in 10.0.0.0/24
[OK] 10.0.1.5 not in 10.0.0.0/24
[OK] ipv6 in ::/32
[OK] ipv6 outside ::/32
[OK] ip in range
[OK] higher priority rule wins
ALL SPLIT-TUNNEL LOGIC TESTS PASSED
```

## Known implementation blockers

1. Link a maintained WireGuard backend on Android and Windows and verify its API and license.
2. Implement OpenVPN only after selecting and integrating a real client transport; do not expose
   it as available before the packet path works.
3. Implement Windows tunnel lifecycle, routing and WFP policy safely, integrate the plugin into
   the runner, and verify filtering semantics using elevated Windows tests.
4. Android `VpnService.Builder` supports per-app allow/deny lists but does not itself provide
   domain routing or a full VPN transport. Domain routing needs DNS-to-IP policy integration and
   remains inherently imperfect with shared CDN IPs, DoH and QUIC.
5. Execute the full mandated test matrix on real Windows and Android hardware with controlled
   VPN endpoints and packet/leak verification before calling this product usable.
