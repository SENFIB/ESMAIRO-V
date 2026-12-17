# Validation report

## Executed in this review

- `python3 scripts/splittunnel_engine.py`: passed its 12 reference checks.
- `python3 -m unittest discover -s tests -v`: 4 regression tests passed, covering
  invalid CIDR prefixes, mixed address families, equal-priority ordering, and
  IPv4-mapped IPv6.

These tests exercise the Python reference, not the Dart or native implementation.
Equivalent Dart regression tests were added but **not run**.

## Not tested / not complete

- Flutter analyze, Flutter tests, APK and Windows builds: not run; Flutter/Dart and
  platform SDKs are not installed in this environment. The platform scaffolding is
  incomplete, so builds may require additional work.
- Real VPN connection, traffic routing, kill switch, DNS leak protection, reconnect,
  and leak testing: not implemented and not tested. No secure transport exists.
- No release artifact was produced. This project is not ready for production use.

## Changes in this review

The unsafe Android placeholder no longer installs a nonfunctional tunnel or reports
it as connected. App connection requests now return an explicit unsupported error.
The standalone routing algorithm validates CIDR bounds and address families, parses
IPv6 using the standard library, and preserves rule order for equal priorities.
These safeguards are not a replacement for a real VPN backend or device testing.

## Follow-up security groundwork

Profile serialization now omits the WireGuard private key, OpenVPN configuration
and certificate/key fields (which can contain inline secrets), and IKEv2 PSKs.
The repository moves those values to `flutter_secure_storage` and attempts to
migrate parseable legacy profiles before rewriting metadata. The new Flutter
storage and migration tests have **not been executed** in this environment. Old
exports, backups, corrupt profiles and prior filesystem copies may still contain
plaintext secrets; rotate exposed credentials and handle those copies securely.

The official WireGuard Android tunnel library was reviewed as a candidate backend,
but it has not been integrated or tested here. Connection remains disabled. A real
integration also needs interface addresses, peer configuration, permission and
lifecycle handling, platform builds and device/server traffic and leak tests.

## VPN Gate and CI groundwork

A read-only VPN Gate directory and a GitHub Actions prototype build workflow have
been added. The CSV parser has Flutter tests, but those tests and the platform
builds require GitHub Actions or a Flutter SDK and have not been verified locally.
The directory does not connect to a server. None of VPN Gate/L2TP-IPsec, V2Ray,
or WireGuard has an integrated transport in the app.

GitHub Actions run 50018479748: Flutter analysis and tests passed; Android debug
prototype APK built; Windows prototype build failed. No device, server, transport,
or leak test was performed. These results do not validate VPN functionality.

## Android WireGuard integration (pending verification)

A first Android integration using the official WireGuard GoBackend was added. It
requires full IPv4/IPv6 default routes and refuses unsupported split/security
settings. It reports connected only after a WireGuard handshake timestamp is seen.
**It has not been built, device-tested, peer-tested or leak-tested as of this
entry.** Neither handshake nor an APK build alone proves privacy or connectivity.
VPN Gate, V2Ray, OpenVPN, Windows and kill switch remain unimplemented.

## Android VPN Gate OpenVPN integration

An initial Android integration uses `openvpn_flutter` and a restricted VPN Gate
config builder. It has not yet been built or tested against a real server or device.
The VPN Gate/Windows and V2Ray backends remain unimplemented. The dependency is
GPL-3.0; distribution requires license review and corresponding source/notice.

## Follow-up: independent Android L2TP/IPsec integration

The OpenVPN runtime has been removed. The Android L2TP/IPsec protocol core is
vendored from android-l2tp-client under Apache-2.0; see `third_party/l2tp`. The
Android host adapter, VPN Gate compatibility, network changes, disconnect/cleanup,
traffic and leak behaviour have not been tested on a device or real server. The
Windows engine and V2Ray remain unimplemented. The public `vpn` PSK is not
authentication against impersonation. Historical test results above refer to
prior revisions and do not validate this new integration.

## Shared protocol core preparation

The Android L2TP/IPsec Java protocol core was moved to `native/l2tp/core` so it
can also be compiled and tested on Windows. This does **not** implement a Windows
VPN: Wintun I/O, routing, DNS, lifecycle and the Flutter bridge are still missing.
A portable regression test was added for a UDP socket leak on failed setup; the
upstream malformed-IKE test is also included. The current CI run is required to
verify these changes. A real Windows or Android VPN connection is not established
by these unit tests.

## Windows packet I/O groundwork

An isolated Wintun packet-I/O adapter and a fake-driver lifecycle test were added
under `native/l2tp/windows`. It is not wired to the L2TP engine or application and
does not set network routes, DNS or provide leak protection. CI results for this
change do not represent a real Wintun driver or VPN connection test.

## Windows L2TP packet bridge

A Java/JNI bridge connecting the shared `Platform.Tun` interface to the Windows
packet adapter has been added. CI runs a concurrency/cleanup test with a fake
Wintun DLL; no signed driver, routing, real tunnel, VPN server, DNS or leak test
is involved. This bridge is not yet integrated into the Windows application.

## Signed Windows Wintun smoke test

The workflow now attempts a real adapter/session create-and-close on an elevated,
disposable Windows runner using a hash- and Authenticode-verified Wintun 0.14.1
DLL. No routes or addresses are set. This test is not a VPN connection, does not
validate Android and does not make the Windows app functional.
