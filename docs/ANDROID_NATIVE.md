# Android Native Backend

**Evidence vocabulary:** `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED`, `DEVICE VERIFIED`, `NOT IMPLEMENTED`, `BLOCKED`.

## Implemented backend

ESMAIRO V integrates Android's system IKEv2 client on Android 11/API 30 and newer:

1. Flutter sends an explicit IKEv2 profile and ephemeral credentials over interface v1.
2. `VpnEngineChannel` checks API level, protocol, tunnel mode, active policy rules, DNS policy, and kill-switch policy before dispatch.
3. `PlatformIkev2Engine` builds `Ikev2VpnProfile`, using EAP username/password or PSK authentication.
4. `VpnManager.provisionVpnProfile` obtains system consent when needed.
5. `VpnManager.startProvisionedVpnProfile` starts the system tunnel.
6. The engine emits `connected` only after `ConnectivityManager` observes a network with `TRANSPORT_VPN`.
7. A 45-second timeout, consent denial, loss of the verified VPN network, or framework exception emits a structured failure.
8. Disconnect cancels callbacks/timeouts and stops only a profile that this engine instance actually started.

This path is `IMPLEMENTED` and has `BUILD VERIFIED` evidence. JVM policy tests are `TEST VERIFIED`. Authentication and traffic on a physical/suitable Android device are `BLOCKED`, not `DEVICE VERIFIED`.

## Supported scope

| Capability | API 26–29 | API 30+ |
|---|---|---|
| IKEv2 full tunnel | `NOT IMPLEMENTED` | `IMPLEMENTED`, `BUILD VERIFIED` |
| EAP username/password | `NOT IMPLEMENTED` | `IMPLEMENTED`, `BUILD VERIFIED` |
| PSK | `NOT IMPLEMENTED` | `IMPLEMENTED`, `BUILD VERIFIED` |
| Certificate/KeyChain auth | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` |
| Per-app routing | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` |
| Domain/IP policy routing | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` |
| Custom DNS/leak protection | `NOT IMPLEMENTED` | `NOT IMPLEMENTED`; request rejected |
| Programmatic lockdown/kill switch | `NOT IMPLEMENTED` | `NOT IMPLEMENTED`; request rejected |
| Tunnel byte counters | `NOT IMPLEMENTED` | `NOT IMPLEMENTED`; unrelated `TrafficStats` values are never reported |

## Why there is no `VpnService` on API 26–29

A `VpnService` only creates a TUN interface. It does not encrypt or forward packets. The earlier packet-reading service dropped packets and was removed. API 26–29 remains unavailable until a maintained IKEv2, OpenVPN, or WireGuard transport can actually forward packets. ESMAIRO V does not establish a TUN and call it connected.

## Native policy tests

`AndroidVpnPolicyTest` runs as a host JVM suite. It verifies:

- API 26–29 do not advertise platform IKEv2;
- API 30+ does advertise IKEv2;
- unsupported protocols and non-full modes are rejected;
- enabled direct exceptions cannot be silently ignored;
- disabled/redundant rules are accepted safely;
- unavailable DNS and kill-switch policies are rejected.

These tests do not invoke Android VPN framework services and are not connectivity evidence.

## Device validation still required

A controlled lab must cover at least API 30 and a current Android release with legitimate test endpoints:

- consent accepted and denied;
- EAP and PSK authentication success/failure;
- server certificate/identity validation;
- IPv4/IPv6 traffic and public endpoint observation;
- DNS assignment and restoration;
- timeout, Wi-Fi/mobile transition, forced server loss, and reconnect;
- explicit disconnect, process death, reboot, and profile replacement;
- proof that unsupported policy requests fail before traffic is exposed.

Device logs must contain no credentials. Until this matrix passes, Android connectivity remains `BLOCKED`.
