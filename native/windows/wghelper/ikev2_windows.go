//go:build windows

package main

import (
	"fmt"
	"net/netip"
	"os/exec"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"time"
	"unsafe"
)

const ikev2ConnectTimeout = 120 * time.Second

// ikev2Engine owns one RAS phone-book entry and its asynchronous dial. RAS is
// the data-plane owner; this process only configures and observes it.
type ikev2Engine struct {
	events func(string, map[string]any, map[string]any)

	opMu sync.Mutex
	mu   sync.Mutex

	prepared       *PreparedRequest
	entryName      string
	entryCreated   bool
	handle         uintptr
	generation     uint64
	dialActive     bool
	connected      bool
	connecting     bool
	stopping       bool
	nativeConfirmed bool
	lastError      string
	connectedAt    string

	stopCh     chan struct{}
	dialDone   chan error
	monitorDone chan struct{}
}

func newIKEv2Engine(events func(string, map[string]any, map[string]any)) *ikev2Engine {
	return &ikev2Engine{events: events}
}

func (e *ikev2Engine) active() bool {
	e.mu.Lock()
	defer e.mu.Unlock()
	return e.dialActive || e.connecting || e.connected || e.stopping || e.handle != 0
}

func (e *ikev2Engine) Start(request *PreparedRequest) error {
	e.opMu.Lock()
	defer e.opMu.Unlock()
	if request == nil || request.Protocol != "ikev2" || request.IKE == nil {
		return fmt.Errorf("invalid IKEv2 preparation")
	}
	if e.active() {
		return fmt.Errorf("an IKEv2 RAS connection is still active")
	}

	e.mu.Lock()
	e.generation++
	generation := e.generation
	e.prepared = request
	e.entryName = request.IKE.EntryName
	e.entryCreated = false
	e.handle = 0
	e.dialActive = false
	e.connected = false
	e.connecting = true
	e.stopping = false
	e.nativeConfirmed = false
	e.lastError = ""
	e.connectedAt = ""
	e.stopCh = make(chan struct{})
	e.dialDone = make(chan error, 1)
	e.monitorDone = make(chan struct{})
	e.mu.Unlock()
	e.emitState("connecting", "")

	if request.IKE.Port != 500 {
		return e.startFailed(fmt.Errorf("Windows RAS IKEv2 requires the standard UDP/500 endpoint; custom ports are not supported"))
	}
	if request.IKE.AuthType == "certificate" {
		return e.startFailed(fmt.Errorf("Windows RAS certificate authentication is not implemented; use EAP or PSK"))
	}
	if err := e.prepareAndDial(request, generation); err != nil {
		return e.startFailed(err)
	}
	return nil
}

func (e *ikev2Engine) prepareAndDial(request *PreparedRequest, generation uint64) error {
	buffer, entry, err := newRASEntryBuffer()
	if err != nil {
		return err
	}
	prepared := request.IKE
	entry.DwfOptions = rasEORequireDataEncryption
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
	if prepared.AuthType == "psk" {
		entry.DwfOptions2 |= rasEO2UsePreSharedKeyForIkev2Initiator
	} else {
		entry.DwfOptions |= rasEORequireEAP
	}
	entry.DwType = rasETVPN
	entry.DwEncryptionType = rasEncryptionMax
	entry.DwVpnStrategy = rasVPNStrategyIKEv2
	entry.DwRedialCount = 0
	entry.DwRedialPause = 0
	if err := writeRASWide(entry.SzLocalPhoneNumber[:], prepared.Server); err != nil {
		return err
	}
	if err := writeRASWide(entry.SzDeviceType[:], "vpn"); err != nil {
		return err
	}
	if err := configureRASDNS(entry, request); err != nil {
		return err
	}

	entryName, entryNamePointer := rasWide(prepared.EntryName)
	code, _, _ := procRasSetEntryPropertiesW.Call(0, entryNamePointer,
		uintptr(unsafe.Pointer(entry)), uintptr(len(buffer)), 0, 0)
	runtime.KeepAlive(buffer)
	runtime.KeepAlive(entryName)
	if err := rasCallError("RasSetEntryPropertiesW", code); err != nil {
		return err
	}
	e.mu.Lock()
	e.entryCreated = true
	e.mu.Unlock()
	if err := setRASCredentials(prepared); err != nil {
		return err
	}

	e.mu.Lock()
	e.dialActive = true
	e.mu.Unlock()
	go func() {
		handle, dialErr := dialRAS(prepared)
		e.mu.Lock()
		current := e.generation == generation && !e.stopping
		if current && handle != 0 {
			e.handle = handle
		}
		e.dialActive = false
		e.mu.Unlock()
		if !current && handle != 0 {
			_ = hangUpRAS(handle)
		}
		e.dialDone <- dialErr
	}()
	go e.monitor(generation)
	return nil
}

func configureRASDNS(entry *rasEntryW, request *PreparedRequest) error {
	var ipv4, ipv6 []netip.Addr
	for _, server := range request.DNS {
		if server.Is4() {
			ipv4 = append(ipv4, server)
		} else if server.Is6() {
			ipv6 = append(ipv6, server)
		}
	}
	if len(ipv4) > 2 || len(ipv6) > 2 {
		return fmt.Errorf("RAS supports at most two DNS servers per IP family")
	}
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

func (e *ikev2Engine) monitor(generation uint64) {
	defer close(e.monitorDone)
	ticker := time.NewTicker(250 * time.Millisecond)
	defer ticker.Stop()
	deadline := time.Now().Add(ikev2ConnectTimeout)
	var dialErr error
	dialFinished := false
	for {
		select {
		case <-e.stopCh:
			return
		case err := <-e.dialDone:
			dialErr = err
			dialFinished = true
			if err != nil && err.Error() != "RasDialW failed with Windows error 733" {
				e.mu.Lock()
				current := e.generation == generation && !e.stopping && !e.connected
				e.mu.Unlock()
				if current {
					e.fail("IKEv2 RAS dial failed: " + err.Error())
					return
				}
			}
		case <-ticker.C:
			e.mu.Lock()
			current := e.generation == generation && !e.stopping
			entryName := e.entryName
			handle := e.handle
			connected := e.connected
			e.mu.Unlock()
			if !current {
				return
			}
			if handle == 0 {
				if connection, err := findRASConnection(entryName); err == nil {
					handle = connection.Handle
					e.mu.Lock()
					if e.generation == generation && !e.stopping {
						e.handle = handle
					}
					e.mu.Unlock()
				}
			}
			if handle != 0 {
				status, err := getRASStatus(handle)
				if err == nil {
					if status.RasConnState == rasCSConnected && status.DwError == 0 {
						if !connected {
							connection, findErr := findRASConnection(entryName)
							if findErr != nil {
								e.fail("RAS reported a connected tunnel but its interface could not be identified: " + findErr.Error())
								return
							}
							if err := e.configureInterface(connection, e.prepared); err != nil {
								e.fail("Configuring the connected IKEv2 interface failed: " + err.Error())
								return
							}
							e.mu.Lock()
							if e.generation == generation && !e.stopping {
								e.connected = true
								e.connecting = false
								e.nativeConfirmed = true
								e.connectedAt = time.Now().UTC().Format(time.RFC3339Nano)
								e.lastError = ""
							}
							e.mu.Unlock()
							e.emitState("connected", "")
						}
					} else if status.DwError != 0 && status.RasConnState != rasCSConnected {
						e.fail(fmt.Sprintf("RAS connection failed with Windows error %d", status.DwError))
						return
					} else if status.RasConnState == rasCSDisconnected && dialFinished && dialErr == nil {
						e.fail("RAS disconnected before confirming an IKEv2 tunnel")
						return
					}
				}
			}
			if time.Now().After(deadline) && !connected {
				e.fail("IKEv2 negotiation timed out before RAS confirmed a tunnel")
				return
			}
		}
	}
}

func (e *ikev2Engine) configureInterface(connection rasConnectionInfo, request *PreparedRequest) error {
	if request == nil {
		return fmt.Errorf("missing prepared request")
	}
	index, err := interfaceIndexFromLUID(connection.LUID)
	if err != nil || index == 0 {
		return fmt.Errorf("invalid RAS interface index: %w", err)
	}
	mtu := strconv.Itoa(request.MTU)
	for _, family := range []struct {
		name  string
		enable bool
	}{{"ipv4", request.Request.Settings.IPv4}, {"ipv6", request.Request.Settings.IPv6}} {
		if !family.enable {
			continue
		}
		if err := runNetsh("interface", family.name, "set", "subinterface", strconv.FormatUint(uint64(index), 10), "mtu="+mtu, "store=active"); err != nil {
			return err
		}
	}
	if request.Request.Mode == "split" {
		for _, route := range request.Routes {
			family := "ipv6"
			if route.Addr().Is4() {
				family = "ipv4"
			}
			if (family == "ipv4" && !request.Request.Settings.IPv4) || (family == "ipv6" && !request.Request.Settings.IPv6) {
				continue
			}
			if err := runNetsh("interface", family, "add", "route", "prefix="+route.String(), "interface="+strconv.FormatUint(uint64(index), 10), "store=active"); err != nil {
				return err
			}
		}
	}
	return nil
}

func runNetsh(arguments ...string) error {
	command := exec.Command("netsh", arguments...)
	output, err := command.CombinedOutput()
	if err != nil {
		message := strings.TrimSpace(string(output))
		if message == "" {
			message = err.Error()
		}
		return fmt.Errorf("netsh %s: %s", strings.Join(arguments, " "), message)
	}
	return nil
}

func (e *ikev2Engine) startFailed(cause error) error {
	e.requestStop()
	e.cleanupRAS()
	e.mu.Lock()
	e.connecting = false
	e.connected = false
	e.stopping = false
	e.lastError = cause.Error()
	e.nativeConfirmed = false
	e.mu.Unlock()
	e.emitState("error", cause.Error())
	return cause
}

func (e *ikev2Engine) fail(message string) {
	e.mu.Lock()
	if e.stopping || e.lastError != "" {
		e.mu.Unlock()
		return
	}
	e.lastError = message
	e.connected = false
	e.connecting = false
	e.nativeConfirmed = false
	e.mu.Unlock()
	e.requestStop()
	e.cleanupRAS()
	e.emitState("error", message)
}

func (e *ikev2Engine) requestStop() {
	e.mu.Lock()
	if !e.stopping {
		e.stopping = true
		close(e.stopCh)
	}
	e.mu.Unlock()
}

func (e *ikev2Engine) cleanupRAS() {
	e.mu.Lock()
	handle := e.handle
	entryName := e.entryName
	entryCreated := e.entryCreated
	e.mu.Unlock()
	if handle == 0 && entryCreated {
		if connection, err := findRASConnection(entryName); err == nil {
			handle = connection.Handle
		}
	}
	if handle != 0 {
		_ = hangUpRAS(handle)
	}
	if entryCreated {
		_ = clearRASCredentials(entryName)
		if err := deleteRASEntry(entryName); err == nil {
			e.mu.Lock()
			e.entryCreated = false
			e.handle = 0
			e.mu.Unlock()
		}
	}
}

func (e *ikev2Engine) Stop() map[string]any {
	e.opMu.Lock()
	defer e.opMu.Unlock()
	e.mu.Lock()
	hasResources := e.entryCreated || e.dialActive || e.handle != 0 || e.connecting || e.connected
	e.mu.Unlock()
	if !hasResources {
		e.emitState("disconnected", "")
		return e.Status()
	}
	e.requestStop()
	// Give RAS a short opportunity to process RasHangUpW. The dial goroutine
	// also hangs up a late handle if cancellation won the race.
	select {
	case <-e.monitorDone:
	case <-time.After(2 * time.Second):
	}
	e.cleanupRAS()
	e.mu.Lock()
	e.connected = false
	e.connecting = false
	e.stopping = false
	e.nativeConfirmed = false
	e.connectedAt = ""
	e.lastError = ""
	e.mu.Unlock()
	e.emitState("disconnected", "")
	return e.Status()
}

func (e *ikev2Engine) Close() { _ = e.Stop() }

func (e *ikev2Engine) Status() map[string]any {
	e.mu.Lock()
	defer e.mu.Unlock()
	return e.statusLocked()
}

func (e *ikev2Engine) statusLocked() map[string]any {
	status := "disconnected"
	if e.connected && e.nativeConfirmed {
		status = "connected"
	} else if e.lastError != "" {
		status = "error"
	} else if e.connecting || e.stopping {
		status = "connecting"
	}
	result := map[string]any{
		"status":          status,
		"activeProtocol":  "ikev2",
		"connectedAt":     e.connectedAt,
		"nativeConfirmed": e.nativeConfirmed,
		"killSwitchActive": false,
	}
	if e.prepared != nil {
		result["serverName"] = e.prepared.Request.Profile.Name
		result["tunnelMode"] = e.prepared.Request.Mode
		result["routes"] = prefixStrings(e.prepared.Routes)
		result["dnsServers"] = addrStrings(e.prepared.DNS)
	}
	if e.lastError != "" {
		result["errorMessage"] = e.lastError
	}
	return result
}

func (e *ikev2Engine) emitState(status, errorMessage string) {
	e.mu.Lock()
	if errorMessage != "" {
		e.lastError = errorMessage
	} else if status == "connected" || status == "disconnected" {
		e.lastError = ""
	}
	state := e.statusLocked()
	state["status"] = status
	if errorMessage != "" {
		state["errorMessage"] = errorMessage
	} else {
		delete(state, "errorMessage")
	}
	e.mu.Unlock()
	if e.events != nil {
		e.events("state", state, nil)
	}
}

func (e *ikev2Engine) DNSStatus() map[string]any {
	e.mu.Lock()
	defer e.mu.Unlock()
	status := map[string]any{"status": "idle"}
	if e.connected && e.nativeConfirmed {
		status["status"] = "ok"
	} else if e.lastError != "" {
		status["status"] = "error"
		status["errorMessage"] = e.lastError
	} else if e.connecting {
		status["status"] = "connecting"
	}
	if e.prepared != nil {
		status["servers"] = addrStrings(e.prepared.DNS)
		status["routes"] = prefixStrings(e.prepared.Routes)
		status["note"] = "RAS manages server-provided DNS; custom DNS is applied to the VPN interface"
	}
	return status
}

func (e *ikev2Engine) NetworkChanged() (map[string]any, error) {
	// Windows RAS/MOBIKE owns IKEv2 mobility. Re-read the native status rather
	// than inventing a reconnect or a successful connection event.
	return e.Status(), nil
}
