package main

import (
	"encoding/base64"
	"net/netip"
	"strings"
	"testing"
)

func testKey(seed byte) string {
	value := make([]byte, 32)
	for i := range value {
		value[i] = seed + byte(i)
	}
	return base64.StdEncoding.EncodeToString(value)
}

func testRequest(mode string) *Request {
	return &Request{
		Profile: Profile{
			Name:    "test",
			VpnType: "wireguard",
			WireGuard: &WGConfig{
				PrivateKey:  testKey(1),
				PublicKey:   testKey(41),
				Endpoint:    "192.0.2.10:51820",
				AllowedIPs:  "0.0.0.0/0",
				Address:     "10.66.66.2/32",
				DNS:         "1.1.1.1",
				PresharedKey: testKey(81),
			},
		},
		Mode: mode,
		Settings: Settings{
			IPv4: true,
			IPv6: false,
			MTU:  1420,
		},
	}
}

func TestPrepareWireGuardRequest(t *testing.T) {
	request := testRequest("full")
	request.Settings.KillSwitch = true
	request.Settings.DNSLeakProtection = true
	prepared, err := request.Prepare()
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(prepared.UserspaceConfig, "private_key=") ||
		!strings.Contains(prepared.UserspaceConfig, "public_key=") ||
		!strings.Contains(prepared.UserspaceConfig, "preshared_key=") {
		t.Fatal("UAPI configuration is missing required keys")
	}
	if prepared.Endpoint.String() != "192.0.2.10:51820" {
		t.Fatalf("unexpected endpoint %s", prepared.Endpoint)
	}
	if len(prepared.Routes) != 1 || prepared.Routes[0].String() != "0.0.0.0/0" {
		t.Fatalf("unexpected routes %v", prepared.Routes)
	}
}

func TestSplitRulesMustBeInsideAllowedIPs(t *testing.T) {
	request := testRequest("split")
	request.Profile.WireGuard.AllowedIPs = "10.0.0.0/8"
	request.Rules = []Rule{{Type: "ipRange", Target: "192.168.1.0/24", Route: "vpn", Enabled: true}}
	if _, err := request.Prepare(); err == nil {
		t.Fatal("expected an out-of-AllowedIPs rule to be rejected")
	}

	request.Rules[0].Target = "10.20.0.0/16"
	prepared, err := request.Prepare()
	if err != nil {
		t.Fatal(err)
	}
	if len(prepared.Routes) != 1 || prepared.Routes[0].String() != "10.20.0.0/16" {
		t.Fatalf("unexpected split routes %v", prepared.Routes)
	}
}

func TestUnsafeCapabilitiesAreRejected(t *testing.T) {
	request := testRequest("full")
	request.Rules = []Rule{{Type: "app", Target: "C:\\Temp\\app.exe", Route: "vpn", Enabled: true}}
	if _, err := request.Prepare(); err == nil {
		t.Fatal("expected per-app Windows routing to be rejected")
	}

	request = testRequest("split")
	request.Settings.KillSwitch = true
	if _, err := request.Prepare(); err == nil {
		t.Fatal("expected split-mode Kill Switch to be rejected")
	}

	request = testRequest("full")
	request.Settings.DNSLeakProtection = true
	request.Settings.KillSwitch = false
	if _, err := request.Prepare(); err == nil {
		t.Fatal("expected DNS leak protection without Kill Switch to be rejected")
	}
}

func TestRangeToPrefixesStaysInsideRange(t *testing.T) {
	start := netip.MustParseAddr("10.0.0.3")
	end := netip.MustParseAddr("10.0.0.10")
	prefixes, err := rangeToPrefixes(start, end)
	if err != nil {
		t.Fatal(err)
	}
	if len(prefixes) == 0 {
		t.Fatal("empty range summary")
	}
	// Check both sides of the requested range, not just its endpoints. A CIDR
	// summary must cover every requested address and no address outside it.
	for address := netip.MustParseAddr("10.0.0.1"); ; address = address.Next() {
		covered := false
		for _, prefix := range prefixes {
			if prefix.Contains(address) {
				covered = true
				break
			}
		}
		expected := address.Compare(start) >= 0 && address.Compare(end) <= 0
		if covered != expected {
			t.Fatalf("address %s coverage=%v, expected %v (prefixes %v)", address, covered, expected, prefixes)
		}
		if address == netip.MustParseAddr("10.0.0.12") {
			break
		}
	}
}

func TestProtectedResolutionRejectsHostnamesBeforeLookup(t *testing.T) {
	request := testRequest("full")
	request.Settings.KillSwitch = true
	request.Profile.WireGuard.Endpoint = "vpn.example.invalid:51820"
	if _, err := request.Prepare(); err == nil || !strings.Contains(err.Error(), "numeric WireGuard endpoint") {
		t.Fatalf("expected endpoint resolution to be rejected before DNS lookup, got %v", err)
	}

	request = testRequest("full")
	request.Settings.KillSwitch = true
	request.Profile.WireGuard.DNS = "dns.example.invalid"
	if _, err := request.Prepare(); err == nil || !strings.Contains(err.Error(), "numeric DNS servers") {
		t.Fatalf("expected DNS resolution to be rejected before lookup, got %v", err)
	}

	request = testRequest("full")
	request.Settings.DNSLeakProtection = true
	request.Settings.CustomDNS = []string{"dns.example.invalid"}
	if _, err := request.Prepare(); err == nil || !strings.Contains(err.Error(), "numeric DNS servers") {
		t.Fatalf("expected custom DNS lookup to be rejected before lookup, got %v", err)
	}
}

func TestUnprotectedHostnamePreparationStillWorks(t *testing.T) {
	request := testRequest("full")
	request.Profile.WireGuard.Endpoint = "localhost:51820"
	if _, err := request.Prepare(); err != nil {
		t.Fatalf("unprotected localhost endpoint should remain supported: %v", err)
	}
}

func TestHandshakeConfirmationIsExplicit(t *testing.T) {
	if hasConfirmedHandshake("public_key=abc\nrx_bytes=10\n") {
		t.Fatal("a started device without a handshake must not be connected")
	}
	if hasConfirmedHandshake("last_handshake_time_sec=0\n") {
		t.Fatal("zero handshake timestamp is not confirmation")
	}
	if !hasConfirmedHandshake("last_handshake_time_sec=1700000000\n") {
		t.Fatal("positive handshake timestamp was not recognized")
	}
}

func TestStatusErrorIsNotReportedAsSuccessfulCommand(t *testing.T) {
	if err := statusError(map[string]any{"status": "disconnected"}); err != nil {
		t.Fatalf("clean status returned an error: %v", err)
	}
	if err := statusError(map[string]any{"status": "error", "errorMessage": "cleanup failed"}); err == nil {
		t.Fatal("error status was reported as a successful command")
	}
}

func TestInvalidKeysAndFamiliesAreRejected(t *testing.T) {
	request := testRequest("full")
	request.Profile.WireGuard.PrivateKey = "not-a-key"
	if _, err := request.Prepare(); err == nil {
		t.Fatal("expected invalid private key to be rejected")
	}
	request = testRequest("full")
	request.Profile.WireGuard.Endpoint = "[2001:db8::1]:51820"
	if _, err := request.Prepare(); err == nil {
		t.Fatal("expected disabled IPv6 endpoint family to be rejected")
	}
}
