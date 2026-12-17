# Windows Wintun packet adapter (not integrated)

This is an in-progress Windows packet-I/O adapter for the shared userspace L2TP
protocol engine. It dynamically loads the Wintun 0.14 API from an absolute path,
opens an adapter/session, reads packets, writes packets and unblocks reads on
shutdown. It is not wired into the Java L2TP engine or the Flutter app.

The CI test uses **only a fake test DLL**, not the real signed Wintun driver. It
checks export loading, concurrent send/receive, wakeup and resource cleanup. No
routes, upstream socket protection, address configuration, DNS, IPv6 policy,
privilege management or process-crash recovery are implemented. Do not use this
component as a VPN; it cannot connect. A proper signed driver, routing integration,
security review and real Windows/server/traffic tests are still required.

The `WindowsTun` Java/JNI bridge implements the protocol core's packet interface.
CI exercises it against the fake driver only. It still does not configure IP
addresses/routes/DNS, protect upstream traffic, package a signed driver or hook
it into Flutter, so this does not produce a functional Windows VPN.

The `wintun_driver_smoke` CI test separately verifies the SHA-256 and
Authenticode signature of Wintun 0.14.1 from a pinned GitHub mirror, then creates
and closes a real adapter on a disposable Windows runner. It does not configure
addresses, routes or a VPN server; passing it is not an end-to-end VPN test.
