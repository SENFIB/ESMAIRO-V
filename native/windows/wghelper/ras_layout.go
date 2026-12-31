package main

import (
	"encoding/binary"
	"errors"
	"fmt"
	"strconv"
	"unicode/utf16"
	"unsafe"
)

// RAS uses #include <pshpack4.h>. These layouts target the Windows 10
// 0x601 RAS ABI (the same fields used by VS_Ikev2Only and IKEv2 DNS).
// Keep the byte layouts here, rather than relying on Go's pointer alignment.
const (
	rasErrorSuccess             = 0
	rasErrorPending             = 600
	rasErrorInvalidPortHandle   = 601
	rasErrorBufferTooSmall      = 603
	rasErrorPortNotConnected    = 606
	rasErrorAsyncRequestPending = 616
	rasErrorCannotFindPhonebook = 623
	rasErrorInvalidSize         = 632
	rasErrorInvalidParameter    = 87
	rasErrorCancelled           = 1223

	rasEORemoteDefaultGateway  = 0x00000010
	rasEOSpecificNameServers   = 0x00000004
	rasEORequireEncryptedPw    = 0x00000400
	rasEORequireMsEncryptedPw  = 0x00000800
	rasEORequireDataEncryption = 0x00001000
	rasEORequireEAP            = 0x00020000
	rasEORequirePAP            = 0x00040000
	rasEORequireSPAP           = 0x00080000
	rasEOCustom                = 0x00100000
	rasEORequireCHAP           = 0x08000000
	rasEORequireMsCHAP         = 0x10000000
	rasEORequireMsCHAP2        = 0x20000000
	rasEORequireW95MSCHAP      = 0x40000000
	// Microsoft requires all RASEO_RequiredXXX flags and RASEO_Custom to be
	// cleared before selecting an authentication method on a reused default
	// RASENTRYW. Keep this mask explicit so a stale default cannot add PAP,
	// CHAP, or another password method to our IKEv2 profile.
	rasEORequiredAuthenticationMask = rasEORequireEncryptedPw |
		rasEORequireMsEncryptedPw | rasEORequireDataEncryption |
		rasEORequireEAP | rasEORequirePAP | rasEORequireSPAP |
		rasEOCustom | rasEORequireCHAP | rasEORequireMsCHAP |
		rasEORequireMsCHAP2 | rasEORequireW95MSCHAP
	rasEO2UsePreSharedKey                  = 0x00000010
	rasEO2DontUseRasCredentials            = 0x00000008
	rasEO2IPv6SpecificNameServers          = 0x00001000
	rasEO2IPv6RemoteDefaultGateway         = 0x00002000
	rasEO2RequireMachineCertificates       = 0x00400000
	rasEO2UsePreSharedKeyForIkev2Initiator = 0x00800000
	rasEO2UsePreSharedKeyForIkev2Responder = 0x01000000

	rasNPIP   = 0x00000004
	rasNPIPv6 = 0x00000008
	rasFPPP   = 0x00000001

	rasETVPN            = 2
	rasEncryptionMax    = 2
	rasVPNStrategyIKEv2 = 7

	rasCMUserName     = 0x00000001
	rasCMPassword     = 0x00000002
	rasCMDomain       = 0x00000004
	rasCMPreSharedKey = 0x00000010

	rasCSConnected    = 0x2000
	rasCSDisconnected = 0x2001

	rasConnStatusPrefixSize = 564
	rasConnStatusModernSize = 608
)

type rasIPAddr [4]byte
type rasIPv6Addr [16]byte

// rasEntryW is RASENTRYW through dwNetworkOutageTime. RAS may append alternate
// phone numbers to the allocation; dwSize identifies the structure version,
// not the allocation length.
type rasEntryW struct {
	DwSize                     uint32
	DwfOptions                 uint32
	DwCountryID                uint32
	DwCountryCode              uint32
	SzAreaCode                 [11]uint16
	SzLocalPhoneNumber         [129]uint16
	DwAlternateOffset          uint32
	IPAddr                     rasIPAddr
	IPAddrDNS                  rasIPAddr
	IPAddrDNSAlt               rasIPAddr
	IPAddrWINS                 rasIPAddr
	IPAddrWINSAlt              rasIPAddr
	DwFrameSize                uint32
	DwfNetProtocols            uint32
	DwFramingProtocol          uint32
	SzScript                   [260]uint16
	SzAutodialDll              [260]uint16
	SzAutodialFunc             [260]uint16
	SzDeviceType               [17]uint16
	SzDeviceName               [129]uint16
	SzX25PadType               [33]uint16
	SzX25Address               [201]uint16
	SzX25Facilities            [201]uint16
	SzX25UserData              [201]uint16
	DwChannels                 uint32
	DwReserved1                uint32
	DwReserved2                uint32
	DwSubEntries               uint32
	DwDialMode                 uint32
	DwDialExtraPercent         uint32
	DwDialExtraSampleSeconds   uint32
	DwHangUpExtraPercent       uint32
	DwHangUpExtraSampleSeconds uint32
	DwIdleDisconnectSeconds    uint32
	DwType                     uint32
	DwEncryptionType           uint32
	DwCustomAuthKey            uint32
	GUIDID                     [16]byte
	SzCustomDialDll            [260]uint16
	DwVpnStrategy              uint32
	DwfOptions2                uint32
	DwfOptions3                uint32
	SzDnsSuffix                [256]uint16
	DwTcpWindowSize            uint32
	SzPrerequisitePbk          [260]uint16
	SzPrerequisiteEntry        [257]uint16
	DwRedialCount              uint32
	DwRedialPause              uint32
	IPv6AddrDNS                rasIPv6Addr
	IPv6AddrDNSAlt             rasIPv6Addr
	DwIPv4InterfaceMetric      uint32
	DwIPv6InterfaceMetric      uint32
	IPv6Addr                   rasIPv6Addr
	DwIPv6PrefixLength         uint32
	DwNetworkOutageTime        uint32
}

type rasCredentialsW struct {
	DwSize     uint32
	DwMask     uint32
	SzUserName [257]uint16
	SzPassword [257]uint16
	SzDomain   [16]uint16
}

// RASTUNNELENDPOINT is DWORD plus a 16-byte IPv4/IPv6 union. pack(4) makes
// this 20 bytes on both architectures.
type rasTunnelEndpointW struct {
	DwType  uint32
	Address [16]byte
}

type rasConnStatusW struct {
	DwSize          uint32
	RasConnState    uint32
	DwError         uint32
	SzDeviceType    [17]uint16
	SzDeviceName    [129]uint16
	SzPhoneNumber   [129]uint16
	LocalEndPoint   rasTunnelEndpointW
	RemoteEndPoint  rasTunnelEndpointW
	RasConnSubstate uint32
}

// RASDEVINFOW has no pointer-sized members and is identical on x86/x64.
type rasDeviceInfoW struct {
	DwSize       uint32
	SzDeviceType [17]uint16
	SzDeviceName [129]uint16
}

var errRASConnectionNotFound = errors.New("RAS connection not found")

type rasAPIError struct {
	Operation string
	Code      uintptr
}

func (e *rasAPIError) Error() string {
	if name := rasErrorName(e.Code); name != "" {
		return fmt.Sprintf("%s failed with %s (%d)", e.Operation, name, e.Code)
	}
	return fmt.Sprintf("%s failed with Windows error %d", e.Operation, e.Code)
}

func rasErrorName(code uintptr) string {
	switch code {
	case rasErrorPending:
		return "ERROR_PENDING"
	case rasErrorInvalidPortHandle:
		return "ERROR_INVALID_PORT_HANDLE"
	case rasErrorBufferTooSmall:
		return "ERROR_BUFFER_TOO_SMALL"
	case rasErrorPortNotConnected:
		return "ERROR_PORT_NOT_CONNECTED"
	case rasErrorAsyncRequestPending:
		return "ERROR_ASYNC_REQUEST_PENDING"
	case rasErrorCannotFindPhonebook:
		return "ERROR_CANNOT_FIND_PHONEBOOK_ENTRY"
	case rasErrorInvalidSize:
		return "ERROR_INVALID_SIZE"
	case rasErrorInvalidParameter:
		return "ERROR_INVALID_PARAMETER"
	case rasErrorCancelled:
		return "ERROR_CANCELLED"
	default:
		return ""
	}
}

func rasCallError(operation string, code uintptr) error {
	if code == rasErrorSuccess {
		return nil
	}
	return &rasAPIError{Operation: operation, Code: code}
}

func rasErrorIs(err error, code uintptr) bool {
	var apiError *rasAPIError
	return errors.As(err, &apiError) && apiError.Code == code
}

func joinRASErrors(errs ...error) error {
	filtered := make([]error, 0, len(errs))
	for _, err := range errs {
		if err != nil {
			filtered = append(filtered, err)
		}
	}
	return errors.Join(filtered...)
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
	if offset < 0 || capacity < 1 || offset > len(buffer) || capacity > (len(buffer)-offset)/2 {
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

func putRAS32(buffer []byte, offset int, value uint32) error {
	if offset < 0 || offset > len(buffer) || len(buffer)-offset < 4 {
		return fmt.Errorf("RAS structure write is out of bounds")
	}
	binary.LittleEndian.PutUint32(buffer[offset:], value)
	return nil
}

func putRASWide(buffer []byte, offset, capacity int, value string) error {
	encoded := utf16.Encode([]rune(value))
	if len(encoded) >= capacity || offset < 0 || offset > len(buffer) || capacity > (len(buffer)-offset)/2 {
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

func rasPointerSize() int {
	if strconv.IntSize == 64 {
		return 8
	}
	return 4
}

func rasDialParamsSizeForPointerSize(pointerSize int) int {
	if pointerSize == 8 {
		return 2120 // includes szEncPassword
	}
	if pointerSize == 4 {
		return 2112
	}
	return 0
}

func rasDialParamsLegacySizeForPointerSize(pointerSize int) int {
	if pointerSize == 8 {
		return 2112 // through dwIfIndex
	}
	if pointerSize == 4 {
		return 2108
	}
	return 0
}

func rasDialParamsSize() int {
	return rasDialParamsSizeForPointerSize(rasPointerSize())
}

func rasDialParamsLegacySize() int {
	return rasDialParamsLegacySizeForPointerSize(rasPointerSize())
}

// makeRASDialParamsWithSize builds the fixed RASDIALPARAMSW string prefix.
// The pointer-sized tail is deliberately zeroed. The four valid sizes cover
// x86/x64 and the pre-szEncPassword version.
func makeRASDialParamsWithSize(entry *PreparedIKE, size int) ([]byte, error) {
	if entry == nil {
		return nil, fmt.Errorf("missing IKEv2 dial parameters")
	}
	valid := false
	for _, pointerSize := range []int{4, 8} {
		if size == rasDialParamsSizeForPointerSize(pointerSize) ||
			size == rasDialParamsLegacySizeForPointerSize(pointerSize) {
			valid = true
			break
		}
	}
	if !valid {
		return nil, fmt.Errorf("unsupported RASDIALPARAMSW size %d", size)
	}
	buffer := make([]byte, size)
	if err := putRAS32(buffer, 0, uint32(size)); err != nil {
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
		{1034, 257, entry.Username},
		{1548, 257, entry.Password},
		{2062, 16, ""},
	}
	if entry.AuthType != "psk" {
		return nil, fmt.Errorf("Windows RAS IKEv2 currently supports PSK only; refusing to dial %q", entry.AuthType)
	}
	// The PSK is stored only through RASCM_PreSharedKey. Never put it in the
	// ordinary dial-parameter username/password fields.
	fields[3].value = ""
	fields[4].value = ""
	for _, field := range fields {
		if err := putRASWide(buffer, field.offset, field.capacity, field.value); err != nil {
			return nil, err
		}
	}
	return buffer, nil
}

func makeRASDialParams(entry *PreparedIKE) ([]byte, error) {
	return makeRASDialParamsWithSize(entry, rasDialParamsSize())
}

func readRASPointer(buffer []byte, offset, pointerSize int) (uintptr, error) {
	if offset < 0 || offset > len(buffer) || (pointerSize != 4 && pointerSize != 8) {
		return 0, fmt.Errorf("invalid RAS pointer bounds")
	}
	if len(buffer)-offset < pointerSize {
		return 0, fmt.Errorf("RAS pointer is out of bounds")
	}
	if pointerSize == 8 {
		return uintptr(binary.LittleEndian.Uint64(buffer[offset:])), nil
	}
	return uintptr(binary.LittleEndian.Uint32(buffer[offset:])), nil
}

type rasConnectionInfo struct {
	Handle uintptr
	Name   string
	LUID   uint64
}

type rasConnLayout struct {
	pointerSize  int
	handleOffset int
	nameOffset   int
	luidOffset   int
	size         int
	legacySize   int
}

func rasConnectionLayoutForPointerSize(pointerSize int) rasConnLayout {
	if pointerSize == 8 {
		return rasConnLayout{
			pointerSize: 8, handleOffset: 4, nameOffset: 12,
			luidOffset: 1364, size: 1388, legacySize: 1372,
		}
	}
	if pointerSize == 4 {
		return rasConnLayout{
			pointerSize: 4, handleOffset: 4, nameOffset: 8,
			luidOffset: 1360, size: 1384, legacySize: 1368,
		}
	}
	return rasConnLayout{}
}

func rasConnectionLayout() rasConnLayout {
	return rasConnectionLayoutForPointerSize(rasPointerSize())
}

// parseRASConnections parses an array whose stride is the RASCONNW version
// selected by the enumeration call. Only the first dwSize is an input field;
// each returned entry still carries its own version/size value.
func parseRASConnections(buffer []byte, count uint32, entrySize int, layout rasConnLayout) ([]rasConnectionInfo, error) {
	if layout.pointerSize != 4 && layout.pointerSize != 8 {
		return nil, fmt.Errorf("invalid RAS connection pointer size")
	}
	if entrySize < layout.luidOffset+8 || entrySize <= 0 {
		return nil, fmt.Errorf("invalid RAS connection entry size %d", entrySize)
	}
	if uint64(count) > uint64(len(buffer)/entrySize) {
		return nil, fmt.Errorf("invalid RAS connection count %d", count)
	}
	result := make([]rasConnectionInfo, 0, int(count))
	offset := 0
	for index := uint32(0); index < count; index++ {
		if offset > len(buffer) || entrySize > len(buffer)-offset {
			return nil, fmt.Errorf("truncated RAS connection entry")
		}
		entry := buffer[offset : offset+entrySize]
		declaredSize := binary.LittleEndian.Uint32(entry)
		if declaredSize != 0 && int(declaredSize) < layout.luidOffset+8 {
			return nil, fmt.Errorf("invalid RAS connection dwSize %d", declaredSize)
		}
		handle, err := readRASPointer(entry, layout.handleOffset, layout.pointerSize)
		if err != nil {
			return nil, err
		}
		name, err := readRASWide(entry, layout.nameOffset, 257)
		if err != nil {
			return nil, err
		}
		luid := binary.LittleEndian.Uint64(entry[layout.luidOffset:])
		result = append(result, rasConnectionInfo{Handle: handle, Name: name, LUID: luid})
		offset += entrySize
	}
	return result, nil
}

func rasDeviceInfoSize() int {
	return int(unsafe.Sizeof(rasDeviceInfoW{}))
}

// parseRASDevices is separate from the DLL call so string bounds and IKEv2
// device selection can be tested with a synthetic Windows layout.
func parseRASDevices(buffer []byte, count uint32) ([]rasDeviceInfoW, error) {
	entrySize := rasDeviceInfoSize()
	if entrySize <= 0 || uint64(count) > uint64(len(buffer)/entrySize) {
		return nil, fmt.Errorf("invalid RAS device enumeration buffer")
	}
	result := make([]rasDeviceInfoW, 0, int(count))
	for index := uint32(0); index < count; index++ {
		offset := int(index) * entrySize
		entry := buffer[offset : offset+entrySize]
		deviceType, err := readRASWide(entry, 4, 17)
		if err != nil {
			return nil, err
		}
		name, err := readRASWide(entry, 38, 129)
		if err != nil {
			return nil, err
		}
		var device rasDeviceInfoW
		device.DwSize = uint32(entrySize)
		if err := writeRASWide(device.SzDeviceType[:], deviceType); err != nil {
			return nil, err
		}
		if err := writeRASWide(device.SzDeviceName[:], name); err != nil {
			return nil, err
		}
		result = append(result, device)
	}
	return result, nil
}

func readRASWideFromDevice(value []uint16) (string, error) {
	if len(value) == 0 {
		return "", fmt.Errorf("empty RAS device field")
	}
	end := len(value)
	for i, char := range value {
		if char == 0 {
			end = i
			break
		}
	}
	return string(utf16.Decode(value[:end])), nil
}
