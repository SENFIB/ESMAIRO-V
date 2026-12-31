//go:build windows

package main

import (
	"encoding/binary"
	"fmt"
	"strconv"
	"strings"
	"runtime"
	"unicode/utf16"
	"unsafe"

	"golang.org/x/sys/windows"
)

// These constants are from the Windows RAS API (ras.h), not from a VPN
// provider. RASENTRYW is versioned; the runtime buffer is sized by RAS itself.
const (
	rasErrorSuccess       = 0
	rasErrorBufferTooSmall = 234
	rasErrorPending        = 733

	rasEORemoteDefaultGateway = 0x00000010
	rasEORequireDataEncryption = 0x00001000
	rasEOSpecificNameServers   = 0x00000004
	rasEORequireEAP            = 0x00020000

	rasEO2IPv6SpecificNameServers       = 0x00001000
	rasEO2IPv6RemoteDefaultGateway      = 0x00002000
	rasEO2RequireMachineCertificates    = 0x00400000
	rasEO2UsePreSharedKeyForIkev2Initiator = 0x00800000

	rasNPIP  = 0x00000004
	rasNPIPv6 = 0x00000008

	rasETVPN          = 2
	rasEncryptionMax   = 2
	rasVPNStrategyIKEv2 = 7

	rasCMUserName     = 0x00000001
	rasCMPassword     = 0x00000002
	rasCMPreSharedKey = 0x00000010

	rasCSConnected    = 0x2000
	rasCSDisconnected = 0x2001
)

// RASIPADDR and RASIPV6ADDR are byte arrays in the public C API.
type rasIPAddr [4]byte
type rasIPv6Addr [16]byte

// rasEntryW matches the Unicode RASENTRYW fields through the IKEv2/network
// outage fields. Newer Windows SDKs append identity/fragmentation fields. The
// API query below allocates the installed structure size and zeroes that tail.
type rasEntryW struct {
	DwSize                  uint32
	DwfOptions              uint32
	DwCountryID             uint32
	DwCountryCode           uint32
	SzAreaCode              [11]uint16
	SzLocalPhoneNumber      [129]uint16
	DwAlternateOffset       uint32
	IPAddr                  rasIPAddr
	IPAddrDNS               rasIPAddr
	IPAddrDNSAlt            rasIPAddr
	IPAddrWINS              rasIPAddr
	IPAddrWINSAlt           rasIPAddr
	DwFrameSize             uint32
	DwfNetProtocols         uint32
	DwFramingProtocol       uint32
	SzScript                [260]uint16
	SzAutodialDll           [260]uint16
	SzAutodialFunc          [260]uint16
	SzDeviceType            [17]uint16
	SzDeviceName            [129]uint16
	SzX25PadType            [33]uint16
	SzX25Address            [201]uint16
	SzX25Facilities         [201]uint16
	SzX25UserData           [201]uint16
	DwChannels              uint32
	DwReserved1             uint32
	DwReserved2             uint32
	DwSubEntries            uint32
	DwDialMode              uint32
	DwDialExtraPercent      uint32
	DwDialExtraSampleSeconds uint32
	DwHangUpExtraPercent    uint32
	DwHangUpExtraSampleSeconds uint32
	DwIdleDisconnectSeconds uint32
	DwType                  uint32
	DwEncryptionType        uint32
	DwCustomAuthKey         uint32
	GUIDID                  [16]byte
	SzCustomDialDll         [260]uint16
	DwVpnStrategy           uint32
	DwfOptions2             uint32
	DwfOptions3             uint32
	SzDnsSuffix             [256]uint16
	DwTcpWindowSize         uint32
	SzPrerequisitePbk       [260]uint16
	SzPrerequisiteEntry     [257]uint16
	DwRedialCount           uint32
	DwRedialPause           uint32
	IPv6AddrDNS             rasIPv6Addr
	IPv6AddrDNSAlt          rasIPv6Addr
	DwIPv4InterfaceMetric   uint32
	DwIPv6InterfaceMetric   uint32
	IPv6Addr                rasIPv6Addr
	DwIPv6PrefixLength      uint32
	DwNetworkOutageTime     uint32
}

// RASCREDENTIALSW has only DWORD and WCHAR members, so its Go layout is the
// same pack(4) layout on 32-bit and 64-bit Windows.
type rasCredentialsW struct {
	DwSize   uint32
	DwMask   uint32
	SzUserName [257]uint16
	SzPassword [257]uint16
	SzDomain   [16]uint16
}

type rasConnStatusW struct {
	DwSize       uint32
	RasConnState uint32
	DwError      uint32
	SzDeviceType [17]uint16
	SzDeviceName [129]uint16
	SzPhoneNumber [129]uint16
}

var (
	rasapi32 = windows.NewLazySystemDLL("rasapi32.dll")
	iphlpapi = windows.NewLazySystemDLL("iphlpapi.dll")

	procRasSetEntryPropertiesW = rasapi32.NewProc("RasSetEntryPropertiesW")
	procRasGetEntryPropertiesW = rasapi32.NewProc("RasGetEntryPropertiesW")
	procRasDeleteEntryW        = rasapi32.NewProc("RasDeleteEntryW")
	procRasSetCredentialsW     = rasapi32.NewProc("RasSetCredentialsW")
	procRasDialW               = rasapi32.NewProc("RasDialW")
	procRasHangUpW             = rasapi32.NewProc("RasHangUpW")
	procRasGetConnectStatusW   = rasapi32.NewProc("RasGetConnectStatusW")
	procRasEnumConnectionsW    = rasapi32.NewProc("RasEnumConnectionsW")
	procConvertLUIDToIndex     = iphlpapi.NewProc("ConvertInterfaceLuidToIndex")
)

func rasCallError(operation string, code uintptr) error {
	if code == rasErrorSuccess {
		return nil
	}
	return fmt.Errorf("%s failed with Windows error %d", operation, code)
}

func writeRASWide(destination []uint16, value string) error {
	encoded := utf16.Encode([]rune(value))
	if len(encoded) >= len(destination) {
		return fmt.Errorf("RAS string %q exceeds its field capacity", value)
	}
	for i := range destination {
		destination[i] = 0
	}
	copy(destination, encoded)
	return nil
}

func rasWide(value string) ([]uint16, uintptr) {
	encoded := append(utf16.Encode([]rune(value)), 0)
	return encoded, uintptr(unsafe.Pointer(&encoded[0]))
}

func readRASWide(buffer []byte, offset, capacity int) (string, error) {
	if offset < 0 || capacity < 1 || offset+capacity*2 > len(buffer) {
		return "", fmt.Errorf("invalid RAS string bounds")
	}
	encoded := make([]uint16, capacity)
	for i := range encoded {
		encoded[i] = binary.LittleEndian.Uint16(buffer[offset+i*2:])
		if encoded[i] == 0 {
			return string(utf16.Decode(encoded[:i])), nil
		}
	}
	return string(utf16.Decode(encoded)), nil
}

func rasPointerSize() int {
	if strconv.IntSize == 64 {
		return 8
	}
	return 4
}

func rasDialParamsSize() int {
	// RASDIALPARAMSW is pack(4), including ULONG_PTR. The fixed prefix ends
	// at offset 2098; callback ID and dwIfIndex follow without x64 alignment.
	if rasPointerSize() == 8 {
		return 2112
	}
	return 2108
}

func putRAS32(buffer []byte, offset int, value uint32) error {
	if offset < 0 || offset+4 > len(buffer) {
		return fmt.Errorf("RAS structure write is out of bounds")
	}
	binary.LittleEndian.PutUint32(buffer[offset:], value)
	return nil
}

func putRASWide(buffer []byte, offset, capacity int, value string) error {
	encoded := utf16.Encode([]rune(value))
	if len(encoded) >= capacity || offset < 0 || offset+capacity*2 > len(buffer) {
		return fmt.Errorf("RAS string %q exceeds its field capacity", value)
	}
	for i := 0; i < capacity; i++ {
		binary.LittleEndian.PutUint16(buffer[offset+i*2:], 0)
	}
	for i, value := range encoded {
		binary.LittleEndian.PutUint16(buffer[offset+i*2:], value)
	}
	return nil
}

// makeRASDialParams builds RASDIALPARAMSW explicitly. This avoids Go's native
// uintptr alignment differing from the RAS header's pack(4) declaration on
// 64-bit Windows.
func makeRASDialParams(entry *PreparedIKE) ([]byte, error) {
	buffer := make([]byte, rasDialParamsSize())
	if err := putRAS32(buffer, 0, uint32(len(buffer))); err != nil {
		return nil, err
	}
	fields := []struct {
		offset   int
		capacity int
		value    string
	}{
		{4, 257, entry.EntryName},
		{518, 129, ""},
		{776, 129, ""},
		{1034, 257, ""},
		{1548, 257, ""},
		{2062, 16, ""},
	}
	if entry.AuthType != "psk" && entry.AuthType != "certificate" {
		fields[3].value = entry.Username
		fields[4].value = entry.Password
	}
	for _, field := range fields {
		if err := putRASWide(buffer, field.offset, field.capacity, field.value); err != nil {
			return nil, err
		}
	}
	// dwSubEntry, dwCallbackId and dwIfIndex remain zero. Keeping the buffer
	// alive through RasDialW is handled by the caller.
	return buffer, nil
}

func newRASEntryBuffer() ([]byte, *rasEntryW, error) {
	var size uint32
	code, _, _ := procRasGetEntryPropertiesW.Call(0, 0, 0,
		uintptr(unsafe.Pointer(&size)), 0, 0)
	if code != rasErrorSuccess && code != rasErrorBufferTooSmall {
		return nil, nil, rasCallError("querying RASENTRYW size", code)
	}
	if size < uint32(unsafe.Sizeof(rasEntryW{})) {
		return nil, nil, fmt.Errorf("installed RASENTRYW layout is too small for IKEv2: %d", size)
	}
	buffer := make([]byte, int(size))
	entry := (*rasEntryW)(unsafe.Pointer(&buffer[0]))
	entry.DwSize = size
	return buffer, entry, nil
}

func setRASCredentials(entry *PreparedIKE) error {
	credentials := rasCredentialsW{DwSize: uint32(unsafe.Sizeof(rasCredentialsW{}))}
	credentials.DwMask = rasCMUserName | rasCMPassword | rasCMPreSharedKey
	if entry.AuthType == "psk" {
		if err := writeRASWide(credentials.SzPassword[:], entry.PSK); err != nil {
			return err
		}
	} else if entry.AuthType != "certificate" {
		if err := writeRASWide(credentials.SzUserName[:], entry.Username); err != nil {
			return err
		}
		if err := writeRASWide(credentials.SzPassword[:], entry.Password); err != nil {
			return err
		}
	}
	name, namePointer := rasWide(entry.EntryName)
	code, _, _ := procRasSetCredentialsW.Call(0, namePointer,
		uintptr(unsafe.Pointer(&credentials)), 0)
	runtime.KeepAlive(name)
	return rasCallError("setting RAS credentials", code)
}

func clearRASCredentials(entryName string) error {
	credentials := rasCredentialsW{
		DwSize: uint32(unsafe.Sizeof(rasCredentialsW{})),
		DwMask: rasCMUserName | rasCMPassword | rasCMPreSharedKey,
	}
	name, namePointer := rasWide(entryName)
	code, _, _ := procRasSetCredentialsW.Call(0, namePointer,
		uintptr(unsafe.Pointer(&credentials)), 0)
	runtime.KeepAlive(name)
	return rasCallError("clearing RAS credentials", code)
}

func dialRAS(entry *PreparedIKE) (uintptr, error) {
	params, err := makeRASDialParams(entry)
	if err != nil {
		return 0, err
	}
	var handle uintptr
	code, _, _ := procRasDialW.Call(0, 0, uintptr(unsafe.Pointer(&params[0])),
		0, 0, uintptr(unsafe.Pointer(&handle)))
	// Keep the raw structure alive until the synchronous part of RasDialW has
	// returned. The connection monitor owns subsequent status calls.
	runtime.KeepAlive(params)
	if code != rasErrorSuccess && code != rasErrorPending {
		return handle, rasCallError("RasDialW", code)
	}
	return handle, nil
}

func getRASStatus(handle uintptr) (rasConnStatusW, error) {
	status := rasConnStatusW{DwSize: uint32(unsafe.Sizeof(rasConnStatusW{}))}
	code, _, _ := procRasGetConnectStatusW.Call(handle, uintptr(unsafe.Pointer(&status)))
	if err := rasCallError("RasGetConnectStatusW", code); err != nil {
		return status, err
	}
	return status, nil
}

type rasConnectionInfo struct {
	Handle uintptr
	Name   string
	LUID   uint64
}

func readRASPointer(buffer []byte, offset int) (uintptr, error) {
	if rasPointerSize() == 8 {
		if offset < 0 || offset+8 > len(buffer) {
			return 0, fmt.Errorf("RAS pointer is out of bounds")
		}
		return uintptr(binary.LittleEndian.Uint64(buffer[offset:])), nil
	}
	if offset < 0 || offset+4 > len(buffer) {
		return 0, fmt.Errorf("RAS pointer is out of bounds")
	}
	return uintptr(binary.LittleEndian.Uint32(buffer[offset:])), nil
}

func alignRAS4(value int) int { return (value + 3) &^ 3 }

func enumRASConnections() ([]rasConnectionInfo, error) {
	capacity := 64 * 1024
	for attempt := 0; attempt < 3; attempt++ {
		buffer := make([]byte, capacity)
		size := uint32(len(buffer))
		var count uint32
		code, _, _ := procRasEnumConnectionsW.Call(
			uintptr(unsafe.Pointer(&buffer[0])), uintptr(unsafe.Pointer(&size)),
			uintptr(unsafe.Pointer(&count)))
		if code == rasErrorBufferTooSmall {
			capacity = int(size) + 1024
			continue
		}
		if err := rasCallError("RasEnumConnectionsW", code); err != nil {
			return nil, err
		}
		result := make([]rasConnectionInfo, 0, count)
		offset := 0
		for index := uint32(0); index < count; index++ {
			if offset+4 > len(buffer) {
				return nil, fmt.Errorf("truncated RAS connection entry")
			}
			entrySize := int(binary.LittleEndian.Uint32(buffer[offset:]))
			if entrySize < 4 || offset+entrySize > len(buffer) {
				return nil, fmt.Errorf("invalid RAS connection entry size")
			}
			handle, err := readRASPointer(buffer, offset+4)
			if err != nil {
				return nil, err
			}
			nameOffset := offset + 4 + rasPointerSize()
			name, err := readRASWide(buffer, nameOffset, 257)
			if err != nil {
				return nil, err
			}
			// RASCONNW after the variable pointer: entry/device/phonebook
			// strings, subentry, GUID, flags, then the 64-bit interface LUID.
			cursor := nameOffset + 257*2 + 17*2 + 129*2 + 260*2
			cursor = alignRAS4(cursor)
			cursor += 4 // dwSubEntry
			cursor = alignRAS4(cursor)
			cursor += 16 // GUID
			cursor = alignRAS4(cursor)
			cursor += 4 // dwFlags
			cursor = alignRAS4(cursor)
			if cursor+8 > offset+entrySize || cursor+8 > len(buffer) {
				return nil, fmt.Errorf("RAS connection entry has no interface LUID")
			}
			luid := binary.LittleEndian.Uint64(buffer[cursor:])
			result = append(result, rasConnectionInfo{Handle: handle, Name: name, LUID: luid})
			offset += entrySize
		}
		return result, nil
	}
	return nil, fmt.Errorf("RasEnumConnectionsW buffer did not stabilize")
}

func findRASConnection(entryName string) (rasConnectionInfo, error) {
	connections, err := enumRASConnections()
	if err != nil {
		return rasConnectionInfo{}, err
	}
	for _, connection := range connections {
		if strings.EqualFold(connection.Name, entryName) {
			return connection, nil
		}
	}
	return rasConnectionInfo{}, fmt.Errorf("RAS connection %q is not present", entryName)
}

func hangUpRAS(handle uintptr) error {
	if handle == 0 {
		return nil
	}
	code, _, _ := procRasHangUpW.Call(handle)
	return rasCallError("RasHangUpW", code)
}

func deleteRASEntry(entryName string) error {
	name, namePointer := rasWide(entryName)
	code, _, _ := procRasDeleteEntryW.Call(0, namePointer)
	runtime.KeepAlive(name)
	return rasCallError("RasDeleteEntryW", code)
}

func interfaceIndexFromLUID(luid uint64) (uint32, error) {
	var index uint32
	luidValue := luid
	code, _, _ := procConvertLUIDToIndex.Call(
		uintptr(unsafe.Pointer(&luidValue)), uintptr(unsafe.Pointer(&index)))
	runtime.KeepAlive(&luidValue)
	if code != 0 {
		return 0, fmt.Errorf("ConvertInterfaceLuidToIndex failed with Windows error %d", code)
	}
	return index, nil
}
