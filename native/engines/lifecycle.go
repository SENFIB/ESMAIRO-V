package engines

import (
	"context"
	"errors"
	"fmt"
	"sync"
	"time"
)

// State is the externally visible connection lifecycle. Connected means that
// Backend.WaitReady completed successfully; it does not mean that a process
// merely started.
type State string

const (
	StateDisconnected  State = "disconnected"
	StateConnecting    State = "connecting"
	StateConnected     State = "connected"
	StateDisconnecting State = "disconnecting"
	StateError         State = "error"
)

var (
	// ErrUnsupported is returned when no application engine is registered for
	// the requested protocol/platform cell.
	ErrUnsupported = errors.New("vpn engine is not implemented for this protocol and platform")
	// ErrActive is returned when another connection operation is already active.
	ErrActive = errors.New("a VPN connection operation is already active")
	// ErrCancelled is returned when a disconnect supersedes a connection attempt.
	ErrCancelled = errors.New("VPN connection attempt was cancelled")
)

// Backend is the contract implemented by each real native adapter.
//
// Start must begin the native tunnel without reporting a successful connection.
// WaitReady must return only after the adapter has verified tunnel readiness
// (for example, a protocol handshake or an equivalent native readiness signal).
// Stop must release the tunnel, routes, sockets and credentials from memory as
// appropriate. Implementations must be safe to call after a failed Start.
type Backend interface {
	Start(context.Context) error
	WaitReady(context.Context) error
	Stop(context.Context) error
}

// Manager serializes lifecycle operations and prevents a failed or cancelled
// attempt from ever emitting a Connected state.
type Manager struct {
	mu         sync.Mutex
	capability Capability
	backend    Backend
	state      State
	lastError  error
	generation uint64
}

// NewManager creates a lifecycle manager for an implemented engine. An
// unsupported capability is rejected before a backend can be started.
func NewManager(c Capability, backend Backend) (*Manager, error) {
	if !CanAttempt(c) {
		return nil, fmt.Errorf("%w: %s/%s", ErrUnsupported, c.Protocol, c.Platform)
	}
	if backend == nil {
		return nil, errors.New("a native VPN backend is required")
	}
	return &Manager{
		capability: c,
		backend:    backend,
		state:      StateDisconnected,
	}, nil
}

// State returns the current lifecycle state.
func (m *Manager) State() State {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.state
}

// LastError returns the most recent lifecycle error, if any.
func (m *Manager) LastError() error {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.lastError
}

// Connect starts a native engine and waits for its real readiness signal. A
// Start error or WaitReady error always triggers cleanup and never emits
// StateConnected.
func (m *Manager) Connect(ctx context.Context) error {
	m.mu.Lock()
	if m.state == StateConnecting || m.state == StateConnected || m.state == StateDisconnecting {
		m.mu.Unlock()
		return ErrActive
	}
	if !CanAttempt(m.capability) {
		m.mu.Unlock()
		return fmt.Errorf("%w: %s/%s", ErrUnsupported, m.capability.Protocol, m.capability.Platform)
	}
	m.generation++
	generation := m.generation
	m.state = StateConnecting
	m.lastError = nil
	backend := m.backend
	m.mu.Unlock()

	if err := backend.Start(ctx); err != nil {
		return m.fail(generation, backend, err)
	}
	if err := backend.WaitReady(ctx); err != nil {
		return m.fail(generation, backend, err)
	}

	m.mu.Lock()
	if m.generation != generation || m.state != StateConnecting {
		m.mu.Unlock()
		// A concurrent disconnect won the race. Do not leave the native engine
		// running and do not overwrite the newer lifecycle state.
		_ = stopBackend(backend)
		return ErrCancelled
	}
	m.state = StateConnected
	m.mu.Unlock()
	return nil
}

// Disconnect stops the native engine and releases its resources. A disconnect
// also supersedes an in-flight connection attempt.
func (m *Manager) Disconnect(ctx context.Context) error {
	m.mu.Lock()
	if m.state == StateDisconnected {
		m.mu.Unlock()
		return nil
	}
	m.generation++
	generation := m.generation
	m.state = StateDisconnecting
	backend := m.backend
	m.mu.Unlock()

	err := backend.Stop(ctx)

	m.mu.Lock()
	if m.generation == generation {
		m.lastError = err
		if err != nil {
			m.state = StateError
		} else {
			m.state = StateDisconnected
		}
	}
	m.mu.Unlock()
	return err
}

func (m *Manager) fail(generation uint64, backend Backend, cause error) error {
	stopErr := stopBackend(backend)
	err := cause
	if stopErr != nil {
		err = errors.Join(cause, fmt.Errorf("cleanup failed: %w", stopErr))
	}

	m.mu.Lock()
	if m.generation == generation && m.state == StateConnecting {
		m.state = StateError
		m.lastError = err
	}
	m.mu.Unlock()
	return err
}

func stopBackend(backend Backend) error {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	return backend.Stop(ctx)
}
