# Windows native backend

The active backend uses Windows Remote Access Service (RAS), IP Helper routes, and an owned Windows Filtering Platform policy:

- `ras_engine.*` — owned ephemeral phonebook entries, L2TP/IKEv2/SSTP strategy, credentials, connected-state verification, statistics, credential-safe re-dial, cleanup, and stale-state recovery.
- `route_policy.*` — dual-stack domain/IP/CIDR/range policy, direct-path snapshots, transactional rollback, exact-row ownership journals, and restart cleanup.
- `wfp_policy.*` — persistent owned provider/sublayer/filters for strict/unexpected-disconnect protection, address-family enforcement, and classic TCP/UDP 53 off-tunnel blocking.
- `wfp_cleanup.cpp` — elevated idempotent RAS/routes/WFP recovery used directly and by MSI uninstall.
- `vpn_plugin.cc` — Flutter interface v1, capabilities, structured state/errors, 1/2/4-second monitored-loss recovery, and route/WFP integration.
- `tests/` — injected deterministic RAS, route, and WFP suites; they do not make a real connection or alter host routes/firewall.

Integrated RAS strategies:

- L2TP/IPsec (`VS_L2tpOnly`, PSK, MS-CHAPv2)
- IKEv2/IPsec (`VS_Ikev2Only`, EAP username/password)
- SSTP (`VS_SstpOnly`, MS-CHAPv2)

Full mode requests IPv4/IPv6 remote gateways. Split installs explicit VPN routes; bypass/full exceptions use snapshotted direct routes. Domain A/AAAA records are resolved once before dial, not dynamically classified. Intended routes are journaled before mutation and exact owned rows are removed before stale RAS teardown.

WFP protection is fail closed:

- strict pre-connect permits loopback and resolved endpoint prefixes before default block;
- connected policy requires a verified tunnel-interface LUID;
- full/bypass permits the tunnel and explicit direct prefixes before default block;
- split blocks selected VPN prefixes if they attempt to leave outside the tunnel while unrelated direct traffic remains available;
- DNS protection permits classic TCP/UDP port 53 only on the tunnel interface and blocks it elsewhere;
- persistent owned filters survive a hard process crash; startup, explicit disconnect, the cleanup utility, and MSI uninstall remove only ESMAIRO V state;
- absent WFP provider/never-match enumeration is treated as an idempotent clean state.

This is not a DoH/DoT/private-resolver guarantee. Windows application routing is `NOT IMPLEMENTED`: route entries and ALE permit/block filters cannot redirect an executable. A signed WFP redirect/callout plus forwarding path is required. OpenVPN, Windows WireGuard, and SoftEther are separate transports and are not substituted through RAS.

Evidence:

- Windows build + RAS/route/WFP CTest: `BUILD VERIFIED`, `TEST VERIFIED` in Actions run `52159737712`.
- Release ZIP + WiX MSI, clean recovery-utility run, silent install/uninstall, and removal check: `BUILD VERIFIED`, `TEST VERIFIED` in run `52160388747`.
- Real transport, routes, DNS, WFP leak/crash/reboot, and restoration: `BLOCKED`; no Windows capability is `DEVICE VERIFIED`.

Build prerequisites are Windows 10/11 x64, Visual Studio 2022 C++, Windows SDK, and Flutter 3.24.5. Package generation additionally uses WiX 3.14.
