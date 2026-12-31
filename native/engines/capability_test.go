package engines

import "testing"

func TestCapabilityMatrixCoversRequestedProtocolsOnBothPlatforms(t *testing.T) {
	protocols := []Protocol{
		ProtocolWireGuard,
		ProtocolOpenVPN,
		ProtocolIKEv2,
		ProtocolL2TPIPsec,
		ProtocolSSTP,
		ProtocolSoftEther,
		ProtocolV2Ray,
		ProtocolBuiltIn,
	}
	platforms := []Platform{PlatformAndroid, PlatformWindows}
	for _, protocol := range protocols {
		for _, platform := range platforms {
			capability, ok := Lookup(protocol, platform)
			if !ok {
				t.Fatalf("missing capability for %s/%s", protocol, platform)
			}
			if capability.Protocol != protocol || capability.Platform != platform {
				t.Fatalf("wrong capability returned for %s/%s: %+v", protocol, platform, capability)
			}
		}
	}
}

func TestOperationalClaimRequiresVerifiedTraffic(t *testing.T) {
	for _, capability := range Capabilities() {
		if !capability.TrafficVerified && CanClaimOperational(capability) {
			t.Fatalf("unverified capability claimed operational: %+v", capability)
		}
	}

	wireGuard, ok := Lookup(ProtocolWireGuard, PlatformAndroid)
	if !ok || !CanAttempt(wireGuard) {
		t.Fatal("existing WireGuard engine must remain attemptable")
	}
	if CanClaimOperational(wireGuard) {
		t.Fatal("WireGuard traffic must not be called operational without a device/endpoint test")
	}

	openVPN, ok := Lookup(ProtocolOpenVPN, PlatformWindows)
	if !ok || CanAttempt(openVPN) {
		t.Fatal("an unsupported OpenVPN engine must not be offered as connectable")
	}
}

func TestOnlyRegisteredNativeEngineCanBeAttempted(t *testing.T) {
	for _, capability := range Capabilities() {
		expected := capability.Protocol == ProtocolWireGuard
		if CanAttempt(capability) != expected {
			t.Fatalf("unexpected attemptability for %s/%s: %+v", capability.Protocol, capability.Platform, capability)
		}
		if capability.Engine == EngineUnsupported && capability.TrafficVerified {
			t.Fatalf("unsupported engine claims verified traffic: %+v", capability)
		}
	}
}

func TestCapabilityMatrixCannotBeMutatedByCaller(t *testing.T) {
	capabilities := Capabilities()
	if len(capabilities) == 0 {
		t.Fatal("empty capability matrix")
	}
	capabilities[0].Engine = EngineOperational
	capabilities[0].TrafficVerified = true
	fresh, ok := Lookup(capabilities[0].Protocol, capabilities[0].Platform)
	if !ok {
		t.Fatal("capability disappeared")
	}
	if fresh.Engine == EngineOperational || fresh.TrafficVerified {
		t.Fatal("caller mutated the shared capability matrix")
	}
}
