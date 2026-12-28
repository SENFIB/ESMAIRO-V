# VPN Gate Integration

## Scope and trust model

ESMAIRO V consumes the official public VPN Gate CSV endpoint at runtime. VPN Gate is a directory of volunteer relay servers, not infrastructure controlled by this project. Published values can be stale or malicious. The application therefore treats directory data as untrusted input and never turns discovery into connection proof.

## Implemented behavior

- Dedicated discover, manual-add, and saved-profile UI.
- Bounded HTTP response size and timeout.
- Quoted CSV parsing and field validation.
- IP validation and Base64 decoding of published OpenVPN configuration.
- Published protocol formats retained as metadata.
- Stable profile IDs and case-insensitive unique names.
- Empty names atomically receive the lowest unused `VPN 1`, `VPN 2`, … name.
- Deleted numbers are reused without renaming existing profiles.
- User-supplied custom names are preserved.
- Favorites and last successful native connection time are retained.
- Import/export excludes passwords and PSKs.

The repository/parser/profile behavior is `IMPLEMENTED` and `TEST VERIFIED`. VPN Gate connectivity is `BLOCKED`.

## Credentials

The well-known `vpn` username/password is stored only when the selected published OpenVPN profile explicitly contains `auth-user-pass`, or when the user explicitly identifies a manual server as a compatible standard VPN Gate L2TP endpoint. L2TP PSK `vpn` is limited to the latter case.

Credentials are written through `SecretStore`; they are absent from profile JSON, exports, diagnostics, and logs. Changing a profile protocol removes incompatible stored credentials.

## Protocol truth

- A published OpenVPN configuration can be saved and can use the external Windows OpenVPN Community or Android OpenVPN for Android adapters when the corresponding authorized engine is installed. Missing engines and unsupported routing/protection combinations fail closed; no live provider connection is claimed without device/server evidence.
- A SoftEther server can be represented, but embedded SoftEther connection is `NOT IMPLEMENTED`.
- A manually confirmed L2TP/IPsec profile can be dispatched to the Windows RAS backend. Real VPN Gate L2TP connectivity is `BLOCKED` pending controlled/manual device validation.
- Android has no L2TP backend; it rejects that profile.
- The client never substitutes IKEv2, RAS, or another protocol for a published format.

## Operational and privacy guidance

A volunteer relay can observe unencrypted application traffic and connection metadata. Users must prefer end-to-end HTTPS and should not assume a server is trustworthy because it appears in the public directory. The application displays published latency as published data; it does not label it as a fresh local probe.

Public CI must not automate traffic through arbitrary volunteer endpoints. Validation requires an explicitly authorized endpoint or a manually selected relay under an approved test procedure.
