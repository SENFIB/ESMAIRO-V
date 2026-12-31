//go:build !windows

package main

import "fmt"

// The request parser and its unit tests are portable. Actual packet forwarding
// is Windows-only and is never reported as available on another host.
type unsupportedEngine struct {
	events func(string, map[string]any, map[string]any)
}

func newPlatformEngine(events func(string, map[string]any, map[string]any)) engineAPI {
	return &unsupportedEngine{events: events}
}

func (e *unsupportedEngine) Close() {}
func (e *unsupportedEngine) Start(*PreparedRequest) error {
	return fmt.Errorf("the native WireGuard and IKEv2 engines are only available on Windows")
}
func (e *unsupportedEngine) Stop() map[string]any { return map[string]any{"status": "unsupported"} }
func (e *unsupportedEngine) Status() map[string]any {
	return map[string]any{"status": "unsupported", "activeProtocol": "wireguard"}
}
func (e *unsupportedEngine) DNSStatus() map[string]any {
	return map[string]any{"status": "unavailable"}
}
func (e *unsupportedEngine) NetworkChanged() (map[string]any, error) {
	return map[string]any{"status": "unsupported"}, nil
}

func listInstalledApps() ([]map[string]string, error) {
	return nil, fmt.Errorf("installed-application listing is only available on Windows")
}

func routeTable() (string, error) {
	return "", fmt.Errorf("route table inspection is only available on Windows")
}
