# OpenVPN engine integration

Android uses the pinned `mysteriumnetwork/openvpn_dart` 0.1.7 plugin and its ics-openvpn native backend. Windows OpenVPN remains available through that plugin; Windows built-in protocols are handled separately through the Windows RAS VPN service (Automatic, PPTP, L2TP/IPsec, SSTP, and IKEv2), not through OpenVPN.

## Windows built-in VPN profiles

On Windows, choose **Windows (built-in)** and select Automatic, PPTP, L2TP/IPsec, SSTP, or IKEv2. Enter the server address and VPN username/password; L2TP additionally needs the provider's IPsec pre-shared key. Profiles are provisioned for the current Windows user and connected by Windows' own `Add-VpnConnection`/RAS (`rasdial`) stack. Credentials and the L2TP key are sent over a private stdin pipe to the system PowerShell process and the PSK is kept in OS-backed secure storage. The VPN server must support the selected tunnel type and authentication method. VPNGate OpenVPN downloads are not L2TP profiles; use its L2TP server, account, and PSK details when selecting L2TP/IPsec.

## OpenVPN profile use

Android and Windows OpenVPN profiles need a complete `.ovpn` configuration. If the configuration has an external `auth-user-pass` directive, enter the matching username/password; secrets remain in secure storage. The profile must include a `remote` directive. Android asks the user to approve VPN access. OpenVPN on Windows may require TAP setup/elevation; this is separate from Windows built-in VPN.

## Explicit limitations

- This integration handles OpenVPN and the listed Windows RAS tunnel types; WireGuard is not registered as an available engine.
- Full-tunnel profile mode only. App/domain/IP split rules are rejected at connect time rather than silently ignored.
- The app's custom DNS and kill-switch controls are not enforced by this integration. Do not treat those controls as protection guarantees.
- A successful package build does not prove a server connection. Real tunnel tests require valid server credentials/configuration and device/network access.
- Android's bundled ics-openvpn engine is GPL-2.0-or-later with upstream additional terms; review licensing obligations before distribution. The plugin wrapper is MIT.
