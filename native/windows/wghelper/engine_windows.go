//go:build windows

package main

import (
	"fmt"
	"net/netip"
	"strconv"
	"strings"
	"sync"
	"time"

	"esmairo.local/wghelper/firewall"
	"esmairo.local/wghelper/winipcfg"
	"golang.org/x/sys/windows"
	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun"
)

const adapterName = "ESMAIRO-V"

// vpnEngine owns the official wireguard-go device. Its TUN Read/Write methods
// are the packet transport: no synthetic packets or placeholder forwarding are
// used. The helper process is also the process whose upstream sockets are
// pinned to the pre-tunnel physical interface.
type vpnEngine struct {
	events func(string, map[string]any, map[string]any)

	opMu sync.Mutex
	mu   sync.Mutex

	protocol   string
	ike        *ikev2Engine
	wg         *device.Device
	tunDevice  tun.Device
	bind       conn.Bind
	luid       winipcfg.LUID
	prepared       *PreparedRequest
	connected      bool
	connecting     bool
	connectingSince time.Time
	stopping       bool
	lastError      string
	connectedAt    string

	firewallActive bool
	cleanupFailed  bool
	interfaceWatch *winipcfg.InterfaceChangeCallback
	routeWatch     *winipcfg.RouteChangeCallback
	networkHandling bool

	statsStop chan struct{}
	statsDone chan struct{}
}

func newPlatformEngine(events func(string, map[string]any, map[string]any)) engineAPI {
	engine := &vpnEngine{events: events}
	engine.ike = newIKEv2Engine(events)
	return engine
}

func (e *vpnEngine) Close() {
	_ = e.Stop()
}

func (e *vpnEngine) Start(request *PreparedRequest) error {
	e.opMu.Lock()
	defer e.opMu.Unlock()

	e.mu.Lock()
	if e.wg != nil || e.firewallActive || e.cleanupFailed || (e.protocol == "ikev2" && e.ike != nil && e.ike.active()) {
		e.mu.Unlock()
		return fmt.Errorf("a VPN connection or its Kill Switch cleanup is still active")
	}
	if request == nil {
		e.mu.Unlock()
		return fmt.Errorf("missing prepared request")
	}
	if request.Protocol == "ikev2" {
		e.protocol = "ikev2"
		e.mu.Unlock()
		return e.ike.Start(request)
	}
	if request.Protocol != "" && request.Protocol != "wireguard" {
		e.mu.Unlock()
		return fmt.Errorf("unsupported native protocol %q", request.Protocol)
	}
	e.protocol = "wireguard"
	e.cleanupFailed = false
	e.prepared = request
	e.connected = false
	e.connecting = true
	e.connectingSince = time.Now()
	e.stopping = false
	e.lastError = ""
	e.connectedAt = ""
	e.mu.Unlock()
	e.emitState("connecting", "")

	if err := requireElevated(); err != nil {
		return e.startFailed(request, err)
	}

	tunDevice, err := tun.CreateTUN(adapterName, request.MTU)
	if err != nil {
		return e.startFailed(request, fmt.Errorf("creating Wintun adapter (Administrator and wintun.dll required): %w", err))
	}
	luidDevice, ok := tunDevice.(interface{ LUID() uint64 })
	if !ok {
		_ = tunDevice.Close()
		return e.startFailed(request, fmt.Errorf("Wintun adapter did not provide a LUID"))
	}
	luid := winipcfg.LUID(luidDevice.LUID())
	bind := conn.NewDefaultBind()
	logger := device.NewLogger(device.LogLevelError, "[esmairo-wireguard] ")
	wgDevice := device.NewDevice(tunDevice, bind, logger)

	e.mu.Lock()
	e.tunDevice = tunDevice
	e.bind = bind
	e.wg = wgDevice
	e.luid = luid
	e.mu.Unlock()

	fail := func(err error) error {
		return e.startFailed(request, err)
	}
	if err := wgDevice.IpcSet(request.UserspaceConfig); err != nil {
		return fail(fmt.Errorf("configuring WireGuard device: %w", err))
	}
	if err := wgDevice.Up(); err != nil {
		return fail(fmt.Errorf("starting WireGuard packet transport: %w", err))
	}
	// Pin upstream sockets before installing a default route. Otherwise a
	// full-tunnel AllowedIPs route can recursively route WireGuard UDP into its
	// own TUN adapter.
	if err := bindUpstreamSockets(bind, request, luid); err != nil {
		return fail(err)
	}

	if request.Request.Settings.KillSwitch {
		// Install the block-all WFP transaction before routes/DNS are changed.
		// The official filter permits this helper's upstream sockets and the
		// tunnel interface, and blocks DNS except for configured tunnel DNS.
		if err := firewall.EnableFirewall(uint64(luid), false, request.DNS); err != nil {
			return fail(fmt.Errorf("installing WFP Kill Switch: %w", err))
		}
		e.mu.Lock()
		e.firewallActive = true
		e.mu.Unlock()
	}
	if err := configureInterface(luid, request); err != nil {
		return fail(fmt.Errorf("configuring Windows routes, addresses, DNS or MTU: %w", err))
	}
	if err := e.registerNetworkWatchers(); err != nil {
		return fail(fmt.Errorf("registering network lifecycle monitoring: %w", err))
	}

	e.mu.Lock()
	e.connected = false
	e.connecting = true
	e.stopping = false
	e.connectedAt = ""
	e.mu.Unlock()
	e.startStatsMonitor(wgDevice)
	// device.Up only starts the transport. The stats monitor confirms a real
	// WireGuard handshake before emitting the public Connected state.
	e.emitState("connecting", "")
	return nil
}

func (e *vpnEngine) startFailed(request *PreparedRequest, cause error) error {
	e.mu.Lock()
	e.stopping = true
	e.connected = false
	e.connecting = false
	e.lastError = cause.Error()
	firewallActive := e.firewallActive
	e.mu.Unlock()
	e.unregisterNetworkWatchers()

	if firewallActive && request.Request.Settings.KillSwitch {
		// Fail closed: stop packet forwarding but retain the WFP transaction and
		// tunnel routes. The user must explicitly disconnect to remove the block.
		e.mu.Lock()
		wg := e.wg
		e.mu.Unlock()
		if wg != nil {
			wg.Close()
		}
		e.mu.Lock()
		e.stopping = false
		e.mu.Unlock()
		e.emitState("error", cause.Error()+"; Kill Switch remains active until disconnect")
		return cause
	}

	if err := e.cleanupResources(false); err != nil {
		e.emitState("error", cause.Error()+"; cleanup also failed: "+err.Error())
	} else {
		e.emitState("error", cause.Error())
	}
	return cause
}

func (e *vpnEngine) Stop() map[string]any {
	e.opMu.Lock()
	defer e.opMu.Unlock()
	e.mu.Lock()
	protocol := e.protocol
	e.mu.Unlock()
	if protocol == "ikev2" && e.ike != nil {
		return e.ike.Stop()
	}
	e.mu.Lock()
	e.stopping = true
	e.connected = false
	e.connecting = false
	e.mu.Unlock()
	e.unregisterNetworkWatchers()
	cleanupErr := e.cleanupResources(true)
	e.mu.Lock()
	e.stopping = false
	if cleanupErr != nil {
		message := "cleanup failed: " + cleanupErr.Error()
		e.lastError = message
		e.mu.Unlock()
		e.emitState("error", message)
		return e.Status()
	}
	e.lastError = ""
	e.connectedAt = ""
	e.prepared = nil
	e.mu.Unlock()
	e.emitState("disconnected", "")
	return e.Status()
}

// cleanupResources closes the data plane first. If WFP is active it remains in
// place while routes, addresses and DNS are removed, then is disabled last.
// Any failure is returned and retained so Stop can be retried without opening a
// fail-open window or reporting a false clean disconnect.
func (e *vpnEngine) cleanupResources(disableFirewall bool) error {
	e.mu.Lock()
	wg := e.wg
	tunDevice := e.tunDevice
	luid := e.luid
	firewallActive := e.firewallActive
	e.mu.Unlock()

	var cleanupErr error
	rememberError := func(err error) {
		if err != nil && cleanupErr == nil {
			cleanupErr = err
		}
	}
	if wg != nil {
		wg.Close()
	} else if tunDevice != nil {
		rememberError(tunDevice.Close())
	}
	if luid != 0 {
		rememberError(flushInterface(luid))
	}
	newFirewallActive := firewallActive
	if firewallActive && disableFirewall && cleanupErr == nil {
		if err := firewall.DisableFirewall(); err != nil {
			rememberError(fmt.Errorf("disabling WFP Kill Switch: %w", err))
		} else {
			newFirewallActive = false
		}
	}
	if tunDevice != nil {
		// device.Close() normally closes the TUN as well. A second close is
		// best-effort only; reporting its idempotent-close error would create a
		// false cleanup failure.
		_ = tunDevice.Close()
	}

	e.mu.Lock()
	e.wg = nil
	e.tunDevice = nil
	e.bind = nil
	e.firewallActive = newFirewallActive
	e.cleanupFailed = cleanupErr != nil
	e.connected = false
	e.connecting = false
	if cleanupErr == nil && !newFirewallActive {
		e.luid = 0
	}
	if e.statsStop != nil {
		close(e.statsStop)
		e.statsStop = nil
	}
	e.statsDone = nil
	e.mu.Unlock()
	return cleanupErr
}

func (e *vpnEngine) Status() map[string]any {
	e.mu.Lock()
	protocol := e.protocol
	e.mu.Unlock()
	if protocol == "ikev2" && e.ike != nil {
		return e.ike.Status()
	}
	e.mu.Lock()
	defer e.mu.Unlock()
	return e.statusLocked()
}

func (e *vpnEngine) statusLocked() map[string]any {
	status := "disconnected"
	if e.connected {
		status = "connected"
	} else if e.lastError != "" {
		status = "error"
	} else if e.connecting || e.stopping {
		status = "connecting"
	}
	result := map[string]any{
		"status":         status,
		"activeProtocol": "wireguard",
		"connectedAt":    e.connectedAt,
		"killSwitchActive": e.firewallActive && e.prepared != nil && e.prepared.Request.Settings.KillSwitch,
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

func (e *vpnEngine) DNSStatus() map[string]any {
	e.mu.Lock()
	protocol := e.protocol
	e.mu.Unlock()
	if protocol == "ikev2" && e.ike != nil {
		return e.ike.DNSStatus()
	}
	e.mu.Lock()
	defer e.mu.Unlock()
	status := map[string]any{"status": "idle"}
	if e.connected {
		status["status"] = "ok"
	} else if e.lastError != "" {
		status["status"] = "error"
		status["errorMessage"] = e.lastError
	}
	if e.prepared != nil {
		status["servers"] = addrStrings(e.prepared.DNS)
		status["routes"] = prefixStrings(e.prepared.Routes)
		status["dnsLeakProtection"] = e.prepared.Request.Settings.DNSLeakProtection
	}
	return status
}

func (e *vpnEngine) emitState(status, errorMessage string) {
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

func (e *vpnEngine) registerNetworkWatchers() error {
	e.mu.Lock()
	request := e.prepared
	luid := e.luid
	e.mu.Unlock()
	if request == nil || !request.Request.Settings.BlockOnNetworkChange {
		return nil
	}
	interfaceWatch, err := winipcfg.RegisterInterfaceChangeCallback(func(_ winipcfg.MibNotificationType, row *winipcfg.MibIPInterfaceRow) {
		if row == nil || row.InterfaceLUID == luid {
			return
		}
		e.queueNetworkChange()
	})
	if err != nil {
		return err
	}
	routeWatch, err := winipcfg.RegisterRouteChangeCallback(func(_ winipcfg.MibNotificationType, row *winipcfg.MibIPforwardRow2) {
		if row == nil || row.InterfaceLUID == luid {
			return
		}
		e.queueNetworkChange()
	})
	if err != nil {
		_ = interfaceWatch.Unregister()
		return err
	}
	e.mu.Lock()
	e.interfaceWatch = interfaceWatch
	e.routeWatch = routeWatch
	e.mu.Unlock()
	return nil
}

func (e *vpnEngine) unregisterNetworkWatchers() {
	e.mu.Lock()
	interfaceWatch := e.interfaceWatch
	routeWatch := e.routeWatch
	e.interfaceWatch = nil
	e.routeWatch = nil
	e.mu.Unlock()
	if interfaceWatch != nil {
		_ = interfaceWatch.Unregister()
	}
	if routeWatch != nil {
		_ = routeWatch.Unregister()
	}
}

func (e *vpnEngine) queueNetworkChange() {
	e.mu.Lock()
	if e.networkHandling || (!e.connected && !e.connecting) || e.stopping {
		e.mu.Unlock()
		return
	}
	e.networkHandling = true
	e.mu.Unlock()
	go func() {
		defer func() {
			e.mu.Lock()
			e.networkHandling = false
			e.mu.Unlock()
		}()
		_, _ = e.NetworkChanged()
	}()
}

func (e *vpnEngine) NetworkChanged() (map[string]any, error) {
	e.opMu.Lock()
	e.mu.Lock()
	protocol := e.protocol
	e.mu.Unlock()
	if protocol == "ikev2" && e.ike != nil {
		result, err := e.ike.NetworkChanged()
		e.opMu.Unlock()
		return result, err
	}
	e.mu.Lock()
	active := (e.connected || e.connecting) && !e.stopping
	request := e.prepared
	e.mu.Unlock()
	if !active || request == nil || !request.Request.Settings.BlockOnNetworkChange {
		e.opMu.Unlock()
		return e.Status(), nil
	}

	if request.Request.Settings.KillSwitch {
		// Never tear down WFP while changing networks: doing so would open a
		// fail-open window. Stop forwarding, retain the block and routes, and
		// require an explicit reconnect so the user can remove the block safely.
		e.mu.Lock()
		e.connected = false
		e.connecting = false
		e.stopping = true
		e.lastError = "Network changed; Kill Switch remains active"
		wg := e.wg
		e.mu.Unlock()
		e.unregisterNetworkWatchers()
		if wg != nil {
			wg.Close()
		}
		e.emitState("error", "Network changed; Kill Switch remains active; reconnect manually")
		e.opMu.Unlock()
		return e.Status(), nil
	}

	e.opMu.Unlock()
	status := e.Stop()
	if status["status"] == "error" {
		// A failed cleanup must not be followed by an automatic reconnect.
		return status, nil
	}
	if request.Request.Settings.AutoReconnect {
		time.Sleep(500 * time.Millisecond)
		prepared, err := request.Request.Prepare()
		if err == nil {
			err = e.Start(prepared)
		}
		if err != nil {
			e.emitState("error", "Network change reconnect failed: "+err.Error())
		}
	}
	return e.Status(), nil
}

func requireElevated() error {
	var token windows.Token
	if err := windows.OpenProcessToken(windows.CurrentProcess(), windows.TOKEN_QUERY, &token); err != nil {
		return fmt.Errorf("cannot determine process privileges: %w", err)
	}
	defer token.Close()
	if !token.IsElevated() {
		return fmt.Errorf("Administrator privileges are required for Wintun and WFP; restart ESMAIRO-V as Administrator")
	}
	return nil
}

// bindUpstreamSockets pins every enabled upstream socket to the interface that
// currently routes the endpoint. This is essential for full-tunnel routing and
// also prevents a failed route lookup from silently creating a leaky tunnel.
func bindUpstreamSockets(bind conn.Bind, request *PreparedRequest, tunnelLUID winipcfg.LUID) error {
	binder, ok := bind.(conn.BindSocketToInterface)
	if !ok {
		return fmt.Errorf("Windows UDP bind does not support interface pinning; refusing to connect")
	}
	index, err := upstreamInterfaceIndex(request.Endpoint.Addr(), tunnelLUID)
	if err != nil {
		return err
	}
	// Only the endpoint's family has a upstream socket that must be pinned.
	// Pinning both families can fail on a host without IPv6 even when the
	// configured WireGuard endpoint is IPv4-only.
	if request.Endpoint.Addr().Is4() {
		if err := bindSocket(binder, index, false); err != nil {
			return fmt.Errorf("pinning WireGuard IPv4 upstream socket: %w", err)
		}
	} else {
		if err := bindSocket(binder, index, true); err != nil {
			return fmt.Errorf("pinning WireGuard IPv6 upstream socket: %w", err)
		}
	}
	return nil
}

func bindSocket(binder conn.BindSocketToInterface, index uint32, ipv6 bool) (err error) {
	defer func() {
		if recovered := recover(); recovered != nil {
			err = fmt.Errorf("socket is unavailable: %v", recovered)
		}
	}()
	if ipv6 {
		return binder.BindSocketToInterface6(index, false)
	}
	return binder.BindSocketToInterface4(index, false)
}

func upstreamInterfaceIndex(endpoint netip.Addr, tunnelLUID winipcfg.LUID) (uint32, error) {
	endpoint = endpoint.Unmap()
	family := winipcfg.AddressFamily(windows.AF_INET)
	if endpoint.Is6() {
		family = windows.AF_INET6
	}
	rows, err := winipcfg.GetIPForwardTable2(family)
	if err != nil {
		return 0, fmt.Errorf("cannot inspect the pre-tunnel route table: %w", err)
	}
	bestBits := -1
	var bestMetric uint32 = ^uint32(0)
	var bestIndex uint32
	for _, row := range rows {
		if row.InterfaceLUID == tunnelLUID || row.InterfaceIndex == 0 {
			continue
		}
		prefix := row.DestinationPrefix.Prefix()
		if !prefix.IsValid() || prefix.Addr().BitLen() != endpoint.BitLen() || !prefix.Contains(endpoint) {
			continue
		}
		if prefix.Bits() > bestBits || (prefix.Bits() == bestBits && row.Metric < bestMetric) {
			bestBits = prefix.Bits()
			bestMetric = row.Metric
			bestIndex = row.InterfaceIndex
		}
	}
	if bestIndex == 0 {
		return 0, fmt.Errorf("no pre-tunnel route to WireGuard endpoint %s; refusing to connect", endpoint)
	}
	return bestIndex, nil
}

func configureInterface(luid winipcfg.LUID, request *PreparedRequest) error {
	families := []struct {
		value   winipcfg.AddressFamily
		enabled bool
		is4     bool
	}{{windows.AF_INET, request.Request.Settings.IPv4, true}, {windows.AF_INET6, request.Request.Settings.IPv6, false}}
	for _, family := range families {
		var addresses []netip.Prefix
		var routes []*winipcfg.RouteData
		var dns []netip.Addr
		if family.enabled {
			for _, prefix := range request.Addresses {
				if prefix.Addr().Is4() == family.is4 {
					addresses = append(addresses, prefix)
				}
			}
			for _, prefix := range request.Routes {
				if prefix.Addr().Is4() == family.is4 {
					nextHop := netip.IPv6Unspecified()
					if family.is4 {
						nextHop = netip.IPv4Unspecified()
					}
					routes = append(routes, &winipcfg.RouteData{Destination: prefix, NextHop: nextHop, Metric: 0})
				}
			}
			for _, server := range request.DNS {
				if server.Is4() == family.is4 {
					dns = append(dns, server)
				}
			}
		}
		if !family.enabled || (len(addresses) == 0 && len(routes) == 0) {
			if err := luid.FlushRoutes(family.value); err != nil {
				return err
			}
			if err := luid.FlushIPAddresses(family.value); err != nil {
				return err
			}
			if err := luid.FlushDNS(family.value); err != nil {
				return err
			}
			continue
		}
		if err := luid.SetRoutesForFamily(family.value, routes); err != nil {
			return err
		}
		if err := luid.SetIPAddressesForFamily(family.value, addresses); err != nil {
			return err
		}
		ipInterface, err := luid.IPInterface(family.value)
		if err != nil {
			return err
		}
		ipInterface.NLMTU = uint32(request.MTU)
		ipInterface.UseAutomaticMetric = false
		ipInterface.Metric = 0
		ipInterface.RouterDiscoveryBehavior = winipcfg.RouterDiscoveryDisabled
		ipInterface.DadTransmits = 0
		ipInterface.ManagedAddressConfigurationSupported = false
		ipInterface.OtherStatefulConfigurationSupported = false
		if err := ipInterface.Set(); err != nil {
			return err
		}
		if err := luid.SetDNS(family.value, dns, nil); err != nil {
			return err
		}
	}
	return nil
}

func flushInterface(luid winipcfg.LUID) error {
	var firstErr error
	for _, family := range []winipcfg.AddressFamily{windows.AF_INET, windows.AF_INET6} {
		for _, operation := range []struct {
			name string
			call func() error
		}{
			{"routes", func() error { return luid.FlushRoutes(family) }},
			{"addresses", func() error { return luid.FlushIPAddresses(family) }},
			{"DNS", func() error { return luid.FlushDNS(family) }},
		} {
			if err := operation.call(); err != nil && firstErr == nil {
				firstErr = fmt.Errorf("flushing interface %s: %w", operation.name, err)
			}
		}
	}
	return firstErr
}

const handshakeConfirmationTimeout = 60 * time.Second

func (e *vpnEngine) startStatsMonitor(wg *device.Device) {
	e.mu.Lock()
	if e.statsStop != nil {
		e.mu.Unlock()
		return
	}
	stop := make(chan struct{})
	done := make(chan struct{})
	e.statsStop = stop
	e.statsDone = done
	e.mu.Unlock()
	go func() {
		defer close(done)
		ticker := time.NewTicker(time.Second)
		defer ticker.Stop()
		var previousRx, previousTx int64
		var previousTime time.Time
		for {
			select {
			case <-stop:
				return
			case <-wg.Wait():
				e.mu.Lock()
				current := e.wg == wg
				stopping := e.stopping
				e.mu.Unlock()
				if current && !stopping {
					e.handleDeviceLost(wg, "WireGuard packet transport stopped unexpectedly")
				}
				return
			case now := <-ticker.C:
				configuration, err := wg.IpcGet()
				if err != nil {
					continue
				}
				rx, tx := counterValues(configuration)
				stats := map[string]any{"rxTotalBytes": rx, "txTotalBytes": tx}
				if !previousTime.IsZero() {
					seconds := now.Sub(previousTime).Seconds()
					if seconds > 0 {
						stats["rxSpeedBps"] = float64(rx-previousRx) / seconds
						stats["txSpeedBps"] = float64(tx-previousTx) / seconds
					}
				} else {
					stats["rxSpeedBps"] = float64(0)
					stats["txSpeedBps"] = float64(0)
				}
				previousRx, previousTx, previousTime = rx, tx, now
				if e.events != nil {
					e.events("stats", nil, stats)
				}

				e.mu.Lock()
				current := e.wg == wg
				connecting := e.connecting && !e.connected && !e.stopping
				since := e.connectingSince
				e.mu.Unlock()
				if !current || !connecting {
					continue
				}
				if hasConfirmedHandshake(configuration) {
					e.confirmHandshake(wg)
				} else if !since.IsZero() && time.Since(since) > handshakeConfirmationTimeout {
					e.handleDeviceLost(wg, "WireGuard handshake was not confirmed")
					return
				}
			}
		}
	}()
}

func (e *vpnEngine) confirmHandshake(wg *device.Device) {
	e.mu.Lock()
	if e.wg != wg || !e.connecting || e.connected || e.stopping {
		e.mu.Unlock()
		return
	}
	e.connected = true
	e.connecting = false
	e.connectedAt = time.Now().UTC().Format(time.RFC3339)
	e.mu.Unlock()
	e.emitState("connected", "")
}

func (e *vpnEngine) handleDeviceLost(wg *device.Device, reason string) {
	e.mu.Lock()
	if e.wg != wg || e.stopping {
		e.mu.Unlock()
		return
	}
	e.connected = false
	e.connecting = false
	e.stopping = true
	e.lastError = reason
	keepFirewall := e.firewallActive && e.prepared != nil && e.prepared.Request.Settings.KillSwitch
	e.mu.Unlock()
	// A timeout can happen while the device is still running. Close it before
	// retaining the WFP block so no packet forwarding continues in the background.
	wg.Close()
	if keepFirewall {
		// The block-all transaction remains installed. Do not flush routes or
		// disable WFP until the user explicitly disconnects.
		e.emitState("error", reason+"; Kill Switch remains active")
		return
	}
	status := e.Stop()
	if status["status"] != "error" {
		e.emitState("error", reason)
	}
}

func counterValues(configuration string) (int64, int64) {
	var rx, tx int64
	for _, line := range strings.Split(configuration, "\n") {
		if value, ok := strings.CutPrefix(line, "rx_bytes="); ok {
			if parsed, err := strconv.ParseInt(value, 10, 64); err == nil {
				rx += parsed
			}
		}
		if value, ok := strings.CutPrefix(line, "tx_bytes="); ok {
			if parsed, err := strconv.ParseInt(value, 10, 64); err == nil {
				tx += parsed
			}
		}
	}
	return rx, tx
}

func prefixStrings(prefixes []netip.Prefix) []string {
	result := make([]string, 0, len(prefixes))
	for _, prefix := range prefixes {
		result = append(result, prefix.String())
	}
	return result
}

func addrStrings(addresses []netip.Addr) []string {
	result := make([]string, 0, len(addresses))
	for _, address := range addresses {
		result = append(result, address.String())
	}
	return result
}
