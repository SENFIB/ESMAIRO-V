//go:build windows

package main

import (
	"errors"
	"fmt"
	"net/netip"
	"os/exec"
	"strconv"
	"strings"
	"sync"
	"time"

	"esmairo.local/wghelper/winipcfg"
	"golang.org/x/sys/windows"
)

const ikev2ConnectTimeout = 120 * time.Second

// ikev2Engine owns one RAS phone-book entry and its asynchronous dial. RAS is
// the data-plane owner; this process only configures and observes it.
type ikev2Engine struct {
	events func(string, map[string]any, map[string]any)

	opMu     sync.Mutex
	cleanupMu sync.Mutex
	mu       sync.Mutex

	prepared        *PreparedRequest
	entryName       string
	entryCreated    bool
	handle          uintptr
	generation      uint64
	dialActive      bool
	connected       bool
	connecting      bool
	stopping        bool
	nativeConfirmed bool
	lastError       string
	connectedAt     string
	dnsConfigured   bool
	dnsServers      []string

	stopCh      chan struct{}
	dialDone    chan error
	dialFinished chan struct{}
	monitorDone chan struct{}
}

func newIKEv2Engine(events func(string, map[string]any, map[string]any)) *ikev2Engine {
	return &ikev2Engine{events: events}
}

func (e *ikev2Engine) active() bool {
	e.mu.Lock()
	defer e.mu.Unlock()
	return e.entryCreated || e.dialActive || e.connecting || e.connected ||
		e.stopping || e.handle != 0
}

func (e *ikev2Engine) Start(request *PreparedRequest) error {
	e.opMu.Lock()
	defer e.opMu.Unlock()
	if request == nil || request.Protocol != "ikev2" || request.IKE == nil {
		return fmt.Errorf("invalid IKEv2 preparation")
	}
	if e.active() {
		return fmt.Errorf("an IKEv2 RAS connection or its cleanup is still active")
	}
	// RAS IKEv2 uses UDP/500 and this adapter does not implement certificate
	// authentication. Reject unsupported configurations before creating state.
	if request.IKE.Port != 500 {
		return fmt.Errorf("Windows RAS IKEv2 requires the standard UDP/500 endpoint; custom ports are not supported")
	}
	if request.IKE.AuthType == "certificate" {
		return fmt.Errorf("Windows RAS certificate authentication is not implemented; use EAP or PSK")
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
	e.dnsConfigured = false
	e.dnsServers = nil
	e.stopCh = make(chan struct{})
	e.dialDone = make(chan error, 1)
	e.dialFinished = make(chan struct{})
	e.monitorDone = make(chan struct{})
	stopCh := e.stopCh
	dialDone := e.dialDone
	dialFinished := e.dialFinished
	monitorDone := e.monitorDone
	e.mu.Unlock()
	e.emitState("connecting", "")

	if err := e.prepareAndDial(request, generation, dialDone, dialFinished); err != nil {
		return e.startFailed(err)
	}
	go e.monitor(generation, stopCh, dialDone, monitorDone)
	return nil
}

func (e *ikev2Engine) prepareAndDial(request *PreparedRequest, generation uint64,
	dialDone chan<- error, dialFinished chan<- struct{}) error {
	prepared := request.IKE
	if err := validateRASEntryName(prepared.EntryName); err != nil {
		return err
	}
	exists, err := rasEntryExists(prepared.EntryName)
	if err != nil {
		return err
	}
	if exists {
		return fmt.Errorf("RAS phone-book entry %q already exists; refusing to overwrite it", prepared.EntryName)
	}
	buffer, entry, err := newRASEntryBuffer()
	if err != nil {
		return err
	}
	deviceName, err := rasIKEv2DeviceName()
	if err != nil {
		return fmt.Errorf("finding the Windows IKEv2 RAS device: %w", err)
	}
	if err := configureRASEntry(entry, request, deviceName); err != nil {
		return err
	}
	if err := setRASEntryProperties(prepared.EntryName, buffer, entry); err != nil {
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
		if e.generation == generation {
			if current && handle != 0 {
				e.handle = handle
			}
			e.dialActive = false
		}
		e.mu.Unlock()
		if !current && handle != 0 {
			// Stop won the race before RasDialW returned its handle. Do not
			// leave that late connection alive after its entry is removed.
			if err := hangUpRAS(handle); err != nil && dialErr == nil {
				dialErr = fmt.Errorf("hanging up late RAS dial: %w", err)
			}
		}
		dialDone <- dialErr
		close(dialFinished)
	}()
	return nil
}

func (e *ikev2Engine) current(generation uint64) bool {
	e.mu.Lock()
	defer e.mu.Unlock()
	return e.generation == generation && !e.stopping
}

func (e *ikev2Engine) monitor(generation uint64, stopCh <-chan struct{},
	dialDone <-chan error, monitorDone chan<- struct{}) {
	defer close(monitorDone)
	ticker := time.NewTicker(250 * time.Millisecond)
	defer ticker.Stop()
	deadline := time.Now().Add(ikev2ConnectTimeout)
	var dialErr error
	dialFinished := false
	var lastEnumerationErr error
	for {
		select {
		case <-stopCh:
			return
		case err := <-dialDone:
			dialErr = err
			dialFinished = true
			if err != nil && !rasErrorIs(err, rasErrorPending) &&
				!rasErrorIs(err, rasErrorAsyncRequestPending) && e.current(generation) {
				e.fail("IKEv2 RAS dial failed: " + err.Error())
				return
			}
		case <-ticker.C:
			if !e.current(generation) {
				return
			}
			e.mu.Lock()
			entryName := e.entryName
			handle := e.handle
			connected := e.connected
			e.mu.Unlock()
			if handle == 0 {
				connection, err := findRASConnection(entryName)
				if err == nil {
					handle = connection.Handle
					e.mu.Lock()
					if e.generation == generation && !e.stopping {
						e.handle = handle
					}
					e.mu.Unlock()
				} else if !errors.Is(err, errRASConnectionNotFound) {
					lastEnumerationErr = err
				} else {
					lastEnumerationErr = nil
				}
			}
			if handle != 0 {
				status, err := getRASStatus(handle)
				if err != nil {
					// A port can be between states while RAS is dialing. Other
					// status failures are actionable and must not be discarded.
					if rasErrorIs(err, rasErrorInvalidPortHandle) {
						e.mu.Lock()
						if e.handle == handle {
							e.handle = 0
						}
						e.mu.Unlock()
						handle = 0
					} else if !rasErrorIs(err, rasErrorPortNotConnected) {
						e.fail("RAS connection status failed: " + err.Error())
						return
					}
				} else if status.RasConnState == rasCSConnected && status.DwError == 0 {
					if !connected {
						connection, findErr := findRASConnection(entryName)
						if findErr != nil {
							e.fail("RAS reported a connected tunnel but its interface could not be identified: " + findErr.Error())
							return
						}
						if err := e.configureRASInterface(connection, e.prepared, generation); err != nil {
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
			} else if dialFinished && dialErr == nil && lastEnumerationErr != nil {
				e.fail("RAS dial completed but connection enumeration failed: " + lastEnumerationErr.Error())
				return
			}
			if time.Now().After(deadline) && !connected {
				message := "IKEv2 negotiation timed out before RAS confirmed a tunnel"
				if lastEnumerationErr != nil {
					message += "; last enumeration error: " + lastEnumerationErr.Error()
				}
				e.fail(message)
				return
			}
		}
	}
}

func (e *ikev2Engine) configureRASInterface(connection rasConnectionInfo,
	request *PreparedRequest, generation uint64) error {
	if request == nil {
		return fmt.Errorf("missing prepared request")
	}
	index, err := interfaceIndexFromLUID(connection.LUID)
	if err != nil || index == 0 {
		return fmt.Errorf("invalid RAS interface index: %w", err)
	}
	luid := winipcfg.LUID(connection.LUID)
	appliedDNS := make([]string, 0, len(request.DNS))
	expectedDNS := 0
	for _, family := range []struct {
		value   winipcfg.AddressFamily
		name    string
		enable  bool
		is4     bool
	}{{windows.AF_INET, "ipv4", request.Request.Settings.IPv4, true},
		{windows.AF_INET6, "ipv6", request.Request.Settings.IPv6, false}} {
		if !family.enable {
			continue
		}
		ipInterface, err := luid.IPInterface(family.value)
		if err != nil {
			return fmt.Errorf("reading %s RAS interface settings: %w", family.name, err)
		}
		ipInterface.NLMTU = uint32(request.MTU)
		if err := ipInterface.Set(); err != nil {
			return fmt.Errorf("setting %s RAS MTU to %d: %w", family.name, request.MTU, err)
		}
		var dns []netip.Addr
		for _, server := range request.DNS {
			if server.Is4() == family.is4 {
				dns = append(dns, server)
				expectedDNS++
			}
		}
		if len(dns) != 0 {
			// RAS may provide DNS itself. Only override a family when the user
			// explicitly supplied numeric servers for that family.
			if err := luid.SetDNS(family.value, dns, nil); err != nil {
				return fmt.Errorf("setting %s DNS on the RAS interface: %w", family.name, err)
			}
			for _, server := range dns {
				appliedDNS = append(appliedDNS, server.String())
			}
		}
	}
	if request.Request.Mode == "split" {
		for _, route := range request.Routes {
			family := "ipv6"
			if route.Addr().Is4() {
				family = "ipv4"
			}
			if (family == "ipv4" && !request.Request.Settings.IPv4) ||
				(family == "ipv6" && !request.Request.Settings.IPv6) {
				continue
			}
			if err := runNetsh("interface", family, "add", "route",
				"prefix="+route.String(), "interface="+strconv.FormatUint(uint64(index), 10),
				"store=active"); err != nil {
				return err
			}
		}
	}
	e.mu.Lock()
	if e.generation == generation && !e.stopping {
		e.dnsConfigured = expectedDNS != 0 && len(appliedDNS) == expectedDNS
		e.dnsServers = appliedDNS
	}
	e.mu.Unlock()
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
	cleanupErr := e.cleanupRAS()
	message := cause.Error()
	if cleanupErr != nil {
		message += "; RAS cleanup failed: " + cleanupErr.Error()
	}
	e.mu.Lock()
	e.connecting = false
	e.connected = false
	e.nativeConfirmed = false
	e.lastError = message
	if cleanupErr != nil {
		e.stopping = true
	} else {
		e.stopping = false
	}
	e.mu.Unlock()
	e.emitState("error", message)
	if cleanupErr != nil {
		return errors.Join(cause, cleanupErr)
	}
	return cause
}

func (e *ikev2Engine) fail(message string) {
	e.mu.Lock()
	if e.lastError != "" {
		e.mu.Unlock()
		return
	}
	e.lastError = message
	e.mu.Unlock()
	e.requestStop()
	cleanupErr := e.cleanupRAS()
	if cleanupErr != nil {
		message += "; RAS cleanup failed: " + cleanupErr.Error()
		e.mu.Lock()
		e.lastError = message
		e.mu.Unlock()
	}
	e.mu.Lock()
	e.connected = false
	e.connecting = false
	e.nativeConfirmed = false
	e.mu.Unlock()
	e.emitState("error", message)
}

func (e *ikev2Engine) requestStop() {
	e.mu.Lock()
	if !e.stopping {
		e.stopping = true
		if e.stopCh != nil {
			close(e.stopCh)
		}
	}
	e.mu.Unlock()
}

// cleanupRAS makes a best effort at every operation and returns all failures.
// A phone-book entry is marked deleted only after RasDeleteEntryW succeeds.
func (e *ikev2Engine) cleanupRAS() error {
	e.cleanupMu.Lock()
	defer e.cleanupMu.Unlock()
	e.mu.Lock()
	handle := e.handle
	entryName := e.entryName
	entryCreated := e.entryCreated
	dialActive := e.dialActive
	dialFinished := e.dialFinished
	e.mu.Unlock()
	var errs []error
	if handle == 0 && entryCreated {
		connection, err := findRASConnection(entryName)
		if err == nil {
			handle = connection.Handle
		} else if !errors.Is(err, errRASConnectionNotFound) {
			errs = append(errs, fmt.Errorf("finding RAS connection for cleanup: %w", err))
		}
	}
	hangupOK := handle == 0
	if handle != 0 {
		if err := hangUpRAS(handle); err != nil {
			if rasErrorIs(err, rasErrorInvalidPortHandle) || rasErrorIs(err, rasErrorPortNotConnected) {
				hangupOK = true
			} else {
				errs = append(errs, err)
			}
		} else {
			hangupOK = true
		}
	}
	if dialActive && dialFinished != nil {
		select {
		case <-dialFinished:
		case <-time.After(2 * time.Second):
			errs = append(errs, fmt.Errorf("RAS dial did not finish after hang-up"))
		}
	}
	if entryCreated {
		if err := clearRASCredentials(entryName); err != nil &&
			!rasErrorIs(err, rasErrorCannotFindPhonebook) {
			errs = append(errs, fmt.Errorf("clearing RAS credentials: %w", err))
		}
		if err := deleteRASEntry(entryName); err != nil {
			errs = append(errs, err)
		} else {
			e.mu.Lock()
			if e.entryName == entryName {
				e.entryCreated = false
				if hangupOK && e.handle == handle {
					e.handle = 0
				}
			}
			e.mu.Unlock()
		}
	}
	return joinRASErrors(errs...)
}

func (e *ikev2Engine) Stop() map[string]any {
	e.opMu.Lock()
	defer e.opMu.Unlock()
	e.mu.Lock()
	hasResources := e.entryCreated || e.dialActive || e.handle != 0 || e.connecting || e.connected || e.stopping
	monitorDone := e.monitorDone
	e.mu.Unlock()
	if !hasResources {
		e.emitState("disconnected", "")
		return e.Status()
	}
	e.requestStop()
	if monitorDone != nil {
		select {
		case <-monitorDone:
		case <-time.After(2 * time.Second):
		}
	}
	cleanupErr := e.cleanupRAS()
	e.mu.Lock()
	e.connected = false
	e.connecting = false
	e.nativeConfirmed = false
	e.connectedAt = ""
	if cleanupErr != nil {
		e.lastError = "RAS cleanup failed: " + cleanupErr.Error()
		e.stopping = true
	} else {
		e.stopping = false
		e.lastError = ""
	}
	e.mu.Unlock()
	if cleanupErr != nil {
		e.mu.Lock()
		message := e.lastError
		e.mu.Unlock()
		e.emitState("error", message)
		return e.Status()
	}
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
	if e.lastError != "" {
		status["status"] = "error"
		status["errorMessage"] = e.lastError
	} else if e.connected && e.nativeConfirmed {
		if e.dnsConfigured {
			status["status"] = "configured"
			status["note"] = "Custom DNS was accepted by the RAS interface; live resolver verification is not performed"
		} else {
			status["status"] = "ras-managed"
			status["note"] = "RAS manages server-provided DNS; no custom DNS override was confirmed"
		}
	} else if e.connecting {
		status["status"] = "connecting"
	}
	if e.prepared != nil {
		status["servers"] = append([]string(nil), e.dnsServers...)
		status["requestedServers"] = addrStrings(e.prepared.DNS)
		status["routes"] = prefixStrings(e.prepared.Routes)
	}
	return status
}

func (e *ikev2Engine) NetworkChanged() (map[string]any, error) {
	// Windows RAS/MOBIKE owns IKEv2 mobility. Re-read the native status rather
	// than inventing a reconnect or a successful connection event.
	return e.Status(), nil
}
