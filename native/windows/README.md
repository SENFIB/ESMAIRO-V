# Windows native backend

The active Windows backend is Windows Remote Access Service (RAS):

- `ras_engine.h/.cpp` — ephemeral phonebook entry, protocol-specific strategy, credentials, dial verification, statistics, hang-up, and cleanup.
- `vpn_plugin.h/.cc` — Flutter interface v1, capability negotiation, structured states/errors, and route/DNS diagnostics.

Integrated strategies:

- L2TP/IPsec (`VS_L2tpOnly`)
- IKEv2/IPsec (`VS_Ikev2Only`, EAP username/password)
- SSTP (`VS_SstpOnly`)

Only full-tunnel and server-supplied DNS are currently accepted. WFP application/domain/IP routing and a kill switch are **not** implemented; the plugin rejects those settings. OpenVPN, WireGuardNT, and SoftEther are separate engines and are not substituted through RAS.

Build prerequisites: Windows 10/11 x64, Visual Studio 2022 C++ workload, Windows SDK, Flutter 3.24.5. Build through `flutter build windows`; do not compile the native files as an unrelated standalone executable.

No Windows build or live RAS connection was possible in the Linux audit sandbox. See `docs/ENGINEERING_AUDIT.md` and `TEST_REPORT.md`.
