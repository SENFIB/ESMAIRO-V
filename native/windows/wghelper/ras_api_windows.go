//go:build windows

package main

import (
	"encoding/binary"
	"fmt"
	"runtime"
	"strings"
	"unsafe"

	"golang.org/x/sys/windows"
)

var (
	rasapi32 = windows.NewLazySystemDLL("rasapi32.dll")
	iphlpapi = windows.NewLazySystemDLL("iphlpapi.dll")

	procRasSetEntryPropertiesW  = rasapi32.NewProc("RasSetEntryPropertiesW")
	procRasGetEntryPropertiesW  = rasapi32.NewProc("RasGetEntryPropertiesW")
	procRasValidateEntryNameW   = rasapi32.NewProc("RasValidateEntryNameW")
	procRasDeleteEntryW         = rasapi32.NewProc("RasDeleteEntryW")
	procRasSetCredentialsW      = rasapi32.NewProc("RasSetCredentialsW")
	procRasDialW                = rasapi32.NewProc("RasDialW")
	procRasHangUpW              = rasapi32.NewProc("RasHangUpW")
	procRasGetConnectStatusW    = rasapi32.NewProc("RasGetConnectStatusW")
	procRasEnumConnectionsW     = rasapi32.NewProc("RasEnumConnectionsW")
	procRasEnumDevicesW         = rasapi32.NewProc("RasEnumDevicesW")
	procConvertLUIDToIndex      = iphlpapi.NewProc("ConvertInterfaceLuidToIndex")
)

func rasGetEntryProperties(entryName string, buffer []byte, size *uint32) uintptr {
	name, namePointer := rasWide(entryName)
	var bufferPointer uintptr
	if len(buffer) != 0 {
		bufferPointer = uintptr(unsafe.Pointer(&buffer[0]))
	}
	code, _, _ := procRasGetEntryPropertiesW.Call(0, namePointer, bufferPointer,
		uintptr(unsafe.Pointer(size)), 0, 0)
	runtime.KeepAlive(name)
	runtime.KeepAlive(buffer)
	return code
}

// newRASEntryBuffer asks RAS for a default entry using an empty entry name.
// This is the documented way to obtain defaults for a new phone-book entry.
func newRASEntryBuffer() ([]byte, *rasEntryW, error) {
	structSize := uint32(unsafe.Sizeof(rasEntryW{}))
	size := uint32(0)
	code := rasGetEntryProperties("", nil, &size)
	if code != rasErrorSuccess && code != rasErrorBufferTooSmall {
		return nil, nil, rasCallError("querying default RASENTRYW size", code)
	}
	if size < structSize || size > 1<<20 {
		return nil, nil, fmt.Errorf("installed RASENTRYW layout is unsupported or too large: %d", size)
	}
	buffer := make([]byte, int(size))
	for attempt := 0; attempt < 4; attempt++ {
		entry := (*rasEntryW)(unsafe.Pointer(&buffer[0]))
		entry.DwSize = structSize
		entry.DwAlternateOffset = 0
		bufferSize := uint32(len(buffer))
		code = rasGetEntryProperties("", buffer, &bufferSize)
		if code == rasErrorBufferTooSmall {
			if bufferSize <= uint32(len(buffer)) {
				bufferSize = uint32(len(buffer)) * 2
			}
			if bufferSize > 1<<20 {
				return nil, nil, fmt.Errorf("RASENTRYW buffer is unreasonably large: %d", bufferSize)
			}
			buffer = make([]byte, int(bufferSize))
			continue
		}
		if err := rasCallError("reading default RASENTRYW", code); err != nil {
			return nil, nil, err
		}
		// This adapter intentionally targets the 0x601 layout above. Do not
		// silently pass a newer, unknown tail to RasSetEntryPropertiesW.
		entry.DwSize = structSize
		entry.DwAlternateOffset = 0
		return buffer, entry, nil
	}
	return nil, nil, fmt.Errorf("RASENTRYW buffer did not stabilize")
}

func rasEntryExists(entryName string) (bool, error) {
	size := uint32(0)
	code := rasGetEntryProperties(entryName, nil, &size)
	switch code {
	case rasErrorSuccess, rasErrorBufferTooSmall:
		return true, nil
	case rasErrorCannotFindPhonebook:
		return false, nil
	default:
		return false, rasCallError("checking RAS phone-book entry", code)
	}
}

func validateRASEntryName(entryName string) error {
	name, namePointer := rasWide(entryName)
	code, _, _ := procRasValidateEntryNameW.Call(0, 0, namePointer)
	runtime.KeepAlive(name)
	return rasCallError("validating RAS entry name", code)
}

func setRASEntryProperties(entryName string, buffer []byte, entry *rasEntryW) error {
	if entry == nil || len(buffer) == 0 {
		return fmt.Errorf("missing RASENTRYW buffer")
	}
	if entry.DwSize != uint32(unsafe.Sizeof(rasEntryW{})) {
		return fmt.Errorf("unsupported RASENTRYW version size %d", entry.DwSize)
	}
	if len(buffer) < int(entry.DwSize) {
		return fmt.Errorf("RASENTRYW buffer is shorter than dwSize")
	}
	if err := validateRASEntryRequiredFields(entry); err != nil {
		return err
	}
	name, namePointer := rasWide(entryName)
	code, _, _ := procRasSetEntryPropertiesW.Call(0, namePointer,
		uintptr(unsafe.Pointer(entry)), uintptr(len(buffer)), 0, 0)
	runtime.KeepAlive(name)
	runtime.KeepAlive(buffer)
	return rasCallError("RasSetEntryPropertiesW", code)
}

func setRASCredentialsMask(entryName string, credentials *rasCredentialsW, clear bool) error {
	name, namePointer := rasWide(entryName)
	clearValue := uintptr(0)
	if clear {
		clearValue = 1
	}
	code, _, _ := procRasSetCredentialsW.Call(0, namePointer,
		uintptr(unsafe.Pointer(credentials)), clearValue)
	runtime.KeepAlive(name)
	runtime.KeepAlive(credentials)
	return rasCallError("setting RAS credentials", code)
}

func setRASCredentials(entry *PreparedIKE) error {
	if entry == nil {
		return fmt.Errorf("missing IKEv2 credentials")
	}
	credentials := rasCredentialsW{DwSize: uint32(unsafe.Sizeof(rasCredentialsW{}))}
	if entry.AuthType == "psk" {
		// RASCM_PreSharedKey is exclusive; it cannot be ORed with the ordinary
		// username/password/domain mask.
		credentials.DwMask = rasCMPreSharedKey
		if err := writeRASWide(credentials.SzPassword[:], entry.PSK); err != nil {
			return err
		}
	} else if entry.AuthType != "certificate" {
		credentials.DwMask = rasCMUserName | rasCMPassword
		if err := writeRASWide(credentials.SzUserName[:], entry.Username); err != nil {
			return err
		}
		if err := writeRASWide(credentials.SzPassword[:], entry.Password); err != nil {
			return err
		}
	} else {
		return fmt.Errorf("certificate credentials are not supported by this RAS adapter")
	}
	return setRASCredentialsMask(entry.EntryName, &credentials, false)
}

func clearRASCredentials(entryName string) error {
	var firstErr error
	// Clear ordinary credentials and the PSK separately because the PSK mask is
	// deliberately exclusive.
	for _, mask := range []uint32{rasCMUserName | rasCMPassword | rasCMDomain, rasCMPreSharedKey} {
		credentials := rasCredentialsW{
			DwSize: uint32(unsafe.Sizeof(rasCredentialsW{})),
			DwMask: mask,
		}
		if err := setRASCredentialsMask(entryName, &credentials, true); err != nil && firstErr == nil {
			firstErr = err
		}
	}
	return firstErr
}

func dialRAS(entry *PreparedIKE) (uintptr, error) {
	sizes := []int{rasDialParamsSize()}
	if rasDialParamsLegacySize() != rasDialParamsSize() {
		sizes = append(sizes, rasDialParamsLegacySize())
	}
	var lastErr error
	for index, size := range sizes {
		params, err := makeRASDialParamsWithSize(entry, size)
		if err != nil {
			return 0, err
		}
		var handle uintptr
		// A NULL notifier makes RasDialW synchronous. The caller runs it in a
		// goroutine so Stop can initiate cleanup while negotiation is pending.
		code, _, _ := procRasDialW.Call(0, 0, uintptr(unsafe.Pointer(&params[0])),
			0, 0, uintptr(unsafe.Pointer(&handle)))
		runtime.KeepAlive(params)
		if code == rasErrorInvalidSize && index+1 < len(sizes) {
			if handle != 0 {
				_ = hangUpRAS(handle)
				handle = 0
			}
			lastErr = rasCallError("RasDialW structure version", code)
			continue
		}
		if code != rasErrorSuccess {
			// The engine retains a non-NULL handle and hangs it up during
			// cleanup, including when RasDial returns an error.
			return handle, rasCallError("RasDialW", code)
		}
		if handle == 0 {
			return 0, fmt.Errorf("RasDialW succeeded without returning a connection handle")
		}
		return handle, nil
	}
	return 0, lastErr
}

func getRASStatus(handle uintptr) (rasConnStatusW, error) {
	status := rasConnStatusW{}
	status.DwSize = rasConnStatusModernSize
	code, _, _ := procRasGetConnectStatusW.Call(handle, uintptr(unsafe.Pointer(&status)))
	if code == rasErrorInvalidSize {
		// RASCONNSTATUSW grew endpoint/substate fields after the 564-byte
		// prefix. Retry with the older version instead of hiding the error.
		status = rasConnStatusW{}
		status.DwSize = rasConnStatusPrefixSize
		code, _, _ = procRasGetConnectStatusW.Call(handle, uintptr(unsafe.Pointer(&status)))
	}
	if err := rasCallError("RasGetConnectStatusW", code); err != nil {
		return status, err
	}
	runtime.KeepAlive(&status)
	return status, nil
}

func enumRASConnections() ([]rasConnectionInfo, error) {
	layout := rasConnectionLayout()
	connectionSize := layout.size
	size := uint32(0)
	var count uint32
	code, _, _ := procRasEnumConnectionsW.Call(0, uintptr(unsafe.Pointer(&size)), uintptr(unsafe.Pointer(&count)))
	if code != rasErrorSuccess && code != rasErrorBufferTooSmall {
		return nil, rasCallError("querying RAS connection buffer size", code)
	}
	if size == 0 {
		return []rasConnectionInfo{}, nil
	}
	if size > 16<<20 {
		return nil, fmt.Errorf("RAS connection buffer is unreasonably large: %d", size)
	}
	for attempt := 0; attempt < 6; attempt++ {
		buffer := make([]byte, int(size))
		// RasEnumConnectionsW reads the version from the first element only.
		binary.LittleEndian.PutUint32(buffer, uint32(connectionSize))
		bufferSize := uint32(len(buffer))
		count = 0
		code, _, _ = procRasEnumConnectionsW.Call(
			uintptr(unsafe.Pointer(&buffer[0])), uintptr(unsafe.Pointer(&bufferSize)),
			uintptr(unsafe.Pointer(&count)))
		if code == rasErrorBufferTooSmall {
			if bufferSize <= uint32(len(buffer)) {
				bufferSize = uint32(len(buffer)) * 2
			}
			if bufferSize > 16<<20 {
				return nil, fmt.Errorf("RAS connection buffer is unreasonably large: %d", bufferSize)
			}
			size = bufferSize
			continue
		}
		if code == rasErrorInvalidSize && connectionSize == layout.size {
			connectionSize = layout.legacySize
			continue
		}
		if err := rasCallError("RasEnumConnectionsW", code); err != nil {
			return nil, err
		}
		return parseRASConnections(buffer, count, connectionSize, layout)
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
	return rasConnectionInfo{}, fmt.Errorf("%w: %s", errRASConnectionNotFound, entryName)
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
	if code == rasErrorCannotFindPhonebook {
		return nil
	}
	return rasCallError("RasDeleteEntryW", code)
}

func rasIKEv2DeviceName() (string, error) {
	size := uint32(0)
	var count uint32
	code, _, _ := procRasEnumDevicesW.Call(0, uintptr(unsafe.Pointer(&size)), uintptr(unsafe.Pointer(&count)))
	if code != rasErrorSuccess && code != rasErrorBufferTooSmall {
		return "", rasCallError("querying RAS device buffer size", code)
	}
	if size == 0 {
		return "", fmt.Errorf("Windows RAS reported no VPN devices")
	}
	if size > 1<<20 {
		return "", fmt.Errorf("RAS device buffer is unreasonably large: %d", size)
	}
	for attempt := 0; attempt < 4; attempt++ {
		buffer := make([]byte, int(size))
		// RasEnumDevicesW likewise reads only the first element's dwSize.
		binary.LittleEndian.PutUint32(buffer, uint32(rasDeviceInfoSize()))
		bufferSize := uint32(len(buffer))
		count = 0
		code, _, _ = procRasEnumDevicesW.Call(uintptr(unsafe.Pointer(&buffer[0])),
			uintptr(unsafe.Pointer(&bufferSize)), uintptr(unsafe.Pointer(&count)))
		if code == rasErrorBufferTooSmall {
			if bufferSize <= uint32(len(buffer)) {
				bufferSize = uint32(len(buffer)) * 2
			}
			if bufferSize > 1<<20 {
				return "", fmt.Errorf("RAS device buffer is unreasonably large: %d", bufferSize)
			}
			size = bufferSize
			continue
		}
		if err := rasCallError("RasEnumDevicesW", code); err != nil {
			return "", err
		}
		devices, err := parseRASDevices(buffer, count)
		if err != nil {
			return "", err
		}
		for _, device := range devices {
			deviceType, _ := readRASWideFromDevice(device.SzDeviceType[:])
			name, _ := readRASWideFromDevice(device.SzDeviceName[:])
			if strings.EqualFold(strings.TrimSpace(deviceType), "vpn") &&
				strings.Contains(strings.ToLower(name), "ikev2") {
				return name, nil
			}
		}
		return "", fmt.Errorf("Windows RAS does not expose an IKEv2 VPN device")
	}
	return "", fmt.Errorf("RAS device enumeration buffer did not stabilize")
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
	if index == 0 {
		return 0, fmt.Errorf("ConvertInterfaceLuidToIndex returned interface index zero")
	}
	return index, nil
}
