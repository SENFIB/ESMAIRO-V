#pragma once

#include "route_policy.h"

#include <atomic>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <utility>
#include <vector>

namespace esmairo {

struct RasAttemptContext;
using RasStageCallback = std::function<void(const std::string&)>;

struct RasConnectConfig {
  std::wstring profile_id;
  std::wstring server;
  std::wstring protocol;  // ikev2 | l2tpIpsec | sstp
  std::wstring username;
  std::wstring password;
  std::wstring pre_shared_key;
  std::wstring tunnel_mode = L"full";  // full | split | bypass
  bool ipv4 = true;
  bool ipv6 = true;
  std::vector<NativeRouteRule> route_rules;
};

struct RasTransferStats {
  uint64_t received = 0;
  uint64_t sent = 0;
};

struct RasConnectionInfo {
  HRASCONN handle = nullptr;
  std::wstring entry_name;
};

// Narrow Win32 seam used by RasEngine. Production delegates to Rasapi32; native
// tests inject a deterministic fake and never create a real phonebook entry.
class RasApi {
 public:
  virtual ~RasApi() = default;

  virtual DWORD ValidateEntryName(const wchar_t* entry_name) = 0;
  virtual DWORD SetEntryProperties(const wchar_t* entry_name,
                                   RASENTRYW* entry) = 0;
  virtual DWORD SetCredentials(const wchar_t* entry_name,
                               RASCREDENTIALSW* credentials) = 0;
  virtual DWORD Dial(RASDIALPARAMSW* parameters, HRASCONN* connection) = 0;
  // Asynchronous dial seam. The default adapter preserves the existing fake
  // and synchronous API behavior; WindowsRasApi overrides it with RasDialW's
  // RasDialFunc2 notifications.
  virtual DWORD DialAsync(RASDIALPARAMSW* parameters, HRASCONN* connection,
                          ULONG_PTR callback_id);
  virtual DWORD GetConnectStatus(HRASCONN connection,
                                 RASCONNSTATUSW* status) = 0;
  virtual DWORD HangUp(HRASCONN connection) = 0;
  virtual DWORD EnumerateConnections(
      std::vector<RasConnectionInfo>* connections) = 0;
  virtual DWORD EnumerateEntries(std::vector<std::wstring>* entry_names) = 0;
  virtual DWORD DeleteEntry(const wchar_t* entry_name) = 0;
  virtual DWORD GetConnectionStatistics(HRASCONN connection,
                                        RAS_STATS* stats) = 0;
  virtual void SleepFor(DWORD milliseconds) = 0;
};

class RasEngine {
 public:
  RasEngine();
  explicit RasEngine(RasApi* api, RouteApi* route_api = nullptr);
  ~RasEngine();
  RasEngine(const RasEngine&) = delete;
  RasEngine& operator=(const RasEngine&) = delete;

  bool Connect(const RasConnectConfig& config, std::wstring* error,
               DWORD* error_code);
  void SetStageCallback(RasStageCallback callback) {
    stage_callback_ = std::move(callback);
  }
  bool Disconnect(std::wstring* error, DWORD* error_code);
  // Re-dials the existing ephemeral entry using credentials held by Windows
  // RAS, re-resolving and transactionally reinstalling the active route policy.
  // No password or PSK is retained in this process for recovery.
  bool Reconnect(std::wstring* error, DWORD* error_code);
  bool RecoverOwnedState(std::wstring* error, DWORD* error_code);
  bool GetStats(RasTransferStats* stats, std::wstring* error,
                DWORD* error_code) const;
  bool connected() const { return connected_.load(); }
  uint64_t tunnel_interface_luid() const;
  bool IdentifyTunnelInterface(std::wstring* error, DWORD* error_code);
  std::vector<ResolvedPrefix> route_prefixes(RouteChoice choice) const;

 private:
  bool ConfigureEntry(const RasConnectConfig& config, std::wstring* error,
                      DWORD* error_code);
  bool DialAndWait(RASDIALPARAMSW* parameters, HRASCONN* connection,
                   std::wstring* error, DWORD* error_code);
  void RequestDialCancellation();
  bool DisconnectLocked(std::wstring* error, DWORD* error_code);
  bool DisconnectConnectionPreservingEntry(std::wstring* error,
                                            DWORD* error_code);
  bool WaitForDisconnected(HRASCONN connection, std::wstring* error,
                           DWORD* error_code);
  bool DeleteEphemeralEntry(std::wstring* error, DWORD* error_code);
  void AppendCleanupFailure(std::wstring* error);
  static std::wstring ErrorMessage(DWORD code);

  RasApi* api_;
  RoutePolicy route_policy_;
  HRASCONN connection_ = nullptr;
  std::atomic<bool> connected_{false};
  std::wstring entry_name_;
  std::vector<NativeRouteRule> reconnect_route_rules_;
  bool reconnect_ready_ = false;
  std::shared_ptr<RasAttemptContext> active_attempt_;
  RasStageCallback stage_callback_;
  bool connecting_ = false;
  bool cancel_requested_ = false;
  mutable std::recursive_mutex mutex_;
};

}  // namespace esmairo
