# Windows native backend

The active Windows backend is Windows Remote Access Service (RAS):

- `ras_engine.h/.cpp` — owned ephemeral phonebook entries, protocol-specific strategy, credentials, synchronous dial verification, statistics, credential-safe monitored-loss re-dial, hang-up, retryable cleanup, and process-restart recovery.
- `route_policy.h/.cpp` — native IPv4/IPv6 domain/IP/CIDR/range route policy, direct-path snapshots, transactional installation/rollback, durable exact-row ownership journaling, and restart cleanup.
- `vpn_plugin.h/.cc` — Flutter interface v1, capability negotiation, structured states/errors with numeric RAS codes, bounded 1/2/4-second monitored-loss recovery, terminal cleanup, and route/DNS diagnostics.
- `tests/ras_engine_test.cpp` and `tests/route_policy_test.cpp` — injected fake-API lifecycle/route assertions that never create a real RAS connection or alter the host phonebook/route table.

Integrated strategies:

- L2TP/IPsec (`VS_L2tpOnly`, PSK, MS-CHAPv2)
- IKEv2/IPsec (`VS_Ikev2Only`, EAP username/password)
- SSTP (`VS_SstpOnly`, MS-CHAPv2)

Full mode requests IPv4 and IPv6 remote default gateways. Split mode leaves default traffic direct and installs explicit VPN routes; bypass/full exceptions snapshot and install explicit direct routes. Domain A/AAAA records are resolved once before each dial, not dynamically classified. Every intended route is journaled under the current user's ESMAIRO V registry key before IP Helper mutation; startup removes those exact stale rows before stale RAS teardown and retains cleanup failures for retry. If statistics indicate tunnel loss and automatic reconnect is enabled, the plugin emits `reconnecting` and permits three re-dials; when disabled it reports failure and cleans up without recovery attempts. Recovery removes owned routes before stale-handle teardown, reuses the Windows-managed ephemeral credentials without retaining plaintext password/PSK buffers, refreshes policy resolution, and reinstalls routes; exhaustion performs full cleanup.

Windows application routing is `NOT IMPLEMENTED`: route-table entries are not represented as per-executable routing, and application rules fail closed until a signed WFP redirect/callout plus forwarding design exists. Audited DNS leak protection and kill switch are also `NOT IMPLEMENTED`. OpenVPN, WireGuardNT, and SoftEther are separate engines and are not substituted through RAS.

Build prerequisites: Windows 10/11 x64, Visual Studio 2022 C++ workload, Windows SDK, and Flutter 3.24.5. Build through `flutter build windows`; CMake builds both native test executables for CTest.

Evidence at commit `3d8bb98`:

- Debug and Release Windows runner/plugin/RAS/route-policy builds: `BUILD VERIFIED` in Actions run `52105734730`.
- Injected RAS lifecycle and route-policy suites in Debug and Release: `TEST VERIFIED` in the same run.
- Unsigned Windows Release ZIP and SHA-256 manifest: `BUILD VERIFIED`; it is not an installer or signed production release.
- Real IKEv2, L2TP, SSTP, route, DNS, application-routing, and leak behavior: `BLOCKED` pending a controlled Windows administrator device lab and endpoints; no capability is `DEVICE VERIFIED`.

See `docs/ENGINEERING_AUDIT.md` and `docs/TEST_REPORT.md` for the evidence boundary.
