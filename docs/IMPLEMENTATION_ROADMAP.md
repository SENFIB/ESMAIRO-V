# ESMAIRO V Implementation and Evidence Roadmap

A phase advances only when its named evidence exists. Source presence establishes at most `IMPLEMENTED`.

| Phase | Scope | Current evidence | Remaining exit evidence |
|---:|---|---|---|
| 1 | Audit/contracts | `IMPLEMENTED`, `TEST VERIFIED` | maintain contracts as capabilities change |
| 2 | Windows build | `IMPLEMENTED`, `BUILD VERIFIED` | satisfied on Windows 2022 CI |
| 3 | Windows RAS/OpenVPN transport | RAS IKEv2/L2TP/SSTP and external OpenVPN adapter `IMPLEMENTED`, `BUILD VERIFIED`; lifecycle `TEST VERIFIED` where host-tested | controlled Windows 10/11 endpoint/device matrix and installed OpenVPN engine |
| 4 | Windows application routing | `NOT IMPLEMENTED` | signed redirect/callout + forwarding design and per-executable packet proof |
| 5 | Windows domain/IP routes | `IMPLEMENTED`, `BUILD VERIFIED`, host `TEST VERIFIED` | live traffic/reconnect/cleanup proof; dynamic classifier only if snapshot semantics are insufficient |
| 6 | Android transport | WireGuard API 26+, IKEv2 API 30+, and external OpenVPN adapter `IMPLEMENTED`, `BUILD VERIFIED`; routing/retry and API 33+ IKEv2 ownership-state policy `TEST VERIFIED` | physical-device/authorized-peer/API 30–current matrix and installed OpenVPN app |
| 7 | Android app routing | WireGuard `IMPLEMENTED`, `BUILD VERIFIED`; IKEv2 `NOT IMPLEMENTED` | package traffic proof |
| 8 | Android domain/IP routing | WireGuard static IP `IMPLEMENTED`, `BUILD VERIFIED`, policy `TEST VERIFIED`; domain/IKEv2 policy routes `NOT IMPLEMENTED` | device proof or a separately reviewed packet-forwarder/classifier architecture |
| 9 | VPN Gate profiles | discovery/profile management `IMPLEMENTED`, `TEST VERIFIED`; connection `BLOCKED` by external-engine/device availability | authorized manual endpoint evidence with the selected engine |
| 10 | Protection | Windows WFP + Android system-lockdown gate `IMPLEMENTED`, `BUILD VERIFIED`, host-policy `TEST VERIFIED` | crash/reboot/network-change/leak device suites |
| 11 | Flutter/localization | Persian RTL default + English selector `IMPLEMENTED`, `BUILD VERIFIED`, shared tests `TEST VERIFIED` | accessibility/golden/manual device review |
| 12 | Packaging | unsigned APK/AAB/ZIP/MSI/SBOM `BUILD VERIFIED`; hosted MSI lifecycle `TEST VERIFIED` | signatures, provenance/vulnerability review, upgrade matrix, device release gate |

## Completed build and package gates

- GitHub Actions run `52163461798` passed repository contracts, Flutter analysis/tests, Android build/JVM tests, and Windows build/RAS-route-WFP CTest for commit `d7f0fa3`.
- GitHub Actions run `52163973546` produced unsigned APK, AAB, Windows ZIP, WiX MSI, checksums, validation logs, and a CycloneDX SBOM for the same commit.
- The same release run executed the recovery utility on a clean host, silently installed the MSI, verified cleanup-utility deployment, silently uninstalled, and verified removal.
- Final lifecycle hardening refreshes native capabilities on every connect, preserves WFP until stale Windows routes/RAS state are cleaned, and corroborates Android API 33+ IKEv2 networks with app-owned platform profile state.
- Release dispatch avoids duplicate debug jobs; release jobs perform their own analysis/tests and packaging.
- A self-hosted connectivity workflow plus Windows/Android evidence harnesses are `IMPLEMENTED` but remain `BLOCKED` without authorized lab inputs.

## Remaining technically independent work

### Transport

1. Validate the separately maintained, license-compatible external OpenVPN adapters with an authorized installed engine and controlled endpoint; profile import or adapter source alone is not connectivity support.
2. Integrate Windows WireGuard with pinned provenance, service/adapter ownership, recovery, and tests.
3. Integrate SoftEther only if a maintained redistributable client architecture and licensing/security review are accepted.
4. Add Android certificate/KeyChain IKEv2 and API 26–29 IKEv2 only with legitimate platform/backend support.

These items require substantial new third-party transport ownership and are not substituted through RAS, WireGuard, or profile metadata.

### Routing and protection

1. Windows per-app routing requires a signed WFP redirect/callout and forwarding path; ordinary route entries or ALE permit/block rules cannot redirect an executable.
2. Android domain routing requires an actual packet/DNS classification design and explicit handling of DoH/DoT, QUIC, shared CDNs, cache expiry, and private resolvers.
3. Device-test Windows WFP strict/unexpected-disconnect behavior across crash, reboot, sleep, network transitions, IPv4/IPv6, and active uninstall.
4. Device-test Android Always-on lockdown and WireGuard/IKEv2 behavior across OEMs; the app cannot programmatically enable the system setting.
5. Extend DNS protection only with honest scope: current Windows policy covers classic TCP/UDP 53, not arbitrary encrypted DNS.

### Release

1. Run authorized Windows and Android connectivity matrices and archive snapshots from `.github/workflows/connectivity-validation.yml`.
2. Add organization-owned Android and Authenticode signing identities, timestamping, signature verification, and protected release environments.
3. Validate MSI upgrade/downgrade/rollback, active-tunnel uninstall, reboot, and clean Windows 10/11 behavior.
4. Review/sign the SBOM, add provenance attestations, vulnerability triage, publisher/SmartScreen planning, and a security contact.
5. Complete Persian/English accessibility and manual device UI review.

## Acceptance policy

- Only `IMPLEMENTED`, `BUILD VERIFIED`, `TEST VERIFIED`, `DEVICE VERIFIED`, `NOT IMPLEMENTED`, and `BLOCKED` are evidence states.
- Compile, host tests, package install, and device traffic are different evidence classes.
- `DEVICE VERIFIED` requires an OS-confirmed tunnel plus authorized traffic/DNS/route observations; it cannot be inferred from mocks or CI compilation.
- Connectivity secrets belong only in the protected lab secret store.
- Public CI must never automate arbitrary VPN Gate volunteers.
