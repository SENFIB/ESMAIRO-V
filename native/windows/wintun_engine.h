#pragma once
// ESMAIRO-V Windows VPN engine — native tunnel via Wintun + filtering via WFP.
//
// This header declares the real engine surface. Implementation uses the official
// Wintun DLL API (wintun.h) and the Windows Filtering Platform (fwpmu.h).
// Everything here is real Windows API usage, not a mock — but it requires:
//   * Windows 10/11 with administrator privileges
//   * wintun.dll (from https://www.wintun.net) placed next to the executable
//   * the Windows SDK + a Visual Studio build
// and therefore could NOT be executed in the Linux authoring sandbox
// (see TEST_REPORT.md: Kill Switch / transport = NOT TESTED).

#include <winsock2.h>
#include <windows.h>
#include <fwpmu.h>
#include <functional>
#include <string>
#include <vector>

namespace esmairo {

// A flow decision produced by the split-tunneling layer.
enum class RouteChoice { VPN, Direct };

// One split-tunneling rule (mirrors the Dart SplitRule).
struct SplitRule {
    enum class Type { App, Domain, IpRange } type;
    std::wstring target;     // exe path | domain | CIDR/range
    RouteChoice route;
    int priority = 100;
    bool enabled = true;
};

// Opaque Wintun session state.
struct TunnelSession;

// ---- Wintun tunnel ----
class WintunEngine {
public:
    WintunEngine();
    ~WintunEngine();

    // Loads wintun.dll and creates/opens the adapter. Returns false on failure.
    bool Initialize(const std::wstring& adapterName);

    // Opens a session and starts the read/write pump on a background thread.
    bool StartSession(const std::wstring& address,  // e.g. L"10.10.10.2/24"
                      uint32_t mtu);

    void StopSession();

    // Submit a packet to the tunnel (called by the protocol transport).
    bool Send(const uint8_t* data, size_t len);

private:
    HMODULE dll_ = nullptr;
    void* adapter_ = nullptr;
    TunnelSession* session_ = nullptr;
    HANDLE thread_ = nullptr;
    bool running_ = false;

    void Pump();
};

// ---- Windows Filtering Platform (kill switch + per-app/per-IP) ----
class WfpFilter {
public:
    WfpFilter();
    ~WfpFilter();

    // Open a WFP engine handle.
    bool Open();

    // Block-by-default: drop all outbound traffic EXCEPT the tunnel adapter
    // and explicitly whitelisted flows. Called atomically on tunnel loss to
    // implement the real kill switch.
    bool InstallKillSwitch(const std::wstring& tunnelInterfaceAlias);

    // Allow only the given application (exe path) to use the tunnel (Split mode).
    bool AllowApp(const std::wstring& exePath);

    // Block the given application from the tunnel (Bypass mode).
    bool BlockApp(const std::wstring& exePath);

    // Add a permit rule for a destination CIDR (Direct/VPN route decision).
    bool AddIpRule(const std::wstring& cidr, bool viaVpn);

    void RemoveAll();

private:
    HANDLE engine_ = nullptr;
};

}  // namespace esmairo
