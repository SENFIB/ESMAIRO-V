# ESMAIRO-V multiprotocol engine core

This directory is a **separate engine project**, intentionally kept apart from the
existing `native/windows/wghelper` WireGuard implementation. It uses only the Go
standard library so its lifecycle and capability tests can run without downloading
VPN server software or credentials.

## Current status

This is the engine **core and audit foundation**, not a claim that every protocol is
operational. The existing WireGuard engine remains unchanged. OpenVPN, IKEv2,
L2TP/IPsec, SSTP, SoftEther and V2Ray-compatible adapters are not registered as
operational yet. `EngineImplementedUnverified` means that an engine exists but real
endpoint traffic has not been verified; `EngineUnsupported` means that no application
engine may be offered for connection.

Profile selection and secure configuration persistence are intentionally independent
of this matrix. A protocol can be selected, configured, saved and reopened without
registering an engine or permitting a Connected state; connection attempts still use
the capability checks below.

The machine-readable matrix is in `capability.go`. It separates three things that are
often incorrectly conflated:

1. an operating-system or third-party backend exists;
2. an ESMAIRO-V engine is implemented;
3. real traffic has been verified on that protocol and platform.

`CanClaimOperational` requires the third condition. Starting a process is never enough
to emit a Connected state: `Backend.WaitReady` must return only after a real native
readiness signal.

## Official backend selection

| Protocol | Android backend to integrate | Windows backend to integrate | Current engine status |
|---|---|---|---|
| WireGuard | Official WireGuard for Android / wireguard-go | wireguard-go + Wintun | Existing, traffic unverified here |
| OpenVPN | OpenVPN 3 Core | OpenVPN 3 Core | Backend selected; adapter pending |
| IKEv2 / IPsec | strongSwan | Windows VPNv2 or strongSwan | Backend selected; adapter pending |
| L2TP / IPsec | No official strongSwan L2TP client | Windows VPNv2 | Platform-limited/pending |
| SSTP | No official maintained client | Windows VPNv2 | Android unsupported; Windows pending |
| SoftEther | No stable official client | Official SoftEther VPN Client | Android unsupported; Windows pending |
| V2Ray-compatible | Xray-core TUN | Xray-core TUN | Backend selected; adapter pending |

Official backend references:

- OpenVPN 3 Core: https://openvpn.github.io/openvpn3/
- strongSwan Android client: https://docs.strongswan.org/docs/latest/os/androidVpnClient.html
- strongSwan Windows interoperability: https://docs.strongswan.org/docs/latest/interop/windowsClients.html
- Microsoft Windows VPN connection types: https://learn.microsoft.com/en-us/windows/security/operating-system-security/network-security/vpn/vpn-connection-type
- SoftEther VPN Project: https://www.softether.org/
- Xray TUN interface: https://github.com/XTLS/Xray-core/blob/main/proxy/tun/README.md

Backend availability is not an operational claim. In particular, IKEv2 support must
not be relabeled as L2TP support, and a SoftEther server must not be relabeled as a
native SoftEther client on Android.

## Lifecycle contract

`Manager` rejects unsupported engines before starting a backend. For an implemented
engine it performs:

```
disconnected -> connecting -> connected -> disconnecting -> disconnected
                         \-> error (after cleanup)
```

`Start` and `WaitReady` errors both trigger cleanup. A disconnect supersedes an
in-flight attempt, and a late readiness result cannot overwrite the newer state.
Adapters must implement authentication through the existing secure-storage boundary,
never log secrets, and clean up tunnels, routes, sockets and process handles on every
exit path.

## Verification required before an operational label or release

For every protocol/platform cell, run a separate test with a valid non-production
endpoint and a device/OS with the required privileges:

1. authentication succeeds and the native tunnel is created;
2. a test HTTP request and a DNS request traverse the selected tunnel;
3. disconnect/reconnect and network change clean up correctly;
4. kill-switch/DNS-leak behavior is checked where supported;
5. the result is recorded with OS, backend version, endpoint type and date.

Until those tests exist, the matrix must continue to report implemented-unverified or
unsupported, never operational. No new release should be published as a complete
multiprotocol release on the basis of this core alone.
