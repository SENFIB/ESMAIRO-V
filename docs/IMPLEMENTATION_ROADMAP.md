# ESMAIRO V Implementation Roadmap

A phase is marked complete only after its acceptance evidence exists. Source code alone is not a pass.

| Phase | Scope | Current status | Exit evidence required |
|---:|---|---|---|
| 1 | Repository audit | **Complete** | engineering audit, roadmap, and compatibility matrix checked in |
| 2 | Repair Windows native build | **Implemented; unverified** | clean Windows CI build of Flutter runner and C++ RAS plugin |
| 3 | Establish real Windows VPN | **Implemented; device validation pending** | controlled IKEv2, SSTP, and L2TP connects; server-observed client; route/DNS evidence; clean disconnect |
| 4 | Windows application routing | **Not implemented** | signed WFP callout/redirect design and packet-capture tests by executable identity |
| 5 | Windows domain/IP routing | **Not implemented** | IPv4/IPv6 policy tests and conservative domain-classifier tests |
| 6 | Android VPN transport | **API 30+ IKEv2 implemented; build/device validation pending** | API 30/34 physical-device tests; Android 8–10 backend decision |
| 7 | Android application routing | **Not implemented** | real `VpnService` transport plus allowed/disallowed package tests |
| 8 | Android domain/IP routing | **Not implemented** | packet-forwarder policy tests on IPv4/IPv6 and encrypted-DNS limitations |
| 9 | VPN Gate shared profiles | **Implemented in shared layer; transport validation pending** | discovery parser/unit tests, naming race tests, real compatible server connects |
| 10 | DNS protection and kill switch | **Not implemented** | leak suite, crash/forced-loss/reboot tests, cleanup proof |
| 11 | Flutter UI integration | **In progress** | all sections functional, complete Persian/English copy, accessibility/golden tests |
| 12 | Integration and release | **Not started** | signed APK, Windows installer, SBOM/licenses, full device matrix |

## Immediate work queue

### Build gate

1. Run the new Windows CI job; resolve MSVC/Windows SDK issues without weakening warnings.
2. Run Flutter analysis/unit tests and Android Kotlin compilation.
3. Generate and commit `app/pubspec.lock` from the pinned Flutter SDK.
4. Record logs as CI artifacts; never convert a failed native job into an allowed failure.

### Transport gate

1. Test Windows RAS with controlled IKEv2 EAP, SSTP, and L2TP/PSK servers.
2. Test Android `Ikev2VpnProfile` provisioning, consent denial, timeout, network loss, and disconnect on API 30 and current Android.
3. Select maintained, license-compatible OpenVPN 3 and WireGuard backends per platform. Vendor or fetch reproducibly with checksums and license notices.
4. Add protocol-specific integration suites; do not route these protocols through RAS or IKEv2 as substitutes.

### Routing and protection gate

1. Write the Windows WFP architecture threat model. Ordinary route-table entries cannot implement per-app routing.
2. Implement an Android `VpnService` packet transport before enabling package lists.
3. Implement IP policy with local/system route conflict checks and IPv6 parity.
4. Implement a DNS proxy/classifier and explicitly test shared-CDN, DoH/DoT, QUIC, cache expiry, and private resolvers.
5. Implement kill switch as a separately tested platform capability. Ensure transactional cleanup and startup recovery.

### Product/release gate

1. Complete Persian translations (feature bodies and errors remain partially English) and add localization tests.
2. Add profile-scoped DNS/routing/kill-switch settings and migration.
3. Add VPN Gate profile rename/edit UI and fresh latency probes that are clearly distinguished from published ping.
4. Add Windows application discovery/icons after WFP support exists.
5. Add Android app icons and package visibility Play-policy documentation.
6. Build signed release pipelines, installer/uninstaller, upgrade tests, SBOM, and third-party notices.

## Acceptance test policy

- `PASS` requires a command log or real-device artifact from the named platform.
- `IMPLEMENTED` without execution is not `PASS`.
- An API returning success is not connection proof; an OS-confirmed tunnel plus traffic observation is required.
- Connectivity secrets belong only in the protected device-lab secret store.
- Public CI must not connect to arbitrary VPN Gate volunteers as an automated test.
