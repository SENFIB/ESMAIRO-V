#pragma once

#include <windows.h>
#include <ras.h>

#include <atomic>
#include <cstdint>
#include <string>

namespace esmairo {

struct RasConnectConfig {
  std::wstring profile_id;
  std::wstring server;
  std::wstring protocol;  // ikev2 | l2tpIpsec | sstp
  std::wstring username;
  std::wstring password;
  std::wstring pre_shared_key;
};

struct RasTransferStats {
  uint64_t received = 0;
  uint64_t sent = 0;
};

class RasEngine {
 public:
  RasEngine() = default;
  ~RasEngine();
  RasEngine(const RasEngine&) = delete;
  RasEngine& operator=(const RasEngine&) = delete;

  bool Connect(const RasConnectConfig& config, std::wstring* error,
               DWORD* error_code);
  bool Disconnect(std::wstring* error, DWORD* error_code);
  bool GetStats(RasTransferStats* stats, std::wstring* error) const;
  bool connected() const { return connected_.load(); }

 private:
  bool ConfigureEntry(const RasConnectConfig& config, std::wstring* error,
                      DWORD* error_code);
  void DeleteEphemeralEntry();
  static std::wstring ErrorMessage(DWORD code);

  HRASCONN connection_ = nullptr;
  std::atomic<bool> connected_{false};
  std::wstring entry_name_;
};

}  // namespace esmairo
