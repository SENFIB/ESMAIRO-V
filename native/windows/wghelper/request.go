package main

import (
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"math/big"
	"net"
	"net/netip"
	"sort"
	"strings"
)

// Request is the shared Flutter -> native contract. Keep these JSON tags in
// sync with NativeVpnBridge.connect in Dart.
type Request struct {
	Profile  Profile           `json:"profile"`
	Secrets  map[string]string `json:"secrets"`
	Rules    []Rule            `json:"rules"`
	Mode     string            `json:"mode"`
	Settings Settings          `json:"settings"`
}

type Profile struct {
	ID               string            `json:"id"`
	Name             string            `json:"name"`
	Server           string            `json:"server"`
	Username         string            `json:"username"`
	VpnType          string            `json:"vpnType"`
	WireGuard        *WGConfig         `json:"wireguard"`
	Ikev2            *IKEConfig        `json:"ikev2"`
	ProtocolSettings map[string]string `json:"protocolSettings"`
}

// IKEConfig is the typed form used by older saved profiles. Newer profiles
// carry the same values in ProtocolSettings; both forms are accepted.
type IKEConfig struct {
	Server               string `json:"server"`
	AuthType             string `json:"authType"`
	EAPIdentity          string `json:"eapIdentity"`
	PSK                  string `json:"psk"`
	CertificateAlias     string `json:"certificateAlias"`
	UserCertificateAlias string `json:"userCertificateAlias"`
}

type WGConfig struct {
	PrivateKey         string `json:"privateKey"`
	PublicKey          string `json:"publicKey"`
	Endpoint           string `json:"endpoint"`
	AllowedIPs         string `json:"allowedIPs"`
	DNS                string `json:"dns"`
	Address            string `json:"address"`
	PresharedKey       string `json:"presharedKey"`
	ListenPort         int    `json:"listenPort"`
	MTU                int    `json:"mtu"`
	PersistentKeepalive int   `json:"persistentKeepalive"`
}

type Rule struct {
	Type     string `json:"type"`
	Target   string `json:"target"`
	Route    string `json:"route"`
	Priority int    `json:"priority"`
	Enabled  bool   `json:"enabled"`
}

type Settings struct {
	CustomDNS           []string `json:"customDns"`
	DNSLeakProtection   bool     `json:"dnsLeakProtection"`
	KillSwitch          bool     `json:"killSwitch"`
	AutoReconnect       bool     `json:"autoReconnect"`
	AutoConnectOnLaunch bool     `json:"autoConnectOnLaunch"`
	MTU                 int      `json:"mtu"`
	IPv4                bool     `json:"ipv4"`
	IPv6                bool     `json:"ipv6"`
	BlockOnNetworkChange bool    `json:"blockOnNetworkChange"`
}

type PreparedRequest struct {
	Request         Request
	Protocol        string
	UserspaceConfig string
	Addresses       []netip.Prefix
	BaseRoutes      []netip.Prefix
	Routes          []netip.Prefix
	DNS             []netip.Addr
	MTU             int
	Endpoint        netip.AddrPort
	IKE             *PreparedIKE
}

func parseRequest(data []byte) (*Request, error) {
	var request Request
	if err := json.Unmarshal(data, &request); err != nil {
		return nil, fmt.Errorf("invalid native request: %w", err)
	}
	if request.Profile.VpnType != "wireguard" && request.Profile.VpnType != "ikev2" {
		return nil, fmt.Errorf("unsupported VPN type %q", request.Profile.VpnType)
	}
	if request.Profile.VpnType == "wireguard" && request.Profile.WireGuard == nil {
		return nil, fmt.Errorf("missing WireGuard configuration")
	}
	if request.Mode == "" {
		request.Mode = "full"
	}
	return &request, nil
}

func (r *Request) Prepare() (*PreparedRequest, error) {
	if r.Profile.VpnType == "ikev2" {
		return r.prepareIKEv2()
	}
	if r.Profile.VpnType != "wireguard" {
		return nil, fmt.Errorf("unsupported VPN type %q", r.Profile.VpnType)
	}
	if r.Mode == "" {
		r.Mode = "full"
	}
	wg := r.Profile.WireGuard
	if wg == nil {
		return nil, fmt.Errorf("missing WireGuard configuration")
	}
	// Resolving a hostname before WFP is installed can leak the very DNS
	// lookup that Kill Switch/DNS-leak protection is meant to protect. In
	// protected modes require numeric addresses and fail before ResolveUDPAddr
	// or LookupIP can perform network activity.
	protectedResolution := r.Settings.KillSwitch || r.Settings.DNSLeakProtection
	if protectedResolution {
		host, _, splitErr := net.SplitHostPort(wg.Endpoint)
		if splitErr != nil {
			return nil, fmt.Errorf("invalid WireGuard endpoint %q", wg.Endpoint)
		}
		if _, err := netip.ParseAddr(host); err != nil {
			return nil, fmt.Errorf("protected mode requires a numeric WireGuard endpoint; refusing pre-firewall DNS resolution")
		}
		for _, value := range append(splitList(wg.DNS), r.Settings.CustomDNS...) {
			value = strings.TrimSpace(value)
			if value == "" {
				continue
			}
			if _, err := netip.ParseAddr(value); err != nil {
				return nil, fmt.Errorf("protected mode requires numeric DNS servers; refusing pre-firewall DNS resolution for %q", value)
			}
		}
	}

	privateKey := wg.PrivateKey
	if r.Secrets["privateKey"] != "" {
		privateKey = r.Secrets["privateKey"]
	}
	presharedKey := wg.PresharedKey
	if r.Secrets["presharedKey"] != "" {
		presharedKey = r.Secrets["presharedKey"]
	}
	privateHex, err := keyHex(privateKey)
	if err != nil {
		return nil, fmt.Errorf("private key: %w", err)
	}
	publicHex, err := keyHex(wg.PublicKey)
	if err != nil {
		return nil, fmt.Errorf("peer public key: %w", err)
	}
	var pskHex string
	if presharedKey != "" {
		pskHex, err = keyHex(presharedKey)
		if err != nil {
			return nil, fmt.Errorf("pre-shared key: %w", err)
		}
	}
	if strings.ContainsAny(privateKey+wg.PublicKey+presharedKey+wg.Endpoint+wg.AllowedIPs+wg.Address, "\r\n") {
		return nil, fmt.Errorf("newline in WireGuard configuration")
	}

	endpoint, err := net.ResolveUDPAddr("udp", wg.Endpoint)
	if err != nil || endpoint == nil || endpoint.IP == nil || endpoint.Port <= 0 {
		return nil, fmt.Errorf("invalid or unresolved WireGuard endpoint %q", wg.Endpoint)
	}
	addresses, err := parsePrefixList(wg.Address)
	if err != nil || len(addresses) == 0 {
		return nil, fmt.Errorf("invalid tunnel address: %w", err)
	}
	allowed, err := parsePrefixList(wg.AllowedIPs)
	if err != nil || len(allowed) == 0 {
		return nil, fmt.Errorf("invalid AllowedIPs: %w", err)
	}
	dns, err := parseDNS(append(splitList(wg.DNS), r.Settings.CustomDNS...))
	if err != nil {
		return nil, err
	}
	mtu := r.Settings.MTU
	if mtu == 0 {
		mtu = wg.MTU
	}
	if mtu == 0 {
		mtu = 1420
	}
	if mtu < 576 || mtu > 65535 {
		return nil, fmt.Errorf("MTU must be between 576 and 65535")
	}
	if !r.Settings.IPv4 && !r.Settings.IPv6 {
		return nil, fmt.Errorf("at least one IP family must be enabled")
	}
	endpointIP, err := netip.ParseAddr(endpoint.IP.String())
	if err != nil {
		return nil, fmt.Errorf("invalid resolved WireGuard endpoint")
	}
	endpointIP = endpointIP.Unmap()
	if (endpointIP.Is4() && !r.Settings.IPv4) || (endpointIP.Is6() && !r.Settings.IPv6) {
		return nil, fmt.Errorf("WireGuard endpoint family is disabled")
	}
	endpointPort := endpoint.Port
	endpointAddrPort := netip.AddrPortFrom(endpointIP, uint16(endpointPort))

	var userspace strings.Builder
	fmt.Fprintf(&userspace, "private_key=%s\n", privateHex)
	if wg.ListenPort > 0 {
		fmt.Fprintf(&userspace, "listen_port=%d\n", wg.ListenPort)
	}
	userspace.WriteString("replace_peers=true\n")
	fmt.Fprintf(&userspace, "public_key=%s\n", publicHex)
	if pskHex != "" {
		fmt.Fprintf(&userspace, "preshared_key=%s\n", pskHex)
	}
	fmt.Fprintf(&userspace, "endpoint=%s\n", endpoint.String())
	for _, prefix := range allowed {
		fmt.Fprintf(&userspace, "allowed_ip=%s\n", prefix.Masked())
	}
	if wg.PersistentKeepalive > 0 {
		fmt.Fprintf(&userspace, "persistent_keepalive_interval=%d\n", wg.PersistentKeepalive)
	}
	userspace.WriteByte('\n')

	prepared := &PreparedRequest{
		Request:         *r,
		Protocol:        "wireguard",
		UserspaceConfig: userspace.String(),
		Addresses:       addresses,
		BaseRoutes:      allowed,
		DNS:             dns,
		MTU:             mtu,
		Endpoint:        endpointAddrPort,
	}
	if err := prepared.planRoutes(); err != nil {
		return nil, err
	}
	return prepared, nil
}

func keyHex(value string) (string, error) {
	value = strings.TrimSpace(value)
	if value == "" {
		return "", fmt.Errorf("key is empty")
	}
	decoded, err := base64.StdEncoding.DecodeString(value)
	if err != nil || len(decoded) != 32 {
		return "", fmt.Errorf("key must be a base64-encoded 32-byte value")
	}
	return hex.EncodeToString(decoded), nil
}

func splitList(value string) []string {
	var result []string
	for _, item := range strings.Split(value, ",") {
		if item = strings.TrimSpace(item); item != "" {
			result = append(result, item)
		}
	}
	return result
}

func parsePrefixList(value string) ([]netip.Prefix, error) {
	var result []netip.Prefix
	for _, item := range splitList(value) {
		prefix, err := netip.ParsePrefix(item)
		if err != nil {
			address, addressErr := netip.ParseAddr(item)
			if addressErr != nil {
				return nil, fmt.Errorf("invalid IP/prefix %q", item)
			}
			prefix = netip.PrefixFrom(address, address.BitLen())
		}
		result = append(result, prefix.Masked())
	}
	return result, nil
}

func parseDNS(values []string) ([]netip.Addr, error) {
	var result []netip.Addr
	seen := map[string]bool{}
	for _, value := range values {
		value = strings.TrimSpace(value)
		if value == "" {
			continue
		}
		address, err := netip.ParseAddr(value)
		if err != nil {
			// Hostnames are accepted for convenience, but are resolved before
			// being handed to the OS; a failed lookup is a connection error.
			addresses, lookupErr := net.LookupIP(value)
			if lookupErr != nil || len(addresses) == 0 {
				return nil, fmt.Errorf("cannot resolve DNS server %q", value)
			}
			resolved, ok := netip.AddrFromSlice(addresses[0])
			if !ok {
				return nil, fmt.Errorf("invalid DNS address %q", value)
			}
			address = resolved
		}
		address = address.Unmap()
		if !seen[address.String()] {
			seen[address.String()] = true
			result = append(result, address)
		}
	}
	return result, nil
}

func (p *PreparedRequest) planRoutes() error {
	r := &p.Request
	enabled := make([]Rule, 0, len(r.Rules))
	for _, rule := range r.Rules {
		if rule.Enabled {
			enabled = append(enabled, rule)
		}
	}
	sort.SliceStable(enabled, func(i, j int) bool { return enabled[i].Priority > enabled[j].Priority })
	var appRules, networkRules []Rule
	for _, rule := range enabled {
		switch rule.Type {
		case "app":
			appRules = append(appRules, rule)
		case "domain", "ip", "cidr", "ipRange":
			networkRules = append(networkRules, rule)
		default:
			return fmt.Errorf("unknown rule type %q", rule.Type)
		}
	}
	base := filterFamilies(p.BaseRoutes, r.Settings.IPv4, r.Settings.IPv6)
	if len(base) == 0 {
		return fmt.Errorf("no routes for enabled IP families")
	}

	// A route table contains IPs, not DNS names. Resolving a domain once would
	// miss subdomains and later DNS answers, so reject it instead of claiming
	// domain enforcement that the OS backend cannot provide.
	for _, rule := range networkRules {
		if rule.Type == "domain" {
			return fmt.Errorf("domain/subdomain rules require a DNS-aware forwarding engine; this WFP backend does not support them")
		}
	}
	// Windows currently has no safe per-app routing primitive in this engine.
	// Reject it rather than silently tunneling every application.
	if len(appRules) > 0 {
		return fmt.Errorf("per-application split routing is not implemented safely for Windows")
	}
	if r.Mode != "full" && r.Mode != "split" && r.Mode != "bypass" {
		return fmt.Errorf("unknown tunnel mode %q", r.Mode)
	}
	if r.Mode == "full" || r.Mode == "bypass" {
		if !hasDefaultRoutes(base, r.Settings.IPv4, r.Settings.IPv6) {
			return fmt.Errorf("%s mode requires default routes in AllowedIPs", r.Mode)
		}
	}
	if r.Mode == "full" {
		for _, rule := range networkRules {
			if rule.Route == "direct" {
				return fmt.Errorf("direct IP/domain exceptions in full mode are not supported")
			}
			networks, err := resolveRule(rule)
			if err != nil {
				return err
			}
			for _, network := range networks {
				if !coveredByAny(network, base) {
					return fmt.Errorf("network rule %s is outside AllowedIPs", network)
				}
			}
		}
		p.Routes = base
	} else if r.Mode == "bypass" {
		if len(networkRules) > 0 {
			return fmt.Errorf("IP/domain exceptions in bypass mode are not supported")
		}
		p.Routes = base
	} else {
		if len(networkRules) == 0 {
			return fmt.Errorf("split mode has no enabled network rules")
		}
		var routes []netip.Prefix
		for _, rule := range networkRules {
			if rule.Route != "vpn" {
				return fmt.Errorf("direct IP/domain exceptions in split mode are not supported")
			}
			networks, err := resolveRule(rule)
			if err != nil {
				return err
			}
			routes = append(routes, networks...)
		}
		routes = filterFamilies(routes, r.Settings.IPv4, r.Settings.IPv6)
		if len(routes) == 0 {
			return fmt.Errorf("no usable split routes")
		}
		for _, route := range routes {
			if !coveredByAny(route, base) {
				return fmt.Errorf("split route %s is outside AllowedIPs", route)
			}
		}
		p.Routes = uniquePrefixes(routes)
	}

	if r.Settings.DNSLeakProtection {
		if !r.Settings.KillSwitch {
			return fmt.Errorf("DNS leak protection requires the full-tunnel Kill Switch on Windows")
		}
		if len(p.DNS) == 0 {
			return fmt.Errorf("DNS leak protection requires DNS servers")
		}
		for _, server := range p.DNS {
			prefix := netip.PrefixFrom(server, server.BitLen())
			if !coveredByAny(prefix, p.Routes) {
				return fmt.Errorf("DNS server %s is outside tunnel routes", server)
			}
		}
	}
	if r.Settings.KillSwitch && r.Mode != "full" {
		return fmt.Errorf("Kill Switch is only implemented for full tunnel mode on Windows")
	}
	return nil
}

func resolveRule(rule Rule) ([]netip.Prefix, error) {
	target := strings.TrimSpace(rule.Target)
	if target == "" {
		return nil, fmt.Errorf("empty rule target")
	}
	if rule.Type == "domain" {
		addresses, err := net.LookupIP(target)
		if err != nil || len(addresses) == 0 {
			return nil, fmt.Errorf("cannot resolve domain %q", target)
		}
		var result []netip.Prefix
		for _, ip := range addresses {
			address, ok := netip.AddrFromSlice(ip)
			if !ok {
				continue
			}
			address = address.Unmap()
			result = append(result, netip.PrefixFrom(address, address.BitLen()))
		}
		if len(result) == 0 {
			return nil, fmt.Errorf("domain %q returned no IP addresses", target)
		}
		return uniquePrefixes(result), nil
	}
	if strings.Contains(target, "-") {
		parts := strings.Split(target, "-")
		if len(parts) != 2 {
			return nil, fmt.Errorf("invalid IP range %q", target)
		}
		start, err := netip.ParseAddr(strings.TrimSpace(parts[0]))
		if err != nil {
			return nil, err
		}
		end, err := netip.ParseAddr(strings.TrimSpace(parts[1]))
		if err != nil {
			return nil, err
		}
		return rangeToPrefixes(start, end)
	}
	prefix, err := netip.ParsePrefix(target)
	if err != nil {
		address, addressErr := netip.ParseAddr(target)
		if addressErr != nil {
			return nil, fmt.Errorf("invalid IP rule %q", target)
		}
		prefix = netip.PrefixFrom(address, address.BitLen())
	}
	return []netip.Prefix{prefix.Masked()}, nil
}

func filterFamilies(prefixes []netip.Prefix, ipv4, ipv6 bool) []netip.Prefix {
	var result []netip.Prefix
	for _, prefix := range prefixes {
		if (prefix.Addr().Is4() && ipv4) || (prefix.Addr().Is6() && ipv6) {
			result = append(result, prefix)
		}
	}
	return result
}

func hasDefaultRoutes(prefixes []netip.Prefix, ipv4, ipv6 bool) bool {
	has4, has6 := !ipv4, !ipv6
	for _, prefix := range prefixes {
		if prefix.Bits() != 0 {
			continue
		}
		if prefix.Addr().Is4() {
			has4 = true
		} else if prefix.Addr().Is6() {
			has6 = true
		}
	}
	return has4 && has6
}

func coveredByAny(inner netip.Prefix, outer []netip.Prefix) bool {
	for _, candidate := range outer {
		if candidate.Addr().BitLen() == inner.Addr().BitLen() &&
			candidate.Bits() <= inner.Bits() && candidate.Contains(inner.Addr()) {
			return true
		}
	}
	return false
}

func uniquePrefixes(prefixes []netip.Prefix) []netip.Prefix {
	seen := map[string]bool{}
	var result []netip.Prefix
	for _, prefix := range prefixes {
		prefix = prefix.Masked()
		if !seen[prefix.String()] {
			seen[prefix.String()] = true
			result = append(result, prefix)
		}
	}
	return result
}

// rangeToPrefixes exactly summarizes an inclusive range without including
// addresses outside it. It produces at most 2*addressBits prefixes.
func rangeToPrefixes(start, end netip.Addr) ([]netip.Prefix, error) {
	start = start.Unmap()
	end = end.Unmap()
	if start.BitLen() != end.BitLen() {
		return nil, fmt.Errorf("IP range mixes address families")
	}
	bits := start.BitLen()
	first := new(big.Int).SetBytes(start.AsSlice())
	last := new(big.Int).SetBytes(end.AsSlice())
	if first.Cmp(last) > 0 {
		return nil, fmt.Errorf("IP range starts after it ends")
	}
	addressSpace := new(big.Int).Lsh(big.NewInt(1), uint(bits))
	var result []netip.Prefix
	for first.Cmp(last) <= 0 {
		var alignment *big.Int
		if first.Sign() == 0 {
			alignment = new(big.Int).Set(addressSpace)
		} else {
			alignment = new(big.Int).And(new(big.Int).Set(first), new(big.Int).Neg(new(big.Int).Set(first)))
		}
		remaining := new(big.Int).Sub(last, first)
		remaining.Add(remaining, big.NewInt(1))
		largestRemaining := new(big.Int).Lsh(big.NewInt(1), uint(remaining.BitLen()-1))
		size := alignment
		if largestRemaining.Cmp(size) < 0 {
			size = largestRemaining
		}
		prefixLength := bits - (size.BitLen() - 1)
		address, err := addrFromBig(first, bits)
		if err != nil {
			return nil, err
		}
		result = append(result, netip.PrefixFrom(address, prefixLength).Masked())
		first.Add(first, size)
	}
	return result, nil
}

func addrFromBig(value *big.Int, bits int) (netip.Addr, error) {
	bytes := value.Bytes()
	if bits == 32 {
		var raw [4]byte
		copy(raw[4-len(bytes):], bytes)
		return netip.AddrFrom4(raw), nil
	}
	if bits == 128 {
		var raw [16]byte
		copy(raw[16-len(bytes):], bytes)
		return netip.AddrFrom16(raw), nil
	}
	return netip.Addr{}, fmt.Errorf("unsupported address size %d", bits)
}

