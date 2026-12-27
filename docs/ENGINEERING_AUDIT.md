# ESMAIRO V Engineering Audit

**Audit date:** 2026-12-27  
**Audited baseline:** `484fbe03a59cdd8a6153bb9be4b429633437177b`  
**Scope:** all 56 tracked files at the baseline, including Flutter/Dart, Android/Kotlin, Windows/C++, build files, documentation, tests, and scripts.

## Executive finding

The baseline was a UI-heavy prototype and did **not** contain a functional VPN transport. Its README claimed a “complete, real, and buildable source tree,” but the repository could not build and both native packet paths discarded packets or reported success without a protocol transport. The project was therefore not safe to release or describe as a working VPN client.

This branch removes the false success paths, establishes a versioned native contract, adds a genuine Windows RAS backend for L2TP/IPsec, IKEv2, and SSTP, native Windows IPv4/IPv6 domain/IP route policy, Android's platform IKEv2 backend for API 30+, and the official Android WireGuard GoBackend for API 26+. GitHub Actions builds all current native targets and executes deterministic Windows route/lifecycle and Android policy tests. No transport or route policy has `DEVICE VERIFIED` evidence. OpenVPN, SoftEther, Windows WireGuard, Windows application routing, dynamic DNS classification, and kill-switch work remain `NOT IMPLEMENTED` and are reported as unavailable rather than silently simulated.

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

**Remediation:** this code was removed. Kill switch defaults to disabled. Native backends reject a non-disabled kill-switch policy until an audited implementation exists.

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
| IKEv2/IPsec transport | RAS EAP with full/split/bypass domain/IP routing | `VpnManager` API 30+, EAP/PSK, full tunnel only | Windows and Android: `IMPLEMENTED`, `BUILD VERIFIED` |
| SSTP transport | RAS full/split/bypass domain/IP routing | no backend | Windows: `IMPLEMENTED`, `BUILD VERIFIED`; Android: `NOT IMPLEMENTED` |
| RAS profile/lifecycle coordinator | strategy, credentials, verification, reconnect, timeout, cleanup, restart recovery | not applicable | `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED` |
| OpenVPN transport | profile/discovery model only | profile/discovery model only | `NOT IMPLEMENTED` |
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
- There is no genuine kill switch in the branch; non-disabled policy is rejected.

## Test environment and evidence

Available locally: Linux and Python 3.11.  
Unavailable locally: Flutter/Dart, Java/Android SDK, CMake/MSVC/Windows SDK, Android device, Windows administrator access, and a controlled VPN server.

Executed locally during the audit:

- `python3 scripts/splittunnel_engine.py` — `TEST VERIFIED` for the reference policy cases only.
- `python3 scripts/verify_repository.py` — `TEST VERIFIED` for repository source contracts only.

Current evidence was executed by GitHub Actions run `52108862014` for commit `12bc39d`:

- Flutter 3.24.5 analysis and unit tests — `TEST VERIFIED`.
- Windows 2022 Flutter/C++ RAS and route-policy executable build — `BUILD VERIFIED`.
- Injected native RAS lifecycle and domain/IP route-policy assertions under CTest, including credential-safe monitored-loss re-dial and route reinstallation with no real phonebook or route-table changes — `TEST VERIFIED`.
- Android debug and minified unsigned release APK builds, including IKEv2 reconnect/cleanup and WireGuard dual-stack IP route algebra, underlay-loss recovery, bounded backend restart, current-attempt handshake, and cleanup hardening — `BUILD VERIFIED`; pure JVM policy tests (including IP intersection/subtraction/range rejection, retry/backoff, and handshake predicates) are `TEST VERIFIED`.
- Windows Release build, CTest, unsigned ZIP packaging, and SHA-256 manifest — `BUILD VERIFIED`, `TEST VERIFIED`; signing and installation are not verified.
- Deterministic CycloneDX 1.5 inventory from locked pub packages and the Android release runtime classpath — `IMPLEMENTED`, `BUILD VERIFIED`; vulnerability analysis, signature, and provenance attestation remain release work.
- Repository contracts and Python routing reference — `TEST VERIFIED`.

Native connectivity remains `BLOCKED` because no controlled Windows/Android device lab and VPN endpoints are available. Hosted compilation and fake-API lifecycle tests are not authentication, route, DNS, leak, or traffic evidence.

## Remaining release blockers

1. Validate Windows RAS against controlled IKEv2 EAP, L2TP/PSK, and SSTP endpoints, including traffic, routes, DNS, forced loss, restart, and clean disconnect.
2. Validate Android IKEv2 against controlled servers, including disconnect and DNS restoration.
3. Integrate maintained OpenVPN and Windows WireGuard transports; device-test the official Android WireGuard transport before release.
4. Build signed WFP application routing, dynamic DNS attribution if required, and remaining Android protocol policy-routing implementations; Windows route-table rules are not application routing, and Android WireGuard app/static-IP rules do not provide domain or cross-protocol enforcement.
5. Implement and test kill-switch firewall/lockdown behavior, including crash recovery and IPv6.
6. Add DNS proxy/leak tests and document DoH/DoT/QUIC limitations.
7. Complete Persian accessibility/manual copy review and device UI tests.
8. Add release signing, Windows installer/uninstaller, and SBOM signature/provenance review; the lockfile, generated dependency SBOM, and direct third-party notices now exist.
