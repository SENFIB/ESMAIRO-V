# Third-Party Dependency and License Review

**Review date:** 2026-12-27. This is an engineering inventory, not legal advice. Exact notices and source-offer obligations must be regenerated from the locked dependency graph for every production release.

## Direct build/runtime dependencies

| Component | Pinned/direct version | Declared upstream license | Distribution note |
|---|---:|---|---|
| Flutter SDK / Dart SDK | Flutter 3.24.5 bundle | BSD-3-Clause and component notices | retain Flutter third-party notices |
| provider | 6.1.2 | MIT | include copyright/license notice |
| flutter_secure_storage | 9.2.2 | BSD-3-Clause | review transitive platform storage libraries |
| shared_preferences | 2.3.2 | BSD-3-Clause | review platform plugin transitives |
| uuid | 4.5.0 | MIT | include copyright/license notice |
| flutter_lints | 4.0.0, development only | BSD-3-Clause | not normally shipped as runtime code |
| AndroidX Core KTX | 1.13.1 | Apache-2.0 | include Apache 2.0 notice |
| WireGuard Android tunnel | 1.0.20230706 | Apache-2.0 | official embeddable GoBackend; include library/native notices |
| Android desugar JDK libraries | 2.0.3 | GPL-2.0-with-Classpath-Exception and component notices | include required notices and SBOM entries |
| Kotlin Gradle/plugin/runtime | 1.9.22/toolchain | Apache-2.0 | include applicable notices |
| Android Gradle Plugin | 8.1.0, build only | Apache-2.0 | build tool; retain provenance |
| Gradle wrapper | 8.3, build only | Apache-2.0 | official wrapper JAR is committed |
| JUnit | 4.13.2, test only | EPL-1.0 | not shipped in application runtime |
| Shabnam font | upstream archived `rastikerdar/shabnam-font`, bundled TTF weights 300/400/500/700 | SIL Open Font License 1.1; embedded Latin glyphs derived from Roboto under Apache-2.0 | full upstream notice is bundled at `app/assets/fonts/OFL-Shabnam.txt` |

The MIT `LICENSE` at repository root covers ESMAIRO V-owned source. Windows RAS, IP Helper, and Android VPN framework calls use operating-system SDK APIs; their redistributable/runtime terms are governed by the corresponding platform SDK and OS agreements.

## Deliberately not bundled

No OpenVPN, SoftEther, Wintun, DNS-proxy, or WFP callout third-party packet engine is bundled. The repository contains OpenVPN external-API AIDL declarations and the `APIVpnProfile` client stub; its upstream copyright/exemption notice is retained. The Windows OpenVPN Community executable/driver and Android OpenVPN for Android application are separate authorized dependencies, not distributed by this repository. Android WireGuard uses the official Apache-2.0 tunnel library; Windows WireGuard remains absent. Profiles and registry metadata for absent engines must not be mistaken for a distributed implementation. Release CI also emits a CycloneDX inventory of locked pub packages and the resolved Android runtime classpath; that machine-readable inventory supplements rather than replaces this license notice and human license review.

Before adding one of these engines:

1. identify the exact maintained upstream project and security owner;
2. pin a source/binary revision and verify checksums/signatures;
3. review license compatibility, linking model, trademarks, patents, and source/disclosure obligations;
4. inventory transitive native dependencies and supported ABIs;
5. add notices and machine-readable SBOM entries;
6. define an update/CVE response process;
7. run platform build, unit, integration, and controlled-device tests.

## Release generation

A production pipeline must derive notices and an SBOM from `app/pubspec.lock`, Gradle dependency locks/reports, Flutter SDK notices, and any native package manifests. The generated files must be compared with this reviewed direct-dependency inventory and attached to the signed release.
