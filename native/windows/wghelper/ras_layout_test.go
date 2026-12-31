package main

import (
	"encoding/binary"
	"net/netip"
	"testing"
	"unsafe"
)

func TestRASWindowsLayouts(t *testing.T) {
	if got := unsafe.Sizeof(rasEntryW{}); got != 5680 {
		t.Fatalf("RASENTRYW prefix size = %d, want 5680", got)
	}
	checks := []struct {
		name string
		got  uintptr
		want uintptr
	}{
		{"szLocalPhoneNumber", unsafe.Offsetof(rasEntryW{}.SzLocalPhoneNumber), 38},
		{"dwAlternateOffset", unsafe.Offsetof(rasEntryW{}.DwAlternateOffset), 296},
		{"dwFrameSize", unsafe.Offsetof(rasEntryW{}.DwFrameSize), 320},
		{"szScript", unsafe.Offsetof(rasEntryW{}.SzScript), 332},
		{"szDeviceType", unsafe.Offsetof(rasEntryW{}.SzDeviceType), 1892},
		{"szDeviceName", unsafe.Offsetof(rasEntryW{}.SzDeviceName), 1926},
		{"dwChannels", unsafe.Offsetof(rasEntryW{}.DwChannels), 3456},
		{"dwType", unsafe.Offsetof(rasEntryW{}.DwType), 3496},
		{"guidId", unsafe.Offsetof(rasEntryW{}.GUIDID), 3508},
		{"dwVpnStrategy", unsafe.Offsetof(rasEntryW{}.DwVpnStrategy), 4044},
		{"dwfOptions2", unsafe.Offsetof(rasEntryW{}.DwfOptions2), 4048},
		{"szDnsSuffix", unsafe.Offsetof(rasEntryW{}.SzDnsSuffix), 4056},
		{"dwRedialCount", unsafe.Offsetof(rasEntryW{}.DwRedialCount), 5608},
		{"ipv6addrDns", unsafe.Offsetof(rasEntryW{}.IPv6AddrDNS), 5616},
		{"dwNetworkOutageTime", unsafe.Offsetof(rasEntryW{}.DwNetworkOutageTime), 5676},
	}
	for _, check := range checks {
		if check.got != check.want {
			t.Errorf("%s offset = %d, want %d", check.name, check.got, check.want)
		}
	}
	if got := unsafe.Sizeof(rasCredentialsW{}); got != 1068 {
		t.Errorf("RASCREDENTIALSW size = %d, want 1068", got)
	}
	if got := unsafe.Sizeof(rasDeviceInfoW{}); got != 296 {
		t.Errorf("RASDEVINFOW size = %d, want 296", got)
	}
	if got := unsafe.Sizeof(rasConnStatusW{}); got != rasConnStatusModernSize {
		t.Errorf("RASCONNSTATUSW size = %d, want %d", got, rasConnStatusModernSize)
	}
	statusOffsets := []struct {
		name string
		got  uintptr
		want uintptr
	}{
		{"localEndPoint", unsafe.Offsetof(rasConnStatusW{}.LocalEndPoint), 564},
		{"remoteEndPoint", unsafe.Offsetof(rasConnStatusW{}.RemoteEndPoint), 584},
		{"rasconnsubstate", unsafe.Offsetof(rasConnStatusW{}.RasConnSubstate), 604},
	}
	for _, check := range statusOffsets {
		if check.got != check.want {
			t.Errorf("%s offset = %d, want %d", check.name, check.got, check.want)
		}
	}
}

func TestRASDialParamsRawLayout(t *testing.T) {
	entry := &PreparedIKE{
		EntryName: "test",
		Server:    "vpn.example.invalid",
		AuthType:  "psk",
		PSK:       "shared-secret",
	}
	for _, pointerSize := range []int{4, 8} {
		size := rasDialParamsSizeForPointerSize(pointerSize)
		buffer, err := makeRASDialParamsWithSize(entry, size)
		if err != nil {
			t.Fatal(err)
		}
		if len(buffer) != size {
			t.Fatalf("pointer size %d: buffer size = %d, want %d", pointerSize, len(buffer), size)
		}
		if got := binary.LittleEndian.Uint32(buffer); int(got) != size {
			t.Errorf("pointer size %d: dwSize = %d", pointerSize, got)
		}
		if got := readRASWideForTest(buffer, 4, 257); got != "test" {
			t.Errorf("pointer size %d: entry name = %q", pointerSize, got)
		}
		for _, offset := range []int{1034, 1548} {
			if got := readRASWideForTest(buffer, offset, 257); got != "" {
				t.Errorf("pointer size %d: PSK was duplicated into dial field at %d: %q", pointerSize, offset, got)
			}
		}
		if pointerSize == 8 {
			if got := binary.LittleEndian.Uint64(buffer[2112:]); got != 0 {
				t.Errorf("x64 szEncPassword = %#x, want NULL", got)
			}
		} else if got := binary.LittleEndian.Uint32(buffer[2108:]); got != 0 {
			t.Errorf("x86 szEncPassword = %#x, want NULL", got)
		}
	}
	if _, err := makeRASDialParams(&PreparedIKE{AuthType: "eap-mschapv2"}); err == nil {
		t.Fatal("EAP-MSCHAPv2 must fail closed instead of creating a partial dial")
	}
}

func TestRASDialParamsNeverDuplicatePsk(t *testing.T) {
	entry := &PreparedIKE{
		EntryName: "test",
		Server:    "vpn.example.invalid",
		Username:  "alice",
		Password:  "ordinary-password",
		PSK:       "shared-secret",
		AuthType:  "psk",
	}
	buffer, err := makeRASDialParams(entry)
	if err != nil {
		t.Fatal(err)
	}
	if got := readRASWideForTest(buffer, 1034, 257); got != "" {
		t.Errorf("PSK dial unexpectedly contains username %q", got)
	}
	if got := readRASWideForTest(buffer, 1548, 257); got != "" {
		t.Errorf("PSK dial unexpectedly contains password %q", got)
	}
}

func TestRASConnectionLayoutsAndEnumeration(t *testing.T) {
	for _, test := range []struct {
		pointerSize  int
		size         int
		legacySize   int
		handleOffset int
		nameOffset   int
		luidOffset   int
		handle       uintptr
		luid         uint64
	}{
		{pointerSize: 8, size: 1388, legacySize: 1372, handleOffset: 4, nameOffset: 12, luidOffset: 1364, handle: 0x1122334455667788, luid: 0x0102030405060708},
		{pointerSize: 4, size: 1384, legacySize: 1368, handleOffset: 4, nameOffset: 8, luidOffset: 1360, handle: 0x11223344, luid: 0x0102030405060708},
	} {
		layout := rasConnectionLayoutForPointerSize(test.pointerSize)
		if layout.size != test.size || layout.legacySize != test.legacySize ||
			layout.handleOffset != test.handleOffset || layout.nameOffset != test.nameOffset ||
			layout.luidOffset != test.luidOffset {
			t.Fatalf("unexpected layout for pointer size %d: %+v", test.pointerSize, layout)
		}
		buffer := make([]byte, layout.size)
		binary.LittleEndian.PutUint32(buffer, uint32(layout.size))
		if test.pointerSize == 8 {
			binary.LittleEndian.PutUint64(buffer[layout.handleOffset:], uint64(test.handle))
		} else {
			binary.LittleEndian.PutUint32(buffer[layout.handleOffset:], uint32(test.handle))
		}
		if err := putRASWide(buffer, layout.nameOffset, 257, "ESMAIRO-test"); err != nil {
			t.Fatal(err)
		}
		binary.LittleEndian.PutUint64(buffer[layout.luidOffset:], test.luid)
		connections, err := parseRASConnections(buffer, 1, layout.size, layout)
		if err != nil {
			t.Fatal(err)
		}
		if len(connections) != 1 || connections[0].Handle != test.handle ||
			connections[0].Name != "ESMAIRO-test" || connections[0].LUID != test.luid {
			t.Fatalf("pointer size %d: parsed connection = %+v", test.pointerSize, connections)
		}
	}
}

func TestRASDeviceParsingAndErrors(t *testing.T) {
	if rasErrorPending != 600 || rasErrorBufferTooSmall != 603 ||
		rasErrorCannotFindPhonebook != 623 || rasErrorInvalidSize != 632 {
		t.Fatal("RAS error constants do not match the SDK RASBASE=600 contract")
	}
	buffer := make([]byte, rasDeviceInfoSize())
	binary.LittleEndian.PutUint32(buffer, uint32(rasDeviceInfoSize()))
	if err := putRASWide(buffer, 4, 17, "vpn"); err != nil {
		t.Fatal(err)
	}
	if err := putRASWide(buffer, 38, 129, "Microsoft IKEv2"); err != nil {
		t.Fatal(err)
	}
	devices, err := parseRASDevices(buffer, 1)
	if err != nil {
		t.Fatal(err)
	}
	deviceType, _ := readRASWideFromDevice(devices[0].SzDeviceType[:])
	name, _ := readRASWideFromDevice(devices[0].SzDeviceName[:])
	if deviceType != "vpn" || name != "Microsoft IKEv2" {
		t.Fatalf("unexpected device %q %q", deviceType, name)
	}
	if !rasErrorIs(rasCallError("test", rasErrorBufferTooSmall), rasErrorBufferTooSmall) {
		t.Fatal("typed RAS error was not recognized")
	}
	if rasErrorIs(rasCallError("test", rasErrorPending), rasErrorBufferTooSmall) {
		t.Fatal("RAS error codes were confused")
	}
}

func TestRASEntryRequiredFieldsAndDNS(t *testing.T) {
	request := &PreparedRequest{
		Request: Request{
			Mode:     "full",
			Settings: Settings{IPv4: true, IPv6: true},
		},
		IKE: &PreparedIKE{Server: "vpn.example.invalid", AuthType: "psk"},
		DNS: []netip.Addr{
			netip.MustParseAddr("192.0.2.53"),
			netip.MustParseAddr("192.0.2.54"),
			netip.MustParseAddr("2001:db8::53"),
		},
	}
	entry := rasEntryW{DwSize: uint32(unsafe.Sizeof(rasEntryW{}))}
	if err := configureRASEntry(&entry, request, "Microsoft IKEv2"); err != nil {
		t.Fatal(err)
	}
	if err := validateRASEntryRequiredFields(&entry); err != nil {
		t.Fatal(err)
	}
	if entry.DwFramingProtocol != rasFPPP || entry.DwType != rasETVPN ||
		entry.DwVpnStrategy != rasVPNStrategyIKEv2 {
		t.Fatalf("required IKEv2 entry fields were not set: %+v", entry)
	}
	if entry.DwfNetProtocols != rasNPIP|rasNPIPv6 {
		t.Errorf("network protocols = %#x", entry.DwfNetProtocols)
	}
	if entry.DwfOptions&rasEORemoteDefaultGateway == 0 ||
		entry.DwfOptions2&rasEO2UsePreSharedKeyForIkev2Initiator == 0 {
		t.Errorf("full-tunnel/PSK options were not set: %#x %#x", entry.DwfOptions, entry.DwfOptions2)
	}
	if got := binary.LittleEndian.Uint32(entry.IPAddrDNS[:]); got != 0x350200c0 {
		// 192.0.2.53 in little-endian byte order is c0 00 02 35.
		t.Errorf("unexpected primary IPv4 DNS bytes: %#x", got)
	}
	if entry.IPAddrDNSAlt[3] != 54 || entry.IPv6AddrDNS[15] != 0x53 {
		t.Errorf("alternate/IPv6 DNS fields were not populated")
	}

	entry = rasEntryW{DwSize: uint32(unsafe.Sizeof(rasEntryW{}))}
	if err := configureRASEntry(&entry, request, ""); err == nil {
		t.Fatal("expected a missing RAS device name to be rejected")
	}
	request.DNS = append(request.DNS, netip.MustParseAddr("192.0.2.55"))
	if err := configureRASEntry(&entry, request, "Microsoft IKEv2"); err == nil {
		t.Fatal("expected more than two IPv4 DNS servers to be rejected")
	}
}

func TestRASEntryClearsStaleAuthenticationModes(t *testing.T) {
	request := &PreparedRequest{
		Request: Request{Mode: "full", Settings: Settings{IPv4: true}},
		IKE:     &PreparedIKE{Server: "vpn.example.invalid", AuthType: "psk"},
	}
	entry := rasEntryW{
		DwfOptions: rasEORequiredAuthenticationMask | 0x00000001,
		DwfOptions2: rasEO2UsePreSharedKey | rasEO2DontUseRasCredentials |
			rasEO2RequireMachineCertificates | rasEO2UsePreSharedKeyForIkev2Initiator |
			rasEO2UsePreSharedKeyForIkev2Responder | 0x00000001,
	}
	if err := configureRASEntry(&entry, request, "Microsoft IKEv2"); err != nil {
		t.Fatal(err)
	}
	if got := entry.DwfOptions & rasEORequiredAuthenticationMask; got != rasEORequireDataEncryption {
		t.Fatalf("PSK authentication options = %#x, want data encryption only", got)
	}
	if entry.DwfOptions&0x00000001 == 0 || entry.DwfOptions2&0x00000001 == 0 {
		t.Fatal("unrelated RAS default options should be preserved")
	}
	if entry.DwfOptions2&(rasEO2UsePreSharedKey|rasEO2DontUseRasCredentials|
		rasEO2RequireMachineCertificates|rasEO2UsePreSharedKeyForIkev2Responder) != 0 {
		t.Fatalf("stale authentication options remain in dwfOptions2: %#x", entry.DwfOptions2)
	}
	if entry.DwfOptions2&rasEO2UsePreSharedKeyForIkev2Initiator == 0 {
		t.Fatal("PSK initiator flag was not selected")
	}
}

func TestRASEntryRejectsEAP(t *testing.T) {
	request := &PreparedRequest{
		Request: Request{Mode: "full", Settings: Settings{IPv4: true}},
		IKE:     &PreparedIKE{Server: "vpn.example.invalid", AuthType: "eap-mschapv2"},
	}
	entry := rasEntryW{}
	if err := configureRASEntry(&entry, request, "Microsoft IKEv2"); err == nil {
		t.Fatal("expected EAP-MSCHAPv2 to fail closed instead of creating a partial entry")
	}
}

func TestRASEntryRejectsUnsupportedAuthentication(t *testing.T) {
	request := &PreparedRequest{
		Request: Request{Mode: "full", Settings: Settings{IPv4: true}},
		IKE:     &PreparedIKE{Server: "vpn.example.invalid", AuthType: "eap-gtc"},
	}
	entry := rasEntryW{}
	if err := configureRASEntry(&entry, request, "Microsoft IKEv2"); err == nil {
		t.Fatal("expected an unsupported EAP method to fail closed")
	}
}

func readRASWideForTest(buffer []byte, offset, capacity int) string {
	value, err := readRASWide(buffer, offset, capacity)
	if err != nil {
		return "<error>"
	}
	return value
}
