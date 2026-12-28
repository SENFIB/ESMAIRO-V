# ESMAIRO V Engineering Audit

**Audit date:** 2026-12-27  
**Audited baseline:** `484fbe03a59cdd8a6153bb9be4b429633437177b`  
**Scope:** all 56 tracked files at the baseline, including Flutter/Dart, Android/Kotlin, Windows/C++, build files, documentation, tests, and scripts.

## Executive finding

The baseline was a UI-heavy prototype and did **not** contain a functional VPN transport. Its README claimed a “complete, real, and buildable source tree,” but the repository could not build and both native packet paths discarded packets or reported success without a protocol transport. The project was therefore not safe to release or describe as a working VPN client.

This branch removes false success paths and establishes a versioned native contract; Windows RAS transports for L2TP/IPsec, IKEv2, and SSTP; dual-stack domain/IP route policy; persistent WFP kill-switch and classic-DNS egress policy; Android platform IKEv2 API 30+; official Android WireGuard GoBackend API 26+; and external-dependency OpenVPN process/AIDL adapters. GitHub Actions builds native targets, runs deterministic RAS/route/WFP/Android policy tests, emits unsigned APK/AAB/ZIP/MSI/SBOM artifacts, and validates clean hosted MSI install/uninstall when those jobs pass. No transport, route, firewall, or DNS behavior is `DEVICE VERIFIED`. SoftEther, Windows WireGuard, Windows application routing, Android domain routing, and dynamic DNS classification remain `NOT IMPLEMENTED` and fail closed rather than being simulated. OpenVPN requires a separately installed authorized engine and remains `NOT VERIFIED` on a real server/device.

The final stabilization pass also closed two lifecycle races: Windows now preserves persistent WFP protection until stale route/RAS cleanup succeeds, and every Dart connect refreshes volatile native capabilities. Android API 33+ platform IKEv2 now corroborates `TRANSPORT_VPN` with the calling app's `VpnProfileState`, discards stale restored ownership, surfaces terminal platform state, and uses the session-returning start API; API 30–32 retains the available network-callback path. These paths are `IMPLEMENTED`, `BUILD VERIFIED`, and policy/contract `TEST VERIFIED`, not `DEVICE VERIFIED`.

## Baseline inventory

| Area | Files found | Baseline condition |
|---|---:|---|
| Flutter application/domain/data | 28 Dart files | UI and a pure rule resolver; multiple compile/security defects |
| Flutter tests | 2 | One test was internally contradictory and could not pass |
| Android | manifest, Gradle files, 3 Kotlin files | `VpnService` created a TUN then read and discarded every packet |
| Windows | runner plus 3 native files | incomplete runner/CMake and a non-functional Wintun/WFP sketch |
| CI/CD | 0 workflow files | README claim that GitHub Actions existed was false |
| Documentation | README, architecture, test report | materially overstated implementation and test status |

## Critical findings at the baseline

### C-01 — False connected state on Android

`EsmairoVpnService` assigned a hard-coded `10.10.10.2/24` TUN address, consumed packets from the TUN, and discarded them. It then emitted `connected`. No WireGuard, OpenVPN, IKEv2, L2TP, SSTP, or SoftEther transport existed. This could black-hole traffic while presenting a successful connection.

**Remediation:** the packet-dropping service and manifest declaration were removed. Android now exposes only `VpnManager` + `Ikev2VpnProfile` on API 30+, verifies that Android reports an actual VPN network, and reports all other protocols unavailable.

### C-02 — False connected state on Windows

The Windows plugin ignored all requested profile data, attempted to start a Wintun ring with a hard-coded address, ignored all return values, and emitted `connected`. No encryption/transport backend existed. The Wintun receive loop had no forwarder.

**Remediation:** the non-functional Wintun sketch was removed from the source tree. A protocol-specific Windows RAS backend now creates an ephemeral phonebook entry, stores credentials through RAS for the dial operation, calls `RasDialW`, verifies `RASCS_Connected`, exposes genuine RAS byte counters, hangs up, and deletes the ephemeral entry. IPv4 and IPv6 remote-default-gateway options are configured. A narrow injected API seam tests profile strategy, credentials, dial verification, reconnect, statistics, timeout/error recovery, deletion retry, and owned-entry restart cleanup without creating real connections. The plugin enumerates and cleans only `ESMAIRO-V-` RAS state on startup and reports numeric native errors. After monitoring failure it emits `reconnecting` and attempts three 1/2/4-second re-dials through the existing Windows-managed credential entry, without retaining plaintext passwords/PSKs; each attempt refreshes and transactionally reinstalls route policy, while exhaustion performs full cleanup. It supports L2TP/IPsec, IKEv2 EAP, and SSTP with RAS full routing or explicit native split/bypass domain/IP routes.

### C-03 — Dangerous and incomplete WFP “kill switch”

The baseline installed a broad IPv4 block filter without a valid permit for the VPN server/adapter, ignored the user setting, omitted IPv6, used an invalid raw executable-path blob instead of `FwpmGetAppIdFromFileName`, and never removed filters. `AddIpRule` created an all-zero mask because parsing was omitted.

**Remediation:** the unsafe filter code was removed and replaced by an owned persistent WFP provider/sublayer with atomic dual-stack rules. Strict pre-connect permits loopback and resolved endpoint addresses before default block; connected policies permit the verified tunnel interface and explicit direct prefixes, preserve split semantics, enforce disabled address families, and optionally block classic TCP/UDP DNS port 53 off tunnel. Startup, disconnect, failure recovery, and MSI uninstall use idempotent owned-state cleanup. This is `IMPLEMENTED`, `BUILD VERIFIED`, and planner/lifecycle `TEST VERIFIED`; leak/crash/reboot behavior remains `BLOCKED` without a Windows device lab.

### C-04 — Credentials serialized in profile metadata

`WireGuardConfig.toJson()` serialized the private key and `Ikev2Config.toJson()` serialized the PSK. The accompanying test simultaneously expected the private key to be absent and to round-trip from the same JSON, so it was impossible to pass.

**Remediation:** persisted profile models contain only non-secret data. Passwords, WireGuard private keys, and PSKs use `SecretStore`/`flutter_secure_storage`; legacy JSON is migrated into secure storage and rewritten. Credentials are sent to native code only in the connect call.

### C-05 — Windows project was not buildable

The root `app/windows/CMakeLists.txt`, Flutter-managed CMake file, generated registrant, manifest, and resources were absent. Runner code called methods that did not exist (`CreateAndShow`, `GetFlutterViewId`), the VPN plugin source was not part of the target, and `RegisterVpnPlugin` was therefore unresolved.

**Remediation:** the runner was replaced with the standard Flutter Windows scaffold and explicit RAS/plugin build wiring. The Windows 2022 CI runner compiled and linked the Flutter executable, C++ plugin, and RAS engine successfully in Actions run `52086392783`; this remediation is `BUILD VERIFIED` but not `DEVICE VERIFIED`.

### C-06 — Android project had build errors

The manifest referenced `tools:ignore` without declaring the `tools` namespace. The only style recursively inherited from itself and required a Material library that was not declared. Kotlin used `FileInputStream` without importing it. Root Gradle/wrapper scaffolding was incomplete.

**Remediation:** manifest and platform themes were repaired, fake service permissions were removed, root Gradle/wrapper launchers and the official Gradle wrapper JAR were added, and Kotlin was replaced by platform-IKEv2 integration. The debug APK compiled successfully in Actions run `52086392783`; this remediation is `BUILD VERIFIED` but not `DEVICE VERIFIED`.

### C-07 — No CI despite documentation claims

No `.github/workflows` directory existed.

**Remediation:** separate repository-contract, Flutter, Android, and Windows jobs now exist. Real connectivity remains a disabled device-lab gate and cannot report a synthetic pass.

## High findings

| ID | Finding | Current disposition |
|---|---|---|
| H-01 | Static registry advertised WireGuard, OpenVPN, IKEv2, and generic built-in as implemented on every platform | Replaced with protocol/platform descriptors and runtime capability negotiation |
| H-02 | Connection lifecycle omitted most required states and marked “last connected” when a command was merely accepted | Formal state machine added; history updates only on native `connected` event |
| H-03 | Native interface was unversioned and errors were flattened into strings | Interface v1 and stable structured error codes added |
| H-04 | No VPN Gate feature, discovery, defaults, favorites, or naming allocator | Dedicated section, official CSV parser, contextual defaults, favorites/history, and serialized lowest-unused naming added |
| H-05 | Profile names were not unique; writes were not serialized | Case-insensitive naming, in-process mutation queue, OS file lock, and metadata reload added |
| H-06 | Split rules accepted malformed CIDRs and an out-of-range prefix could throw | Validation and fail-closed prefix/range handling added |
| H-07 | `ChangeNotifier` was used without importing Flutter foundation in three repositories | Imports and repository implementations repaired |
| H-08 | Android requested `QUERY_ALL_PACKAGES`, creating Play policy risk | Replaced with a launcher-intent `<queries>` declaration |
| H-09 | Persian was not default and no locale state existed | Persian locale/RTL default, English selector, and localized primary feature flows added; device accessibility/manual copy review remains blocked |

## Native backend truth table after remediation

| Capability | Windows | Android | Applicable evidence states |
|---|---|---|---|
| L2TP/IPsec transport | RAS full/split/bypass domain/IP routing | no backend | Windows: `IMPLEMENTED`, `BUILD VERIFIED`; Android: `NOT IMPLEMENTED` |
| IKEv2/IPsec transport | RAS EAP with full/split/bypass domain/IP routing | `VpnManager` API 30+, EAP/PSK, full tunnel only; API 33+ profile-state corroboration | Windows and Android: `IMPLEMENTED`, `BUILD VERIFIED`; Android lifecycle policy `TEST VERIFIED` |
| SSTP transport | RAS full/split/bypass domain/IP routing | no backend | Windows: `IMPLEMENTED`, `BUILD VERIFIED`; Android: `NOT IMPLEMENTED` |
| RAS profile/lifecycle coordinator | strategy, credentials, verification, reconnect, timeout, cleanup, restart recovery | not applicable | `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED` |
| Kill switch / DNS egress | persistent dual-stack WFP; classic DNS port-53 off-tunnel guard | system Always-on lockdown gate; WireGuard in-tunnel DNS constraints | `IMPLEMENTED`, `BUILD VERIFIED`, host policy `TEST VERIFIED`; device evidence `BLOCKED` |
| OpenVPN transport | external OpenVPN Community process + handshake/new-interface/DNS verification | external OpenVPN for Android AIDL + new-VPN-network/DNS verification | adapters `IMPLEMENTED`, `BUILD VERIFIED`; engines are not bundled; real auth/traffic/device evidence `BLOCKED` |
| WireGuard transport | profile model only | official tunnel GoBackend, handshake-gated state, counters, app + bounded dual-stack IP routing, bounded underlay-loss/backend restart | Windows: `NOT IMPLEMENTED`; Android: `IMPLEMENTED`, `BUILD VERIFIED`; routing/retry predicates `TEST VERIFIED`; device evidence blocked |
| SoftEther transport | VPN Gate format metadata only | no backend | `NOT IMPLEMENTED` |
| PPTP transport | disabled by policy | disabled by policy | `NOT IMPLEMENTED` |

`BUILD VERIFIED` means the native source compiled and linked. The RAS coordinator's `TEST VERIFIED` state applies only to deterministic fake-API lifecycle assertions; it does not imply real authentication, traffic flow, route correctness, or DNS behavior. No native transport in this table is currently `DEVICE VERIFIED`.

## Routing audit

The pure Dart priority resolver is deterministic and its Python mirror executes successfully. That resolver is **policy logic, not packet enforcement**.

- Android platform IKEv2 cannot apply app lists, domain rules, or custom routes. Non-full mode is rejected. Android WireGuard applies app allow/exclude lists through the official library and static dual-stack host/CIDR/range rules through bounded `AllowedIPs` intersection/subtraction. Domain rules, mixed app+IP split inclusions, and overlapping opposite-choice rules remain rejected.
- Windows RAS has native route-table enforcement for domain and IP/CIDR/range rules in full, split, and bypass modes. It snapshots direct routes before dialing, journals exact route ownership before mutation, installs VPN routes only after identifying the connected RAS interface, rolls back partial installation, removes owned routes before hang-up, and retries journaled stale-route cleanup before stale RAS teardown on restart.
- Windows domain routing resolves A/AAAA addresses once during connection preparation. It has no dynamic DNS proxy or per-flow hostname classifier; shared-CDN/private-resolver and post-connect DNS changes are not attributed.
- Opposite VPN/direct rules with overlapping prefixes fail closed because route-table longest-prefix behavior cannot reproduce arbitrary per-flow priority.
- Windows application rules still fail closed because no signed WFP redirect/callout layer exists.
- Windows WFP protection is implemented for strict/full/split/bypass and unexpected-disconnect policy, but has no `DEVICE VERIFIED` leak/crash/reboot evidence. Android protection is accepted only when system Always-on lockdown is detected and full-tunnel constraints hold.

## Test environment and evidence

Available locally: Linux and Python 3.11.  
Unavailable locally: Flutter/Dart, Java/Android SDK, CMake/MSVC/Windows SDK, Android device, Windows administrator access, and a controlled VPN server.

Executed locally during the audit:

- `python3 scripts/splittunnel_engine.py` — `TEST VERIFIED` for the reference policy cases only.
- `python3 scripts/verify_repository.py` — `TEST VERIFIED` for repository source contracts only.

Current source/build/test evidence is GitHub Actions run `52163461798` for commit `d7f0fa3`:

- Flutter 3.24.5 analysis and unit tests — `TEST VERIFIED`.
- Android debug APK/Kotlin and JVM transport/routing/lockdown/retry policy tests — `BUILD VERIFIED`, `TEST VERIFIED`.
- Windows 2022 Flutter/C++ RAS, route, WFP, and recovery build plus all CTest suites — `BUILD VERIFIED`, `TEST VERIFIED`.
- Repository contracts and Python routing reference — `TEST VERIFIED`.

Release evidence is Actions run `52163973546` for the same commit:

- unsigned release APK and AAB — `BUILD VERIFIED`;
- unsigned Windows ZIP and WiX MSI — `BUILD VERIFIED`;
- clean-host recovery utility execution, silent MSI install, deployed-cleanup verification, silent uninstall, and removal verification — `TEST VERIFIED`;
- deterministic CycloneDX 1.5 inventory from locked pub packages and Android runtime dependencies — `IMPLEMENTED`, `BUILD VERIFIED`.

Native connectivity remains `BLOCKED` because no controlled Windows/Android device lab and VPN endpoints are available. Hosted compilation and fake-API lifecycle tests are not authentication, route, DNS, leak, or traffic evidence.

## Remaining release blockers

1. Run authorized Windows RAS and Android IKEv2/WireGuard endpoint/device matrices, including authentication, traffic, routes, DNS, forced loss, process death, reboot, and restoration.
2. Integrate maintained OpenVPN and Windows WireGuard transports; integrate SoftEther only with accepted ownership/licensing/security design.
3. Build a signed Windows per-app redirect/callout + forwarding path and Android domain-classification path if those requirements remain; route entries are not app routing.
4. Device-test the implemented Windows WFP and Android system-lockdown protection, including IPv4/IPv6, crash, reboot, sleep, network changes, and active uninstall.
5. Add leak testing and any required encrypted-DNS controls; current Windows policy is explicitly limited to classic TCP/UDP port 53.
6. Complete Persian/English accessibility/manual device review.
7. Add production Android/AuthentiCode identities, signature verification, provenance/vulnerability review, and clean upgrade/downgrade/rollback matrices. The unsigned MSI lifecycle and SBOM pipeline are already hosted-test verified.
