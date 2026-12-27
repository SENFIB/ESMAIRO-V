# Android Native Backend

**Evidence vocabulary:** `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED`, `DEVICE VERIFIED`, `NOT IMPLEMENTED`, `BLOCKED`.

## Implemented backends

### Platform IKEv2

ESMAIRO V integrates Android's system IKEv2 client on Android 11/API 30 and newer:

1. Flutter sends an explicit IKEv2 profile and ephemeral credentials over interface v1.
2. `VpnEngineChannel` checks API level, protocol, tunnel mode, active policy rules, DNS policy, and kill-switch policy before dispatch.
3. `PlatformIkev2Engine` builds `Ikev2VpnProfile`, using EAP username/password or PSK authentication.
4. `VpnManager.provisionVpnProfile` obtains system consent when needed.
5. `VpnManager.startProvisionedVpnProfile` starts the system tunnel.
6. The engine emits `connected` only after `ConnectivityManager` observes a network with `TRANSPORT_VPN`.
7. Loss of the verified network emits `reconnecting` and waits up to 45 seconds for Android to expose a replacement VPN network; recovery emits `connected`, while timeout emits a structured failure and stops the profile.
8. Disconnect cancels callbacks/timeouts and stops only a profile that this engine instance actually started. A native stop failure is reported and ownership is retained for cleanup retry instead of falsely emitting `disconnected`.

This path is `IMPLEMENTED` and has `BUILD VERIFIED` evidence. JVM policy tests are `TEST VERIFIED`. Authentication and traffic on a physical/suitable Android device are `BLOCKED`, not `DEVICE VERIFIED`.

### WireGuard

On Android 8/API 26 and newer, ESMAIRO V integrates `com.wireguard.android:tunnel`, the official Apache-2.0 WireGuard Android tunnel library. `WireGuardEngine`:

1. validates policy before transport dispatch;
2. obtains Android VPN consent;
3. builds wg-quick configuration in memory from profile metadata and the private key read from secure storage;
4. starts the library's genuine userspace `GoBackend` packet transport;
5. reports connected only after the backend exposes a completed peer handshake whose timestamp belongs to the current start or restart attempt;
6. emits WireGuard peer byte totals and derived transfer rates;
7. applies split/bypass package lists through `IncludedApplications`/`ExcludedApplications` and `VpnService.Builder`;
8. applies IPv4/IPv6 host, CIDR, and inclusive range rules through peer `AllowedIPs`: split inclusions are intersected with configured cryptokey routes, while full/bypass direct exceptions are subtracted into at most 512 prefixes;
9. rejects domain rules, mixed app+IP split inclusions, malformed ranges, disjoint split inclusions, and overlapping opposite-choice routes rather than changing policy semantics;
10. monitors usable non-VPN networks: complete underlay loss emits `reconnecting`, and network return restarts the backend when automatic reconnect is enabled;
11. applies a bounded three-attempt 1/2/4-second restart policy after underlay return or unexpected backend `DOWN`, requiring a fresh handshake within 45 seconds; when automatic reconnect is disabled, loss fails and cleans up without those retries;
12. cancels network monitors/timeouts on explicit disconnect, releases the retained in-memory `Config` after successful stop, and reports backend stop failure for retry rather than claiming disconnection.

Source integration and lifecycle hardening are `IMPLEMENTED` and `BUILD VERIFIED` by GitHub Actions run `52105734730`. The retry budget/backoff and handshake-attempt predicates are JVM `TEST VERIFIED`; Android framework callbacks, backend restart, cleanup, handshake, and traffic behavior are not covered by those JVM tests. Real device evidence remains `BLOCKED` until tests run against authorized peers.

## Supported scope

| Capability | API 26–29 | API 30+ |
|---|---|---|
| WireGuard transport | `IMPLEMENTED` on API 26+ | `IMPLEMENTED` |
| IKEv2 full tunnel | `NOT IMPLEMENTED` | `IMPLEMENTED`, `BUILD VERIFIED` |
| EAP username/password | `NOT IMPLEMENTED` | `IMPLEMENTED`, `BUILD VERIFIED` |
| PSK | `NOT IMPLEMENTED` | `IMPLEMENTED`, `BUILD VERIFIED` |
| Certificate/KeyChain auth | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` |
| Per-app routing | WireGuard: `IMPLEMENTED`; IKEv2: `NOT IMPLEMENTED` | WireGuard: `IMPLEMENTED`; IKEv2: `NOT IMPLEMENTED` |
| Static IP shared policy routing | WireGuard: `IMPLEMENTED`, `BUILD VERIFIED`, policy `TEST VERIFIED`; IKEv2: `NOT IMPLEMENTED` | same |
| Domain routing | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` |
| Custom DNS | WireGuard: `IMPLEMENTED`; IKEv2: `NOT IMPLEMENTED` | same |
| Audited DNS leak protection | `NOT IMPLEMENTED`; request rejected | `NOT IMPLEMENTED`; request rejected |
| Programmatic lockdown/kill switch | `NOT IMPLEMENTED`; request rejected | `NOT IMPLEMENTED`; request rejected |
| Tunnel byte counters | WireGuard: `IMPLEMENTED`; IKEv2: `NOT IMPLEMENTED` | same |

## `VpnService` boundary

A bare `VpnService` only creates a TUN interface; it does not encrypt or forward packets. The earlier packet-reading service dropped packets and was removed. Android now receives a `VpnService` only through the official WireGuard tunnel library, whose GoBackend forwards packets through WireGuard. IKEv2 continues to use Android's platform `VpnManager` rather than that service.

## Native policy tests

`AndroidVpnPolicyTest` runs as a host JVM suite. It verifies:

- API 26–29 advertise WireGuard but not platform IKEv2;
- API 30+ advertises both WireGuard and IKEv2;
- unsupported protocols and IKEv2 non-full modes are rejected;
- WireGuard app rules and dual-stack host/CIDR/range rules are accepted while domain rules are rejected;
- IP range-to-prefix conversion, split intersection, full/bypass subtraction, malformed/disjoint policy rejection, and bounded prefix output;
- mixed app+IP split inclusions and overlapping opposite-choice routes fail closed;
- enabled IKEv2 exceptions cannot be silently ignored;
- disabled/redundant rules are accepted safely;
- unavailable DNS-leak and kill-switch policies are rejected;
- WireGuard restart attempts are bounded with deterministic backoff;
- a WireGuard handshake is accepted only when it belongs to the current attempt.

These tests do not invoke Android VPN framework services and are not connectivity evidence.

## Device validation still required

A controlled lab must cover at least API 30 and a current Android release with legitimate test endpoints:

- consent accepted and denied;
- WireGuard handshake success/failure, key mismatch, endpoint resolution, app inclusion/exclusion, and byte-counter accuracy;
- IKEv2 EAP and PSK authentication success/failure;
- server certificate/identity validation;
- IPv4/IPv6 traffic and public endpoint observation;
- DNS assignment and restoration;
- timeout, Wi-Fi/mobile transition, forced server loss, and reconnect;
- explicit disconnect, process death, reboot, and profile replacement;
- proof that unsupported policy requests fail before traffic is exposed.

Device logs must contain no credentials. Until this matrix passes, Android connectivity remains `BLOCKED`.
