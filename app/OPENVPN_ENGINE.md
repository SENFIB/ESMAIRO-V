# OpenVPN engine integration

The app now integrates the pinned `mysteriumnetwork/openvpn_dart` 0.1.7 plugin for OpenVPN on Android and Windows. Its Android backend uses the ics-openvpn native engine; Windows uses the plugin's bundled OpenVPN executable and TAP support. The Git dependency is pinned to a tag and the Flutter workflow is pinned to the plugin's required Flutter 3.47.9.

## Profile use

Add an OpenVPN profile and paste a complete `.ovpn` configuration. If the configuration has an external `auth-user-pass` directive, enter the matching username/password in the profile; secrets remain in the secure store and are supplied to the native engine only at connect time. A profile must include a `remote` directive. Android will ask the user to approve VPN access. Windows requires administrator elevation for TAP setup and OpenVPN network changes; launch the app with **Run as administrator**. The build deliberately keeps Flutter's stock Windows manifest because the elevation-manifest merge fails in the current CI runner.

## Explicit limitations

- This integration handles OpenVPN only; WireGuard and IKEv2 are not registered as available engines.
- Full-tunnel profile mode only. App/domain/IP split rules are rejected at connect time rather than silently ignored.
- The app's custom DNS and kill-switch controls are not enforced by this integration. Do not treat those controls as protection guarantees.
- A successful package build does not prove a server connection. Real tunnel tests require valid server credentials/configuration and device/network access.
- Android's bundled ics-openvpn engine is GPL-2.0-or-later with upstream additional terms; review licensing obligations before distribution. The plugin wrapper is MIT.
