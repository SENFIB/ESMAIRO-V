# ESMAIRO-V

**Android WireGuard integration is experimental and has not been tested against a
real server or physical device.** Do not rely on this application for security or
privacy. VPN Gate, L2TP/IPsec, OpenVPN, V2Ray and Windows VPN transport are not
implemented. The VPN Gate page is a read-only server directory; its servers do not
supply WireGuard configuration.

## Android WireGuard test

The Android build integrates the official Apache-2.0 WireGuard Android tunnel
library (`com.wireguard.android:tunnel`, wireguard-go backend). You need your own
working WireGuard server and matching client configuration. In Connections, create
a WireGuard profile and enter:

- Client private key and interface address(es), for example `10.0.0.2/32`.
- **Server/peer** public key and endpoint (`host:port`).
- Allowed IPs `0.0.0.0/0, ::/0`, optional DNS, and keepalive.

Select Full Tunnel, disable all split rules and turn off all unsupported security
and reconnect switches on the Network page. IPv4 and IPv6 must both be enabled.
The WireGuard profile's DNS and MTU apply; the separate custom DNS list does not.
Grant Android VPN permission, initiate traffic, and inspect whether a handshake is
shown. `Connected` means the backend reported a handshake since startup; it is not
proof that internet access works or that traffic cannot leak. Check real traffic,
IPv4, IPv6, DNS and external IP independently. Turn off the tunnel after testing.

**There is no app kill switch, DNS leak protection, automatic reconnect, per-app,
domain or IP split tunneling, or Always-on/lockdown support.** The system can route
traffic outside the tunnel before connection, on disconnect, or on process death.
Do not use this build where leaks matter. IPs unsupported by your server may fail.
WireGuard pre-shared keys and multi-peer configs are not supported by the form.

## CI

GitHub Actions attempts tests and debug builds. `android-vpngate-wireguard-unverified`
is a debug APK, not a production release. The Windows artifact is a UI prototype
with no VPN engine. No CI test establishes a tunnel with a real peer. See
[TEST_REPORT.md](TEST_REPORT.md) for verified results and limitations.

VPN Gate directory metadata comes from its public OpenVPN CSV over HTTPS. Its
volunteer operators may log traffic. The common VPN Gate username/password are
`vpn`/`vpn`; L2TP/IPsec uses PSK `vpn`. These credentials are not WireGuard keys.

MIT; see [LICENSE](LICENSE). The WireGuard Android library has its own license.

## Android VPN Gate connection (unverified)

On the VPN Gate page, tap a server with an OpenVPN configuration and grant Android
VPN permission. The app reconstructs a restricted OpenVPN config from the feed;
server-supplied scripts and arbitrary options are discarded. Connection still
requires a real network/device test. If it fails, try another server. Windows
VPN Gate is not implemented. No app kill switch or leak protection is provided.

The Android OpenVPN integration depends on `openvpn_flutter` (GPL-3.0) and its
ics-openvpn engine; distributing the combined APK has copyleft obligations. The
dependency is pinned in `app/pubspec.yaml`, and its source and licensing are at
https://github.com/nizwar/openvpn_flutter and
https://github.com/nizwar/openvpn_library. Review their licenses and provide
corresponding source and notices before distribution.
