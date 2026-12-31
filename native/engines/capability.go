// Package engines contains the platform-neutral core of the ESMAIRO-V
// multiprotocol engine project. It deliberately separates backend availability
// from an implemented engine and from verified operational traffic.
package engines

// Protocol identifies a VPN protocol or a V2Ray-compatible protocol family.
type Protocol string

const (
	ProtocolWireGuard Protocol = "wireguard"
	ProtocolOpenVPN   Protocol = "openvpn"
	ProtocolIKEv2     Protocol = "ikev2"
	ProtocolL2TPIPsec Protocol = "l2tp-ipsec"
	ProtocolSSTP      Protocol = "sstp"
	ProtocolSoftEther Protocol = "softether"
	ProtocolV2Ray     Protocol = "v2ray"
	ProtocolBuiltIn   Protocol = "built-in"
)

// Platform identifies a supported client platform.
type Platform string

const (
	PlatformAndroid Platform = "android"
	PlatformWindows Platform = "windows"
)

// EngineStatus describes the application engine, not merely the existence of
// an operating-system or third-party backend.
type EngineStatus string

const (
	EngineUnsupported           EngineStatus = "unsupported"
	EngineImplementedUnverified EngineStatus = "implemented_unverified"
	EngineOperational           EngineStatus = "operational"
)

// OSBackendStatus describes whether the platform offers a backend that an
// adapter could use. It never implies that ESMAIRO-V has integrated it.
type OSBackendStatus string

const (
	OSBackendAvailable       OSBackendStatus = "available"
	OSBackendUnavailable     OSBackendStatus = "unavailable"
	OSBackendPlatformLimited OSBackendStatus = "platform_limited"
)

// Capability is one protocol/platform cell in the audit matrix.
type Capability struct {
	Protocol        Protocol
	Platform        Platform
	Backend         string
	Engine          EngineStatus
	OSBackend       OSBackendStatus
	TrafficVerified bool
	Note            string
}

// CanAttempt reports whether an engine may be offered to the connection
// controller. Implemented-but-unverified engines remain attemptable so the
// existing WireGuard path is not disabled; operational claims are separate.
func CanAttempt(c Capability) bool {
	return c.Engine != EngineUnsupported
}

// CanClaimOperational is intentionally stricter than CanAttempt. A protocol is
// operational only when its engine is operational and real traffic has been
// verified on that exact protocol/platform cell.
func CanClaimOperational(c Capability) bool {
	return c.Engine == EngineOperational && c.TrafficVerified
}

var capabilityMatrix = []Capability{
	{
		Protocol: ProtocolWireGuard, Platform: PlatformAndroid,
		Backend: "official WireGuard for Android / wireguard-go",
		Engine:  EngineImplementedUnverified, OSBackend: OSBackendAvailable,
		Note: "Existing native engine; real endpoint traffic is not verified by this project.",
	},
	{
		Protocol: ProtocolWireGuard, Platform: PlatformWindows,
		Backend: "wireguard-go / Wintun",
		Engine:  EngineImplementedUnverified, OSBackend: OSBackendAvailable,
		Note: "Existing native engine; real endpoint traffic is not verified by this project.",
	},
	{
		Protocol: ProtocolOpenVPN, Platform: PlatformAndroid,
		Backend: "OpenVPN 3 Core", Engine: EngineUnsupported,
		OSBackend: OSBackendAvailable,
		Note:      "Official backend selected; no ESMAIRO-V adapter is registered yet.",
	},
	{
		Protocol: ProtocolOpenVPN, Platform: PlatformWindows,
		Backend: "OpenVPN 3 Core", Engine: EngineUnsupported,
		OSBackend: OSBackendAvailable,
		Note:      "Official backend selected; no ESMAIRO-V adapter is registered yet.",
	},
	{
		Protocol: ProtocolIKEv2, Platform: PlatformAndroid,
		Backend: "strongSwan", Engine: EngineUnsupported,
		OSBackend: OSBackendAvailable,
		Note:      "strongSwan supports IKEv2/IPsec on Android; L2TP is not implied.",
	},
	{
		Protocol: ProtocolIKEv2, Platform: PlatformWindows,
		Backend: "Windows VPNv2 / strongSwan", Engine: EngineUnsupported,
		OSBackend: OSBackendAvailable,
		Note:      "OS/backend support does not constitute an ESMAIRO-V engine.",
	},
	{
		Protocol: ProtocolL2TPIPsec, Platform: PlatformAndroid,
		Backend: "no official strongSwan L2TP client", Engine: EngineUnsupported,
		OSBackend: OSBackendPlatformLimited,
		Note:      "Do not substitute IKEv2 support for L2TP/IPsec support.",
	},
	{
		Protocol: ProtocolL2TPIPsec, Platform: PlatformWindows,
		Backend: "Windows VPNv2", Engine: EngineUnsupported,
		OSBackend: OSBackendAvailable,
		Note:      "Windows offers L2TP/IPsec, but no ESMAIRO-V adapter is registered yet.",
	},
	{
		Protocol: ProtocolSSTP, Platform: PlatformAndroid,
		Backend: "no official maintained client", Engine: EngineUnsupported,
		OSBackend: OSBackendUnavailable,
		Note:      "SSTP must remain unsupported on Android unless a real maintained engine is added.",
	},
	{
		Protocol: ProtocolSSTP, Platform: PlatformWindows,
		Backend: "Windows VPNv2", Engine: EngineUnsupported,
		OSBackend: OSBackendAvailable,
		Note:      "Windows offers SSTP, but no ESMAIRO-V adapter is registered yet.",
	},
	{
		Protocol: ProtocolSoftEther, Platform: PlatformAndroid,
		Backend: "no stable official SoftEther client", Engine: EngineUnsupported,
		OSBackend: OSBackendPlatformLimited,
		Note:      "Do not claim native SoftEther support from a server or a third-party app.",
	},
	{
		Protocol: ProtocolSoftEther, Platform: PlatformWindows,
		Backend: "official SoftEther VPN Client", Engine: EngineUnsupported,
		OSBackend: OSBackendAvailable,
		Note:      "Official client selected; no ESMAIRO-V adapter is registered yet.",
	},
	{
		Protocol: ProtocolV2Ray, Platform: PlatformAndroid,
		Backend: "Xray-core TUN (V2Ray-compatible)", Engine: EngineUnsupported,
		OSBackend: OSBackendAvailable,
		Note:      "TUN and V2Ray-compatible protocols require a real adapter and endpoint test.",
	},
	{
		Protocol: ProtocolV2Ray, Platform: PlatformWindows,
		Backend: "Xray-core TUN (V2Ray-compatible)", Engine: EngineUnsupported,
		OSBackend: OSBackendAvailable,
		Note:      "TUN and V2Ray-compatible protocols require a real adapter and endpoint test.",
	},
	{
		Protocol: ProtocolBuiltIn, Platform: PlatformAndroid,
		Backend: "not applicable", Engine: EngineUnsupported,
		OSBackend: OSBackendPlatformLimited,
		Note:      "Windows built-in VPN is not applicable to Android.",
	},
	{
		Protocol: ProtocolBuiltIn, Platform: PlatformWindows,
		Backend: "Windows VPNv2", Engine: EngineUnsupported,
		OSBackend: OSBackendAvailable,
		Note:      "Windows offers VPNv2, but no ESMAIRO-V built-in adapter is registered.",
	},
}

// Capabilities returns a copy so callers cannot mutate the audit matrix.
func Capabilities() []Capability {
	return append([]Capability(nil), capabilityMatrix...)
}

// Lookup returns the capability for one exact protocol/platform pair.
func Lookup(protocol Protocol, platform Platform) (Capability, bool) {
	for _, c := range capabilityMatrix {
		if c.Protocol == protocol && c.Platform == platform {
			return c, true
		}
	}
	return Capability{}, false
}
