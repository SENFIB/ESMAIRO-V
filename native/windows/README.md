# Windows native backend

The active Windows backend is Windows Remote Access Service (RAS):

- `ras_engine.h/.cpp` — owned ephemeral phonebook entries, protocol-specific strategy, credentials, synchronous dial verification, statistics, hang-up, retryable cleanup, and restart recovery.
- `vpn_plugin.h/.cc` — Flutter interface v1, capability negotiation, structured states/errors with numeric RAS codes, monitor-failure cleanup, and route/DNS diagnostics.
- `tests/ras_engine_test.cpp` — injected fake-API lifecycle assertions that never create a real RAS connection or alter the host phonebook.

Integrated strategies:

- L2TP/IPsec (`VS_L2tpOnly`, PSK, MS-CHAPv2)
- IKEv2/IPsec (`VS_Ikev2Only`, EAP username/password)
- SSTP (`VS_SstpOnly`, MS-CHAPv2)

The profiles request IPv4 and IPv6 remote default gateways. Only full-tunnel and server-supplied DNS are accepted. WFP application/domain/IP routing and a kill switch are `NOT IMPLEMENTED`; the Dart capability preflight and plugin reject unsupported modes, effective direct rules, and protection settings. OpenVPN, WireGuardNT, and SoftEther are separate engines and are not substituted through RAS.

Build prerequisites: Windows 10/11 x64, Visual Studio 2022 C++ workload, Windows SDK, and Flutter 3.24.5. Build through `flutter build windows`. CMake also builds `ras_engine_tests`; run it through CTest with the Debug configuration.

Evidence at commit `6b8da39`:

- Windows runner, plugin, and RAS engine: `BUILD VERIFIED` in Actions run `52086392783`.
- Injected RAS profile/lifecycle suite: `TEST VERIFIED` in the same run.
- Real IKEv2, L2TP, and SSTP connectivity: `BLOCKED` pending a controlled Windows administrator device lab and endpoints; no protocol is `DEVICE VERIFIED`.

See `docs/ENGINEERING_AUDIT.md` and `docs/TEST_REPORT.md` for the evidence boundary.
