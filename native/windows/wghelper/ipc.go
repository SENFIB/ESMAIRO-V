package main

import (
	"encoding/json"
	"fmt"
	"sync"
)

// Command is one newline-delimited JSON message on the helper's stdin.
type Command struct {
	ID      int     `json:"id"`
	Op      string  `json:"op"`
	Request *Request `json:"request,omitempty"`
}

// Response is deliberately limited to status data. Configuration and key
// material must never be included in a response or an event.
type Response struct {
	ID    int             `json:"id,omitempty"`
	OK    bool            `json:"ok"`
	Result any             `json:"result,omitempty"`
	Error string          `json:"error,omitempty"`
	Event string          `json:"event,omitempty"`
	State map[string]any  `json:"state,omitempty"`
	Stats map[string]any  `json:"stats,omitempty"`
}

type responseWriter struct {
	mu sync.Mutex
	enc *json.Encoder
}

func newResponseWriter(encoder *json.Encoder) *responseWriter {
	return &responseWriter{enc: encoder}
}

func (w *responseWriter) write(response Response) error {
	w.mu.Lock()
	defer w.mu.Unlock()
	return w.enc.Encode(response)
}

func (w *responseWriter) event(event string, state map[string]any, stats map[string]any) error {
	return w.write(Response{OK: true, Event: event, State: state, Stats: stats})
}

type engineAPI interface {
	Close()
	Start(*PreparedRequest) error
	Stop() map[string]any
	Status() map[string]any
	DNSStatus() map[string]any
	NetworkChanged() (map[string]any, error)
}

func execute(command Command, engine engineAPI) (any, error) {
	switch command.Op {
	case "connect":
		if command.Request == nil {
			return nil, fmt.Errorf("missing request")
		}
		prepared, err := command.Request.Prepare()
		if err != nil {
			return nil, err
		}
		if err := engine.Start(prepared); err != nil {
			return nil, err
		}
		return engine.Status(), nil
	case "disconnect":
		result := engine.Stop()
		return result, statusError(result)
	case "status":
		return engine.Status(), nil
	case "listApps":
		return listInstalledApps()
	case "getRouteTable":
		return routeTable()
	case "getDnsStatus":
		return engine.DNSStatus(), nil
	case "simulateNetworkChange":
		result, err := engine.NetworkChanged()
		if err != nil {
			return result, err
		}
		return result, statusError(result)
	default:
		return nil, fmt.Errorf("unknown operation %q", command.Op)
	}
}

func statusError(result map[string]any) error {
	if status, _ := result["status"].(string); status != "error" {
		return nil
	}
	if message, _ := result["errorMessage"].(string); message != "" {
		return fmt.Errorf("%s", message)
	}
	return fmt.Errorf("native engine entered an error state")
}
