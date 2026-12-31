//go:build windows

package main

import (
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
	if got := unsafe.Sizeof(rasConnStatusW{}); got != 564 {
		t.Errorf("RASCONNSTATUSW size = %d, want 564", got)
	}
}

func TestRASDialParamsRawLayout(t *testing.T) {
	entry := &PreparedIKE{EntryName: "test", Username: "alice", Password: "secret", AuthType: "eap-mschapv2"}
	buffer, err := makeRASDialParams(entry)
	if err != nil {
		t.Fatal(err)
	}
	if len(buffer) != rasDialParamsSize() {
		t.Fatalf("buffer size = %d, want %d", len(buffer), rasDialParamsSize())
	}
	if got := readRASWideForTest(buffer, 4, 257); got != "test" {
		t.Errorf("entry name = %q", got)
	}
	if got := readRASWideForTest(buffer, 1034, 257); got != "alice" {
		t.Errorf("username = %q", got)
	}
	if got := readRASWideForTest(buffer, 1548, 257); got != "secret" {
		t.Errorf("password = %q", got)
	}
}

func readRASWideForTest(buffer []byte, offset, capacity int) string {
	value, err := readRASWide(buffer, offset, capacity)
	if err != nil {
		return "<error>"
	}
	return value
}
