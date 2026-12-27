# ESMAIRO V Implementation Roadmap

A phase advances only when its acceptance evidence exists. Source presence alone establishes at most `IMPLEMENTED`.

| Phase | Scope | Current evidence | Exit evidence required |
|---:|---|---|---|
| 1 | Repository audit | `IMPLEMENTED`, `TEST VERIFIED` | engineering audit, roadmap, compatibility matrix, and repository-contract checks |
| 2 | Repair Windows native build | `IMPLEMENTED`, `BUILD VERIFIED` | satisfied by Windows 2022 Actions build `52086392783` |
| 3 | Establish real Windows VPN | transport and domain/IP route policy: `IMPLEMENTED`, `BUILD VERIFIED`; lifecycle/route host logic: `TEST VERIFIED`; device validation: `BLOCKED` | controlled IKEv2, SSTP, and L2TP connects; server-observed client; route/DNS evidence; clean disconnect |
| 4 | Windows application routing | `NOT IMPLEMENTED` | signed WFP callout/redirect design and packet-capture tests by executable identity |
| 5 | Windows domain/IP routing | connect-time domain snapshot and IPv4/IPv6 IP/CIDR/range routes: `IMPLEMENTED`, `BUILD VERIFIED`, host logic `TEST VERIFIED`; dynamic DNS/device proof `BLOCKED` | Windows device route/traffic/reconnect/cleanup tests; dynamic DNS classifier only if product requirements exceed snapshot semantics |
| 6 | Android VPN transport | IKEv2 API 30+ and WireGuard API 26+: `IMPLEMENTED`, `BUILD VERIFIED`; capability policy `TEST VERIFIED` | API 26/30/current physical-device tests and authorized peers |
| 7 | Android application routing | WireGuard package allow/exclude: `IMPLEMENTED`; other protocols `NOT IMPLEMENTED` | physical-device package traffic tests and lifecycle evidence |
| 8 | Android domain/IP routing | WireGuard static IPv4/IPv6 host/CIDR/range routing: `IMPLEMENTED`, `BUILD VERIFIED`, policy `TEST VERIFIED`; domain routing and IKEv2 policy routes: `NOT IMPLEMENTED` | device traffic/route proof; packet-forwarder/domain policy and encrypted-DNS limitations |
| 9 | VPN Gate shared profiles | `IMPLEMENTED`, `TEST VERIFIED`; compatible transport connection `BLOCKED` | real compatible server connects without automating volunteer endpoints in public CI |
| 10 | DNS protection and kill switch | `NOT IMPLEMENTED` | leak suite, crash/forced-loss/reboot tests, cleanup proof |
| 11 | Complete Flutter UI/localization scope | Persian RTL default and primary feature copy `IMPLEMENTED`; accessibility/device review `BLOCKED` | complete error-copy review, accessibility/golden/device tests |
| 12 | Integration and release | unsigned minified APK, Windows Release ZIP, and dependency-derived CycloneDX SBOM: `IMPLEMENTED`, `BUILD VERIFIED`; direct license inventory `IMPLEMENTED`; production release `BLOCKED` | signed APK/AAB, signed Windows installer, validated signing/provenance, full device matrix |

## Immediate work queue

### Build gate

1. `BUILD VERIFIED` — Windows Flutter runner, C++ RAS plugin, route-policy engine, Android backends, Flutter application, minified unsigned APK, Windows unsigned Release ZIP, and release CycloneDX SBOM in Actions run `52110427419`.
2. `TEST VERIFIED` — injected Windows RAS profile/lifecycle and route-policy assertions, including credential-safe monitored-loss re-dial, route reinstallation, rollback, durable ownership recovery, cleanup retry, IPv4/IPv6/range parsing, and connect-time DNS snapshots, in the same run.
3. `BUILD VERIFIED` — Android debug APK, platform IKEv2, and WireGuard source in the same run.
4. `TEST VERIFIED` — Android JVM policy, Flutter analysis/unit tests, and repository-contract checks in the same run.
5. `app/pubspec.lock` is committed and CI resolves it with `--enforce-lockfile`.
6. Continue recording logs as CI artifacts; never convert a failed native job into an allowed failure.

### Transport gate

1. Test Windows RAS with controlled IKEv2 EAP, SSTP, and L2TP/PSK servers.
2. Test Android `Ikev2VpnProfile` provisioning, consent denial, timeout, network loss, and disconnect on API 30 and current Android.
3. Select maintained, license-compatible OpenVPN backends and a Windows WireGuard backend. Android now pins the official WireGuard tunnel library; retain checksum/license/SBOM review.
4. Add protocol-specific integration suites; do not route these protocols through RAS or IKEv2 as substitutes.

### Routing and protection gate

1. Write the Windows WFP architecture threat model. Ordinary route-table entries cannot implement per-app routing.
2. Device-test the official Android WireGuard `VpnService` package lists; do not enable package lists for platform IKEv2 or absent transports.
3. Device-validate the implemented Windows IP policy, including IPv4/IPv6 parity, route conflicts, reconnect, remote loss, and cleanup.
4. Decide whether connect-time domain snapshots satisfy the product contract; otherwise implement a DNS proxy/classifier and explicitly test shared-CDN, DoH/DoT, QUIC, cache expiry, and private resolvers.
5. Implement kill switch as a separately tested platform capability. Ensure transactional cleanup and startup recovery.

### Product/release gate

1. Complete Persian error-copy/accessibility review and add localization/golden/device tests; primary feature flows are localized.
2. Add profile-scoped DNS/routing/kill-switch settings and migration.
3. Add VPN Gate profile rename/edit UI and fresh latency probes that are clearly distinguished from published ping.
4. Add Windows application discovery/icons after WFP support exists.
5. Add Android app icons and package visibility Play-policy documentation.
6. Build signed release pipelines, installer/uninstaller, upgrade tests, SBOM signature/provenance validation, and third-party notices.

## Acceptance test policy

- Capability evidence uses only `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED`, `DEVICE VERIFIED`, `NOT IMPLEMENTED`, and `BLOCKED`.
- `BUILD VERIFIED`, `TEST VERIFIED`, or `DEVICE VERIFIED` requires a command log or device artifact from the named platform.
- `IMPLEMENTED` without execution is not `BUILD VERIFIED`, `TEST VERIFIED`, or `DEVICE VERIFIED`.
- An API returning success is not connection proof; `DEVICE VERIFIED` requires an OS-confirmed tunnel plus traffic observation.
- Connectivity secrets belong only in the protected device-lab secret store.
- Public CI must not connect to arbitrary VPN Gate volunteers as an automated test.
