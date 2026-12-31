package main

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"net/netip"
	"strconv"
	"strings"
	"unicode/utf16"
)

// PreparedIKE contains only the in-memory values needed by the RAS adapter.
// It is never included in a native response or persisted by the helper.
type PreparedIKE struct {
	EntryName            string
	Server               string
	Port                 int
	AuthType             string
	Username             string
	Password             string
	PSK                  string
	CertificateAlias     string
	UserCertificateAlias string
}

func (r *Request) prepareIKEv2() (*PreparedRequest, error) {
	if r.Mode == "" {
		r.Mode = "full"
	}
	if r.Mode == "bypass" {
		return nil, fmt.Errorf("bypass mode is not implemented for the Windows RAS IKEv2 adapter")
	}
	if r.Mode != "full" && r.Mode != "split" {
		return nil, fmt.Errorf("unknown tunnel mode %q", r.Mode)
	}
	if r.Settings.KillSwitch {
		return nil, fmt.Errorf("Kill Switch is not implemented for Windows RAS IKEv2; use the WireGuard backend for WFP enforcement")
	}
	if r.Settings.DNSLeakProtection {
		return nil, fmt.Errorf("DNS leak protection requires the unsupported RAS Kill Switch")
	}
	if !r.Settings.IPv4 && !r.Settings.IPv6 {
		return nil, fmt.Errorf("at least one IP family must be enabled")
	}

	typed := r.Profile.Ikev2
	if typed == nil {
		typed = &IKEConfig{}
	}
	setting := func(key, fallback string) string {
		if value, ok := r.Profile.ProtocolSettings[key]; ok {
			return value
		}
		return fallback
	}
	server := setting("server", typed.Server)
	if server == "" {
		server = r.Profile.Server
	}
	server = strings.TrimSpace(server)
	if server == "" || strings.ContainsAny(server, "\r\n") || strings.ContainsAny(server, " \t") {
		return nil, fmt.Errorf("IKEv2 server is empty or contains whitespace")
	}
	host, port, err := parseIKEEndpoint(server)
	if err != nil {
		return nil, err
	}
	if port != 500 {
		return nil, fmt.Errorf("Windows RAS IKEv2 requires the standard UDP/500 endpoint; custom ports are not supported")
	}
	// A hostname has no family until RAS resolves it. Numeric addresses are
	// checked here; hostnames are left to the OS resolver at dial time.
	if addr, parseErr := netip.ParseAddr(host); parseErr == nil {
		if (addr.Is4() && !r.Settings.IPv4) || (addr.Is6() && !r.Settings.IPv6) {
			return nil, fmt.Errorf("IKEv2 endpoint family is disabled")
		}
	}

	authType := strings.ToLower(strings.TrimSpace(setting("authType", typed.AuthType)))
	if authType == "" {
		authType = "eap-mschapv2"
	}
	switch authType {
	case "psk":
		// The PSK is stored through RASCM_PreSharedKey and never copied into
		// ordinary RASDIALPARAMS credential fields.
	case "eap-mschapv2":
		return nil, fmt.Errorf("Windows RAS IKEv2 currently supports PSK only; EAP-MSCHAPv2 identity handling is not implemented")
	case "certificate":
		return nil, fmt.Errorf("Windows RAS certificate authentication is not implemented; use PSK")
	case "eap-gtc", "eap-md5":
		return nil, fmt.Errorf("Windows RAS IKEv2 currently supports PSK only; %s method selection is not implemented", authType)
	default:
		return nil, fmt.Errorf("unsupported IKEv2 authentication type %q", authType)
	}
	username := setting("eapIdentity", typed.EAPIdentity)
	if username == "" {
		username = r.Profile.Username
	}
	username = strings.TrimSpace(username)
	password := r.Secrets["password"]
	psk := r.Secrets["psk"]
	if psk == "" {
		psk = setting("psk", typed.PSK)
	}
	if authType == "psk" && psk == "" {
		return nil, fmt.Errorf("IKEv2 PSK authentication requires a pre-shared key")
	}
	if authType != "psk" && authType != "certificate" && (username == "" || password == "") {
		return nil, fmt.Errorf("IKEv2 EAP authentication requires a username and password")
	}
	if strings.ContainsAny(username+password+psk, "\r\n") {
		return nil, fmt.Errorf("newline in IKEv2 credentials")
	}
	entryName, err := ikeEntryName(r.Profile)
	if err != nil {
		return nil, err
	}

	mtu := r.Settings.MTU
	if mtu == 0 {
		mtu = 1420
	}
	if mtu < 576 || mtu > 65535 {
		return nil, fmt.Errorf("MTU must be between 576 and 65535")
	}
	dns, err := parseIKEv2DNS(r.Settings.CustomDNS, r.Settings.IPv4, r.Settings.IPv6)
	if err != nil {
		return nil, err
	}
	base := make([]netip.Prefix, 0, 2)
	if r.Settings.IPv4 {
		base = append(base, netip.PrefixFrom(netip.IPv4Unspecified(), 0))
	}
	if r.Settings.IPv6 {
		base = append(base, netip.PrefixFrom(netip.IPv6Unspecified(), 0))
	}
	prepared := &PreparedRequest{
		Request:    *r,
		Protocol:   "ikev2",
		BaseRoutes: base,
		DNS:        dns,
		MTU:        mtu,
		IKE: &PreparedIKE{
			EntryName:            entryName,
			Server:               host,
			Port:                 port,
			AuthType:             authType,
			Username:             username,
			Password:             password,
			PSK:                  psk,
			CertificateAlias:     setting("certificateAlias", typed.CertificateAlias),
			UserCertificateAlias: setting("userCertificateAlias", typed.UserCertificateAlias),
		},
	}
	if err := prepared.planRoutes(); err != nil {
		return nil, fmt.Errorf("invalid IKEv2 routing request: %w", err)
	}
	return prepared, nil
}

// parseIKEv2DNS deliberately does not use parseDNS: RAS preparation must not
// perform a resolver lookup for a custom DNS server. Keep the family check here
// so a disabled IPv4/IPv6 transport cannot receive an apparently valid server.
func parseIKEv2DNS(values []string, ipv4Enabled, ipv6Enabled bool) ([]netip.Addr, error) {
	result := make([]netip.Addr, 0, len(values))
	seen := make(map[string]bool)
	for _, value := range values {
		value = strings.TrimSpace(value)
		if value == "" {
			continue
		}
		address, err := netip.ParseAddr(value)
		if err != nil || address.Zone() != "" {
			return nil, fmt.Errorf("IKEv2 custom DNS servers must be numeric IP addresses without a zone: %q", value)
		}
		if address.Is4() {
			if !ipv4Enabled {
				return nil, fmt.Errorf("IKEv2 custom DNS server family is disabled: %q", value)
			}
		} else if address.Is6() {
			if !ipv6Enabled {
				return nil, fmt.Errorf("IKEv2 custom DNS server family is disabled: %q", value)
			}
		} else {
			return nil, fmt.Errorf("invalid IKEv2 custom DNS address %q", value)
		}
		if !seen[address.String()] {
			seen[address.String()] = true
			result = append(result, address)
		}
	}
	return result, nil
}

func parseIKEEndpoint(value string) (string, int, error) {
	if value == "" || strings.ContainsAny(value, "\r\n\t ") {
		return "", 0, fmt.Errorf("invalid IKEv2 server %q", value)
	}
	if strings.HasPrefix(value, "[") {
		close := strings.Index(value, "]")
		if close < 2 {
			return "", 0, fmt.Errorf("invalid bracketed IKEv2 server")
		}
		host := value[1:close]
		address, err := netip.ParseAddr(host)
		if err != nil || !address.Is6() || address.Zone() != "" {
			return "", 0, fmt.Errorf("invalid bracketed IPv6 IKEv2 server")
		}
		rest := value[close+1:]
		port := 500
		if rest != "" {
			if !strings.HasPrefix(rest, ":") {
				return "", 0, fmt.Errorf("invalid text after IKEv2 server")
			}
			parsed, err := strconv.Atoi(rest[1:])
			if err != nil || parsed < 1 || parsed > 65535 {
				return "", 0, fmt.Errorf("invalid IKEv2 server port")
			}
			port = parsed
		}
		return host, port, nil
	}
	if strings.Count(value, ":") == 1 {
		parts := strings.SplitN(value, ":", 2)
		parsed, err := strconv.Atoi(parts[1])
		if err != nil || parsed < 1 || parsed > 65535 {
			return "", 0, fmt.Errorf("invalid IKEv2 server port")
		}
		if parts[0] == "" {
			return "", 0, fmt.Errorf("empty IKEv2 server")
		}
		return parts[0], parsed, nil
	}
	if strings.Count(value, ":") > 1 {
		addr, err := netip.ParseAddr(value)
		if err != nil || !addr.Is6() || addr.Zone() != "" {
			return "", 0, fmt.Errorf("invalid unbracketed IPv6 IKEv2 server")
		}
		return value, 500, nil
	}
	if strings.ContainsAny(value, "\\/:*?\"<>|@") {
		return "", 0, fmt.Errorf("invalid IKEv2 server %q", value)
	}
	return value, 500, nil
}

func ikeEntryName(profile Profile) (string, error) {
	identity := strings.TrimSpace(profile.ID)
	if identity == "" {
		identity = strings.TrimSpace(profile.Name)
	}
	if identity == "" || strings.ContainsAny(identity, "\r\n") {
		return "", fmt.Errorf("IKEv2 profile id/name is empty or contains a newline")
	}
	entry := "ESMAIRO-V IKEv2 " + identity
	// RAS entry names are limited to 256 UTF-16 code units. Use a stable short
	// identity for names outside the portable RAS character set or too long.
	if strings.ContainsAny(identity, "\\/:*?\"<>|") || len(utf16.Encode([]rune(entry))) > 240 {
		digest := sha256.Sum256([]byte(identity))
		entry = "ESMAIRO-V IKEv2 " + hex.EncodeToString(digest[:8])
	}
	return entry, nil
}
