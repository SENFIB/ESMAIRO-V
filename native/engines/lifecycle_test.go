package engines

import (
	"context"
	"errors"
	"sync/atomic"
	"testing"
	"time"
)

type fakeBackend struct {
	startErr error
	readyErr error
	stopErr  error
	started  atomic.Int32
	stopped  atomic.Int32
	ready    chan struct{}
}

func (f *fakeBackend) Start(context.Context) error {
	f.started.Add(1)
	return f.startErr
}

func (f *fakeBackend) WaitReady(ctx context.Context) error {
	if f.ready != nil {
		select {
		case <-f.ready:
		case <-ctx.Done():
			return ctx.Err()
		}
	}
	return f.readyErr
}

func (f *fakeBackend) Stop(context.Context) error {
	f.stopped.Add(1)
	return f.stopErr
}

func (f *fakeBackend) starts() int { return int(f.started.Load()) }
func (f *fakeBackend) stops() int  { return int(f.stopped.Load()) }

func implementedCapability() Capability {
	capability, ok := Lookup(ProtocolWireGuard, PlatformAndroid)
	if !ok {
		panic("WireGuard capability missing")
	}
	return capability
}

func TestManagerRejectsUnsupportedEngine(t *testing.T) {
	capability, ok := Lookup(ProtocolOpenVPN, PlatformAndroid)
	if !ok {
		t.Fatal("OpenVPN capability missing")
	}
	backend := &fakeBackend{}
	manager, err := NewManager(capability, backend)
	if !errors.Is(err, ErrUnsupported) || manager != nil {
		t.Fatalf("expected ErrUnsupported, got manager=%v err=%v", manager, err)
	}
	if backend.starts() != 0 {
		t.Fatal("unsupported engine was started")
	}
}

func TestConnectedRequiresRealReadinessAndCleanupOnFailure(t *testing.T) {
	readyFailure := errors.New("handshake failed")
	backend := &fakeBackend{readyErr: readyFailure}
	manager, err := NewManager(implementedCapability(), backend)
	if err != nil {
		t.Fatal(err)
	}
	if err := manager.Connect(context.Background()); !errors.Is(err, readyFailure) {
		t.Fatalf("expected readiness error, got %v", err)
	}
	if manager.State() != StateError {
		t.Fatalf("state after failed readiness = %s", manager.State())
	}
	if backend.stops() != 1 {
		t.Fatalf("cleanup calls = %d, want 1", backend.stops())
	}
}

func TestConnectedThenDisconnect(t *testing.T) {
	backend := &fakeBackend{}
	manager, err := NewManager(implementedCapability(), backend)
	if err != nil {
		t.Fatal(err)
	}
	if err := manager.Connect(context.Background()); err != nil {
		t.Fatalf("connect failed: %v", err)
	}
	if manager.State() != StateConnected {
		t.Fatalf("state = %s, want connected", manager.State())
	}
	if err := manager.Disconnect(context.Background()); err != nil {
		t.Fatalf("disconnect failed: %v", err)
	}
	if manager.State() != StateDisconnected || backend.stops() != 1 {
		t.Fatalf("state=%s stopped=%d", manager.State(), backend.stops())
	}
}

func TestStartFailureDoesNotEmitConnected(t *testing.T) {
	startFailure := errors.New("start failed")
	backend := &fakeBackend{startErr: startFailure}
	manager, err := NewManager(implementedCapability(), backend)
	if err != nil {
		t.Fatal(err)
	}
	if err := manager.Connect(context.Background()); !errors.Is(err, startFailure) {
		t.Fatalf("expected start error, got %v", err)
	}
	if manager.State() == StateConnected || backend.stops() != 1 {
		t.Fatalf("state=%s stopped=%d", manager.State(), backend.stops())
	}
}

func TestDisconnectSupersedesConnectionAttempt(t *testing.T) {
	release := make(chan struct{})
	backend := &fakeBackend{ready: release}
	manager, err := NewManager(implementedCapability(), backend)
	if err != nil {
		t.Fatal(err)
	}
	connectResult := make(chan error, 1)
	go func() { connectResult <- manager.Connect(context.Background()) }()

	deadline := time.Now().Add(2 * time.Second)
	for backend.starts() == 0 && time.Now().Before(deadline) {
		time.Sleep(time.Millisecond)
	}
	if backend.starts() != 1 {
		t.Fatal("connection did not start")
	}
	if err := manager.Disconnect(context.Background()); err != nil {
		t.Fatalf("disconnect failed: %v", err)
	}
	close(release)
	select {
	case err := <-connectResult:
		if !errors.Is(err, ErrCancelled) && !errors.Is(err, context.Canceled) {
			t.Fatalf("unexpected connection result: %v", err)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("connection attempt did not finish")
	}
	if manager.State() != StateDisconnected {
		t.Fatalf("state after superseding disconnect = %s", manager.State())
	}
}
