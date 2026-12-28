# Android Native Backend

**Evidence vocabulary:** `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED`, `DEVICE VERIFIED`, `NOT IMPLEMENTED`, `BLOCKED`.

## Platform IKEv2 (API 30+)

ESMAIRO V integrates Android's system `VpnManager`/`Ikev2VpnProfile` client:

1. Flutter sends explicit profile metadata and ephemeral credentials over native interface v1.
2. `VpnEngineChannel` validates API level, protocol, tunnel mode, active rules, address families, DNS, and protection policy.
3. `PlatformIkev2Engine` builds EAP username/password or PSK profiles and requests system provisioning consent.
4. The engine emits `connected` only after `ConnectivityManager` reports a `TRANSPORT_VPN` network.
5. Loss emits `reconnecting`; a replacement VPN network is accepted within 45 seconds, otherwise the profile fails and stops.
6. Disconnect stops only an owned profile. Native stop failure retains ownership for cleanup retry rather than falsely reporting success.
7. Persisted ownership is recovered on channel startup and current state is replayed after Flutter reattachment.

This path is `IMPLEMENTED`, `BUILD VERIFIED`, and capability-policy `TEST VERIFIED`. Real authentication and traffic remain `BLOCKED` without devices/endpoints.

## WireGuard (API 26+)

ESMAIRO V pins the official Apache-2.0 `com.wireguard.android:tunnel` library. `WireGuardEngine`:

1. obtains Android VPN consent and builds wg-quick configuration in memory from validated metadata plus a secure-storage private key;
2. starts the genuine userspace `GoBackend` transport;
3. emits `connected` only after a peer handshake belonging to the current start/restart attempt;
4. reports peer byte totals and derived transfer rates;
5. applies package inclusion/exclusion through the official backend;
6. applies dual-stack host/CIDR/range policy through bounded `AllowedIPs` intersection/subtraction (maximum 512 output prefixes);
7. rejects domain rules, unsupported mixed selectors, malformed/disjoint ranges, and opposite-choice overlaps;
8. monitors usable non-VPN networks and applies at most three 1/2/4-second backend restarts when auto-reconnect is enabled;
9. cancels monitors/timeouts on explicit disconnect, releases retained configuration after stop, and reports stop failure for retry.

Source/lifecycle integration is `IMPLEMENTED` and `BUILD VERIFIED`. Pure policy/retry/handshake predicates are `TEST VERIFIED`; framework callbacks, traffic, and handshake behavior are `BLOCKED` pending device validation.

## OpenVPN external adapter

ESMAIRO V does not bundle or simulate the GPL OpenVPN engine. When the separately installed, authorized `de.blinkt.openvpn` application exposes its external API, `OpenVpnExternalEngine`:

1. resolves and binds that service, requests the external-API and Android VPN consent flows, and keeps every stage under a bounded deadline;
2. builds an ephemeral inline profile in memory, including only credentials explicitly supplied through secure storage;
3. watches for a newly created `TRANSPORT_VPN` network rather than treating an existing VPN network as its own;
4. emits `connected` only after the engine reports `LEVEL_CONNECTED`, the candidate network belongs to the current attempt, and a DNS response traverses a socket bound to that network;
5. fails on authentication, profile, service, timeout, or traffic-verification failure; it requests the external app's global disconnect only after this adapter's `startVPN` call was accepted and only while that attempt still owns the remote session; explicit disconnect has its own deadline.

The external API's status callback is application-wide and registration replays the current profile status. The adapter records that replay as a baseline, ignores the pre-existing profile UUID, and requires a consistent UUID for the accepted attempt. A different profile invalidates ownership and fails without calling global disconnect. Duplicate connect requests return `INVALID_STATE_TRANSITION` without resetting or disconnecting the active attempt. These are lifecycle safeguards, not evidence that a real external engine or provider connection works.

The adapter accepts standard inline OpenVPN profiles, including the profile shape commonly distributed by Windscribe, but this is a compatibility implementation statement only. No live Windscribe account, server, authentication, or traffic test has been performed, and no provider-login bypass or credential sharing exists. ESMAIRO V-owned Android Always-on lockdown is rejected for this external engine because the external app cannot enforce ESMAIRO V's lockdown policy. Kill-switch, custom DNS override, split routing, and per-app routing are also rejected rather than silently ignored. Source/build and deterministic policy tests are `IMPLEMENTED`/`BUILD VERIFIED`/`TEST VERIFIED` in the source and release runs named for `e61c4bd` in `TEST_REPORT.md`; real engine, Windscribe, device, and network behavior remain `NOT VERIFIED`/`BLOCKED`.

## Android system lockdown and DNS protection

The app does not claim to programmatically enable Android lockdown. The user must select ESMAIRO V as the system Always-on VPN and enable **Block connections without VPN**. At connect time:

- `VpnEngineChannel` reads the system Always-on package and lockdown state;
- a requested kill switch or DNS protection fails closed unless ESMAIRO V lockdown is active;
- protection is accepted only for a full tunnel with no direct routing exception;
- WireGuard requires `0.0.0.0/0` for enabled IPv4 and `::/0` for enabled IPv6;
- WireGuard DNS protection requires an in-tunnel DNS address;
- capability negotiation advertises protection only while system lockdown is detected.

This gate and its policy predicates are `IMPLEMENTED`, `BUILD VERIFIED`, and `TEST VERIFIED`. Whether OEM/system Always-on behavior actually protects process death, reboot, network changes, and both transports is `BLOCKED`, not `DEVICE VERIFIED`.

## Supported scope

| Capability | API 26–29 | API 30+ |
|---|---|---|
| WireGuard transport | `IMPLEMENTED`, `BUILD VERIFIED` | same |
| OpenVPN external adapter | `IMPLEMENTED`, `BUILD VERIFIED`; runtime availability requires `de.blinkt.openvpn`; device proof `BLOCKED` | same |
| IKEv2 full tunnel | `NOT IMPLEMENTED` | `IMPLEMENTED`, `BUILD VERIFIED` |
| IKEv2 EAP / PSK | `NOT IMPLEMENTED` | `IMPLEMENTED`, `BUILD VERIFIED` |
| Certificate/KeyChain IKEv2 | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` |
| Per-app routing | WireGuard `IMPLEMENTED`; IKEv2 n/a | WireGuard `IMPLEMENTED`; IKEv2 `NOT IMPLEMENTED` |
| Static IP routing | WireGuard `IMPLEMENTED`, `BUILD VERIFIED`, policy `TEST VERIFIED` | same |
| Domain routing | `NOT IMPLEMENTED` | `NOT IMPLEMENTED` |
| Custom DNS | WireGuard `IMPLEMENTED` | WireGuard `IMPLEMENTED`; IKEv2 gateway DNS only |
| System-lockdown protection gate | `IMPLEMENTED`, `BUILD VERIFIED`, policy `TEST VERIFIED` | same |
| Tunnel counters | WireGuard `IMPLEMENTED` | WireGuard `IMPLEMENTED`; IKEv2 `NOT IMPLEMENTED` |
| Device connectivity/leak proof | `BLOCKED` | `BLOCKED` |

## `VpnService` boundary

A bare `VpnService` only creates a TUN and is not a transport. The former packet-dropping service was removed. Android receives an in-process `VpnService` implementation through the official WireGuard library, whose GoBackend forwards encrypted traffic. IKEv2 uses platform `VpnManager`. OpenVPN uses the separately installed OpenVPN for Android application's own VpnService and external AIDL API; ESMAIRO V does not bundle that engine.

## JVM test scope

`AndroidVpnPolicyTest` verifies capability advertisement, unsupported protocol/mode rejection, app and dual-stack IP policy, range conversion, split intersection, bypass subtraction, overlap/malformed rejection, full-tunnel lockdown constraints (including rejection of ESMAIRO V-owned lockdown for external OpenVPN), family default-route requirements, DNS requirements, bounded reconnect, and current-attempt handshake predicates. `OpenVpnAttemptPolicyTest` covers duplicate-connect and global-cleanup ownership decisions; `OpenVpnStatusTrackerTest` covers replayed baselines, pre-start statuses, profile UUID changes, and callback re-registration. These JVM tests do not invoke Android VPN services and are not connectivity evidence.

## Device validation still required

An authorized lab must cover API 30 and a current Android release, plus API 26–29 for WireGuard: consent accept/deny; EAP/PSK and WireGuard success/failure; server identity; IPv4/IPv6 public traffic; app routing; DNS assignment/leaks/restoration; Always-on lockdown; timeout; Wi-Fi/mobile transition; forced loss; process death; reboot; explicit disconnect; and profile replacement. Evidence must contain no credentials.
