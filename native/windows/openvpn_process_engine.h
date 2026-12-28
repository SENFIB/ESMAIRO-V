#pragma once

#include <winsock2.h>
#include <windows.h>

#include <atomic>
#include <cstdint>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <unordered_set>

namespace esmairo {

struct OpenVpnConnectConfig {
  std::wstring profile_id;
  std::string config_text;
  std::string username;
  std::string password;
  std::string private_key;
  std::string tls_auth_key;
  std::string tls_crypt_key;
  std::string pkcs12;
  bool auth_user_pass = false;
  bool has_private_key = false;
  bool has_tls_auth_key = false;
  bool has_tls_crypt_key = false;
  bool has_pkcs12 = false;
};

struct OpenVpnTransferStats {
  uint64_t received = 0;
  uint64_t sent = 0;
};

using OpenVpnStageCallback = std::function<void(const std::string&)>;

/**
 * Runtime adapter for maintained OpenVPN Community `openvpn.exe`.
 *
 * Availability is derived from a versioned executable (2.6+) rather than a UI
 * flag. Profiles and credentials are written only to a per-attempt,
 * user/SYSTEM/Administrators ACL-protected directory and are securely erased
 * during cleanup. Connected is returned only after OpenVPN's handshake, a new
 * OpenVPN tunnel interface, and a DNS response bound to that interface.
 */
class OpenVpnProcessEngine {
 public:
  OpenVpnProcessEngine();
  ~OpenVpnProcessEngine();
  OpenVpnProcessEngine(const OpenVpnProcessEngine&) = delete;
  OpenVpnProcessEngine& operator=(const OpenVpnProcessEngine&) = delete;

  bool Probe(std::wstring* executable, std::wstring* version,
             std::wstring* diagnostic) const;
  bool Connect(const OpenVpnConnectConfig& config,
               OpenVpnStageCallback stage_callback, std::wstring* error,
               DWORD* error_code);
  bool Disconnect(std::wstring* error, DWORD* error_code);
  bool Reconnect(std::wstring* error, DWORD* error_code);
  bool GetStats(OpenVpnTransferStats* stats, std::wstring* error,
                DWORD* error_code) const;
  bool connected() const { return connected_.load(); }
  bool running() const;

 private:
  // Runs the shared launch/verify sequence under the caller-held mutex_.
  bool StartConnectionUnderLock(const OpenVpnConnectConfig& config,
                                OpenVpnStageCallback stage_callback,
                                std::unique_lock<std::mutex>& lock,
                                std::wstring* error, DWORD* error_code);
  bool CreateSecureRuntime(const OpenVpnConnectConfig& config,
                           std::wstring* error, DWORD* error_code);
  bool StartProcess(const std::wstring& executable, std::wstring* error,
                    DWORD* error_code);
  void MonitorOutput();
  bool ConfirmTunnelTraffic(std::wstring* error, DWORD* error_code);
  void SnapshotOpenVpnInterfaces();
  void SignalExit();
  bool WaitAndCloseProcess(DWORD timeout_ms, std::wstring* error,
                           DWORD* error_code);
  void CleanupRuntime();
  void SetFailure(const std::wstring& message, DWORD code);
  void NotifyStage(const std::string& stage);

  mutable std::mutex mutex_;
  mutable std::mutex state_mutex_;
  HANDLE process_ = nullptr;
  HANDLE process_thread_ = nullptr;
  HANDLE output_read_ = nullptr;
  HANDLE output_write_ = nullptr;
  HANDLE exit_event_ = nullptr;
  std::wstring exit_event_name_;
  std::wstring runtime_directory_;
  std::wstring config_path_;
  std::atomic<uint64_t> tunnel_luid_{0};
  std::unordered_set<uint64_t> preexisting_interfaces_;
  std::thread monitor_;
  OpenVpnStageCallback stage_callback_;
  std::atomic<bool> connected_{false};
  std::atomic<bool> stopping_{false};
  std::atomic<bool> terminal_{false};
  std::wstring terminal_error_;
  DWORD terminal_error_code_ = ERROR_SUCCESS;
  HANDLE terminal_event_ = nullptr;
  // Runtime-only connection config used for reconnect. Secrets are NOT stored
  // here beyond the active connection and are wiped on disconnect.
  OpenVpnConnectConfig last_config_;
  bool has_last_config_ = false;
};

}  // namespace esmairo
