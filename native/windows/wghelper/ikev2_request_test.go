package main

import (
	"strings"
	"testing"
)

func testIKERequest() *Request {
	return &Request{
		Profile: Profile{
			ID:       "6f1b4d6e-1111-4222-8333-444444444444",
			Name:     "test IKEv2",
			Server:   "vpn.example.invalid",
			VpnType:  "ikev2",
			Username: "alice",
			Ikev2: &IKEConfig{
				Server:   "vpn.example.invalid",
				AuthType: "psk",
			},
		},
		Secrets: map[string]string{"psk": "secret-password"},
		Mode:    "full",
		Settings: Settings{
			IPv4: true,
			IPv6: false,
			MTU:  1420,
		},
	}
}

func TestPrepareIKEv2Request(t *testing.T) {
	request := testIKERequest()
	prepared, err := request.Prepare()
	if err != nil {
		t.Fatal(err)
	}
	if prepared.Protocol != "ikev2" || prepared.IKE == nil {
		t.Fatal("IKEv2 preparation did not select the RAS backend")
	}
	if prepared.IKE.Server != "vpn.example.invalid" || prepared.IKE.Port != 500 {
		t.Fatalf("unexpected endpoint %s:%d", prepared.IKE.Server, prepared.IKE.Port)
	}
	if prepared.IKE.PSK != "secret-password" || prepared.IKE.Password != "" || prepared.UserspaceConfig != "" {
		t.Fatal("IKEv2 PSK request must not create a WireGuard UAPI configuration or duplicate credentials")
	}
	if len(prepared.Routes) != 1 || prepared.Routes[0].String() != "0.0.0.0/0" {
		t.Fatalf("unexpected full-tunnel routes %v", prepared.Routes)
	}
}

func TestIKEv2ProtocolSettingsAndPsk(t *testing.T) {
	request := testIKERequest()
	request.Profile.Ikev2 = nil
	request.Profile.ProtocolSettings = map[string]string{
		"server":   "[2001:db8::1]:500",
		"authType": "psk",
		"psk":      "profile-secret",
	}
	request.Profile.Username = ""
	request.Secrets = map[string]string{"psk": "secure-secret"}
	request.Settings.IPv6 = true
	prepared, err := request.Prepare()
	if err != nil {
		t.Fatal(err)
	}
	if prepared.IKE.Server != "2001:db8::1" || prepared.IKE.AuthType != "psk" || prepared.IKE.PSK != "secure-secret" {
		t.Fatalf("protocol settings/secrets were not applied: %+v", prepared.IKE)
	}
}

func TestIKEv2EndpointParsing(t *testing.T) {
	tests := []struct {
		input string
		host  string
		port  int
	}{
		{"vpn.example.com", "vpn.example.com", 500},
		{"vpn.example.com:500", "vpn.example.com", 500},
		{"[2001:db8::1]:4500", "2001:db8::1", 4500},
		{"2001:db8::1", "2001:db8::1", 500},
	}
	for _, test := range tests {
		host, port, err := parseIKEEndpoint(test.input)
		if err != nil || host != test.host || port != test.port {
			t.Errorf("parseIKEEndpoint(%q) = %q, %d, %v; want %q, %d", test.input, host, port, err, test.host, test.port)
		}
	}
	for _, input := range []string{"", "host:bad", "[2001:db8::1]tail", "[192.0.2.1]:500", "[fe80::1%eth0]:500", "bad host"} {
		if _, _, err := parseIKEEndpoint(input); err == nil {
			t.Errorf("expected %q to be rejected", input)
		}
	}
}

func TestIKEv2RejectsUnsafeOrUnsupportedRouting(t *testing.T) {
	request := testIKERequest()
	request.Settings.KillSwitch = true
	if _, err := request.Prepare(); err == nil || !strings.Contains(err.Error(), "Kill Switch") {
		t.Fatal("expected RAS Kill Switch request to be rejected")
	}

	request = testIKERequest()
	request.Mode = "split"
	request.Rules = []Rule{{Type: "app", Target: "C:\\Temp\\app.exe", Route: "vpn", Enabled: true}}
	if _, err := request.Prepare(); err == nil {
		t.Fatal("expected per-app RAS routing to be rejected")
	}

	request = testIKERequest()
	request.Mode = "split"
	request.Rules = []Rule{{Type: "cidr", Target: "10.20.0.0/16", Route: "vpn", Enabled: true}}
	prepared, err := request.Prepare()
	if err != nil {
		t.Fatal(err)
	}
	if len(prepared.Routes) != 1 || prepared.Routes[0].String() != "10.20.0.0/16" {
		t.Fatalf("unexpected split routes %v", prepared.Routes)
	}
}

func TestIKEv2CustomDNSRequiresNumericEnabledFamily(t *testing.T) {
	request := testIKERequest()
	request.Settings.CustomDNS = []string{"dns.example.invalid"}
	if _, err := request.Prepare(); err == nil || !strings.Contains(err.Error(), "numeric") {
		t.Fatal("expected a hostname DNS server to be rejected without resolution")
	}

	request = testIKERequest()
	request.Settings.CustomDNS = []string{"2001:db8::53"}
	if _, err := request.Prepare(); err == nil || !strings.Contains(err.Error(), "family is disabled") {
		t.Fatal("expected a DNS server in a disabled family to be rejected")
	}

	request = testIKERequest()
	request.Settings.CustomDNS = []string{"192.0.2.53", "192.0.2.53"}
	prepared, err := request.Prepare()
	if err != nil {
		t.Fatal(err)
	}
	if len(prepared.DNS) != 1 || prepared.DNS[0].String() != "192.0.2.53" {
		t.Fatalf("unexpected deduplicated DNS servers: %v", prepared.DNS)
	}
}

func TestIKEv2RejectsUnsupportedRASAuthenticationAndPorts(t *testing.T) {
	for _, test := range []struct {
		name     string
		authType string
		server   string
		contains string
	}{
		{name: "certificate", authType: "certificate", server: "vpn.example.invalid", contains: "certificate"},
		{name: "EAP-MSCHAPv2", authType: "eap-mschapv2", server: "vpn.example.invalid", contains: "PSK only"},
		{name: "GTC", authType: "eap-gtc", server: "vpn.example.invalid", contains: "PSK only"},
		{name: "MD5", authType: "eap-md5", server: "vpn.example.invalid", contains: "PSK only"},
		{name: "custom port", authType: "psk", server: "vpn.example.invalid:4500", contains: "UDP/500"},
	} {
		t.Run(test.name, func(t *testing.T) {
			request := testIKERequest()
			request.Profile.Ikev2.AuthType = test.authType
			request.Profile.Server = test.server
			request.Profile.Ikev2.Server = test.server
			_, err := request.Prepare()
			if err == nil || !strings.Contains(err.Error(), test.contains) {
				t.Fatalf("expected error containing %q, got %v", test.contains, err)
			}
		})
	}
}

func TestIKEv2RequiresPsk(t *testing.T) {
	request := testIKERequest()
	request.Secrets = nil
	if _, err := request.Prepare(); err == nil || !strings.Contains(err.Error(), "pre-shared key") {
		t.Fatal("expected missing PSK to be rejected")
	}
}

func TestParseRequestAcceptsIKEv2WithoutWireGuardConfig(t *testing.T) {
	data := []byte(`{"profile":{"id":"id","name":"ike","server":"vpn.example","vpnType":"ikev2"},"settings":{"ipv4":true,"ipv6":false}}`)
	request, err := parseRequest(data)
	if err != nil {
		t.Fatal(err)
	}
	if request.Profile.VpnType != "ikev2" {
		t.Fatalf("unexpected protocol %q", request.Profile.VpnType)
	}
}
