package main

import (
	"fmt"
	"net/netip"
	"unsafe"
)

// configureRASEntry fills the fields required by RasSetEntryPropertiesW. The
// caller supplies the device name returned by RasEnumDevicesW; keeping that
// OS query separate makes the structure and DNS behavior unit-testable.
func configureRASEntry(entry *rasEntryW, request *PreparedRequest, deviceName string) error {
	if entry == nil || request == nil || request.IKE == nil {
		return fmt.Errorf("missing RAS entry or IKEv2 request")
	}
	if deviceName == "" {
		return fmt.Errorf("Windows RAS did not provide an IKEv2 device name")
	}
	prepared := request.IKE
	if err := writeRASWide(entry.SzLocalPhoneNumber[:], prepared.Server); err != nil {
		return err
	}
	if err := writeRASWide(entry.SzDeviceType[:], "vpn"); err != nil {
		return err
	}
	if err := writeRASWide(entry.SzDeviceName[:], deviceName); err != nil {
		return err
	}

	// Preserve unrelated defaults returned by RAS, but make every option owned
	// by this adapter explicit so a reused default structure cannot enable an
	// unintended gateway or authentication mode. In particular, RAS requires
	// all RequiredXXX flags and RASEO_Custom to be cleared before choosing a
	// method; clearing only RequireEAP is not sufficient.
	entry.DwfOptions &^= rasEORemoteDefaultGateway | rasEORequiredAuthenticationMask
	entry.DwfOptions2 &^= rasEO2IPv6RemoteDefaultGateway |
		rasEO2UsePreSharedKey | rasEO2DontUseRasCredentials |
		rasEO2RequireMachineCertificates | rasEO2UsePreSharedKeyForIkev2Initiator |
		rasEO2UsePreSharedKeyForIkev2Responder
	entry.DwfOptions |= rasEORequireDataEncryption
	entry.DwfNetProtocols = 0
	if request.Request.Settings.IPv4 {
		entry.DwfNetProtocols |= rasNPIP
	}
	if request.Request.Settings.IPv6 {
		entry.DwfNetProtocols |= rasNPIPv6
	}
	if request.Request.Mode == "full" {
		entry.DwfOptions |= rasEORemoteDefaultGateway
		if request.Request.Settings.IPv6 {
			entry.DwfOptions2 |= rasEO2IPv6RemoteDefaultGateway
		}
	}
	if prepared.AuthType != "psk" {
		return fmt.Errorf("Windows RAS IKEv2 currently supports PSK only; EAP-MSCHAPv2 identity handling is not implemented")
	}
	entry.DwfOptions2 |= rasEO2UsePreSharedKeyForIkev2Initiator
	entry.DwFramingProtocol = rasFPPP
	entry.DwType = rasETVPN
	entry.DwEncryptionType = rasEncryptionMax
	entry.DwVpnStrategy = rasVPNStrategyIKEv2
	entry.DwRedialCount = 0
	entry.DwRedialPause = 0
	return configureRASDNS(entry, request)
}

func configureRASDNS(entry *rasEntryW, request *PreparedRequest) error {
	if entry == nil || request == nil {
		return fmt.Errorf("missing RAS DNS request")
	}
	var ipv4, ipv6 []netip.Addr
	for _, server := range request.DNS {
		if server.Is4() {
			if !request.Request.Settings.IPv4 {
				return fmt.Errorf("IPv4 DNS server %q is in a disabled family", server.String())
			}
			ipv4 = append(ipv4, server)
		} else if server.Is6() {
			if !request.Request.Settings.IPv6 {
				return fmt.Errorf("IPv6 DNS server %q is in a disabled family", server.String())
			}
			ipv6 = append(ipv6, server)
		} else {
			return fmt.Errorf("invalid DNS server %q", server.String())
		}
	}
	if len(ipv4) > 2 || len(ipv6) > 2 {
		return fmt.Errorf("RAS supports at most two DNS servers per IP family")
	}

	// Clear both primary and alternate fields before filling them. This also
	// prevents stale servers when a default RASENTRYW is reused.
	for i := range entry.IPAddrDNS {
		entry.IPAddrDNS[i] = 0
		entry.IPAddrDNSAlt[i] = 0
	}
	for i := range entry.IPv6AddrDNS {
		entry.IPv6AddrDNS[i] = 0
		entry.IPv6AddrDNSAlt[i] = 0
	}
	entry.DwfOptions &^= rasEOSpecificNameServers
	entry.DwfOptions2 &^= rasEO2IPv6SpecificNameServers
	for index, server := range ipv4 {
		bytes := server.As4()
		if index == 0 {
			copy(entry.IPAddrDNS[:], bytes[:])
			entry.DwfOptions |= rasEOSpecificNameServers
		} else {
			copy(entry.IPAddrDNSAlt[:], bytes[:])
		}
	}
	for index, server := range ipv6 {
		bytes := server.As16()
		if index == 0 {
			copy(entry.IPv6AddrDNS[:], bytes[:])
			entry.DwfOptions2 |= rasEO2IPv6SpecificNameServers
		} else {
			copy(entry.IPv6AddrDNSAlt[:], bytes[:])
		}
	}
	return nil
}

func validateRASEntryRequiredFields(entry *rasEntryW) error {
	if entry == nil {
		return fmt.Errorf("missing RASENTRYW")
	}
	phone, _ := readRASWideFromDevice(entry.SzLocalPhoneNumber[:])
	deviceType, _ := readRASWideFromDevice(entry.SzDeviceType[:])
	deviceName, _ := readRASWideFromDevice(entry.SzDeviceName[:])
	missing := make([]string, 0, 7)
	if entry.DwSize != uint32(unsafe.Sizeof(*entry)) {
		return fmt.Errorf("unsupported RASENTRYW dwSize %d", entry.DwSize)
	}
	if phone == "" {
		missing = append(missing, "szLocalPhoneNumber")
	}
	if deviceType == "" {
		missing = append(missing, "szDeviceType")
	}
	if deviceName == "" {
		missing = append(missing, "szDeviceName")
	}
	if entry.DwFramingProtocol == 0 {
		missing = append(missing, "dwFramingProtocol")
	}
	if entry.DwfOptions == 0 {
		missing = append(missing, "dwfOptions")
	}
	if entry.DwType == 0 {
		missing = append(missing, "dwType")
	}
	if entry.DwfNetProtocols == 0 {
		missing = append(missing, "dwfNetProtocols")
	}
	if len(missing) != 0 {
		return fmt.Errorf("RASENTRYW is missing required field(s): %v", missing)
	}
	return nil
}
