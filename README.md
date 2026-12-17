# ESMAIRO-V

**Status: not a completed VPN client.** An Android userspace L2TP/IPsec engine
has been integrated for testing with VPN Gate, in addition to the existing Android
WireGuard backend. Neither backend has been tested on a real device/server in
this project. The Windows engine and V2Ray are not implemented. No OpenVPN
engine is included. Do not use the app where privacy or leak protection matters.

## Android VPN Gate L2TP/IPsec (unverified)

On the VPN Gate page, choose a server and grant Android VPN permission. The
client attempts L2TP/IPsec using public `vpn` / `vpn` / `vpn` credentials. The
server list is VPN Gate's public CSV and **does not identify L2TP support**;
not every listed server accepts L2TP/IPsec. The source feed is OpenVPN-oriented,
but no OpenVPN runtime or connection is used. An independently built client core
is bundled in the app; there is no need to install another VPN application.

The common PSK is public: it does not authenticate the identity of a VPN Gate
server against someone who also knows the key. VPN Gate relays are operated by
volunteers and may log traffic. The integrated L2TP engine has not had an
independent security audit. Actual connectivity, compatibility, traffic and leak
tests on a physical device are still required.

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

GitHub Actions attempts tests and debug builds. `android-l2tp-wireguard-unverified`
is a debug APK, not a production release. The Windows artifact is a UI prototype
with no VPN engine. No CI test establishes a tunnel with a real peer. See
[TEST_REPORT.md](TEST_REPORT.md) for verified results and limitations.

VPN Gate directory metadata comes from its public CSV over HTTPS. Its volunteer
operators may log traffic. The common VPN Gate username/password are `vpn`/`vpn`;
L2TP/IPsec uses PSK `vpn`. These credentials are not WireGuard keys.

The L2TP protocol core is an Apache-2.0 third-party component, documented in
`third_party/l2tp`. The rest of the project is MIT; see `LICENSE`.
