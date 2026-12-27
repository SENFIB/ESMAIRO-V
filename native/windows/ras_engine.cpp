#include "ras_engine.h"

#include <raserror.h>
#include <strsafe.h>

#include <iterator>

namespace esmairo {
namespace {

// These strategies are available in the Windows 10 SDK but older compatibility
// headers do not always declare the names.
constexpr DWORD kVpnStrategySstpOnly = 5;
constexpr DWORD kVpnStrategyIkev2Only = 7;
constexpr int kDisconnectPollAttempts = 100;
constexpr DWORD kDisconnectPollDelayMs = 50;

void Copy(wchar_t* destination, size_t count, const std::wstring& value) {
  StringCchCopyW(destination, count, value.c_str());
}

std::wstring StableEntryName(const std::wstring& profile_id) {
  std::wstring safe;
  safe.reserve(profile_id.size());
  for (const wchar_t value : profile_id) {
    if ((value >= L'0' && value <= L'9') ||
        (value >= L'a' && value <= L'z') ||
        (value >= L'A' && value <= L'Z') || value == L'-') {
      safe.push_back(value);
    }
  }
  if (safe.empty()) safe = L"profile";
  constexpr size_t kPrefixLength = 10;
  const size_t maximum = RAS_MaxEntryName - kPrefixLength;
  if (safe.size() > maximum) safe.resize(maximum);
  return L"ESMAIRO-V-" + safe;
}

class WindowsRasApi final : public RasApi {
 public:
  DWORD ValidateEntryName(const wchar_t* entry_name) override {
    return RasValidateEntryNameW(nullptr, entry_name);
  }

  DWORD SetEntryProperties(const wchar_t* entry_name,
                           RASENTRYW* entry) override {
    return RasSetEntryPropertiesW(nullptr, entry_name, entry, sizeof(*entry),
                                  nullptr, 0);
  }

  DWORD SetCredentials(const wchar_t* entry_name,
                       RASCREDENTIALSW* credentials) override {
    return RasSetCredentialsW(nullptr, entry_name, credentials, FALSE);
  }

  DWORD Dial(RASDIALPARAMSW* parameters, HRASCONN* connection) override {
    return RasDialW(nullptr, nullptr, parameters, 0, nullptr, connection);
  }

  DWORD GetConnectStatus(HRASCONN connection,
                         RASCONNSTATUSW* status) override {
    return RasGetConnectStatusW(connection, status);
  }

  DWORD HangUp(HRASCONN connection) override { return RasHangUpW(connection); }

  DWORD EnumerateConnections(
      std::vector<RasConnectionInfo>* connections) override {
    connections->clear();
    DWORD size = sizeof(RASCONNW);
    DWORD count = 0;
    std::vector<unsigned char> storage(size);
    auto* native = reinterpret_cast<RASCONNW*>(storage.data());
    native[0].dwSize = sizeof(RASCONNW);
    DWORD result = RasEnumConnectionsW(native, &size, &count);
    if (result == ERROR_BUFFER_TOO_SMALL) {
      storage.resize(size);
      native = reinterpret_cast<RASCONNW*>(storage.data());
      native[0].dwSize = sizeof(RASCONNW);
      result = RasEnumConnectionsW(native, &size, &count);
    }
    if (result != ERROR_SUCCESS) return result;
    connections->reserve(count);
    for (DWORD index = 0; index < count; ++index) {
      connections->push_back({native[index].hrasconn,
                              std::wstring(native[index].szEntryName)});
    }
    return ERROR_SUCCESS;
  }

  DWORD EnumerateEntries(std::vector<std::wstring>* entry_names) override {
    entry_names->clear();
    DWORD size = sizeof(RASENTRYNAMEW);
    DWORD count = 0;
    std::vector<unsigned char> storage(size);
    auto* native = reinterpret_cast<RASENTRYNAMEW*>(storage.data());
    native[0].dwSize = sizeof(RASENTRYNAMEW);
    DWORD result = RasEnumEntriesW(nullptr, nullptr, native, &size, &count);
    if (result == ERROR_BUFFER_TOO_SMALL) {
      storage.resize(size);
      native = reinterpret_cast<RASENTRYNAMEW*>(storage.data());
      native[0].dwSize = sizeof(RASENTRYNAMEW);
      result = RasEnumEntriesW(nullptr, nullptr, native, &size, &count);
    }
    if (result != ERROR_SUCCESS) return result;
    entry_names->reserve(count);
    for (DWORD index = 0; index < count; ++index) {
      entry_names->emplace_back(native[index].szEntryName);
    }
    return ERROR_SUCCESS;
  }

  DWORD DeleteEntry(const wchar_t* entry_name) override {
    return RasDeleteEntryW(nullptr, entry_name);
  }

  DWORD GetConnectionStatistics(HRASCONN connection,
                                RAS_STATS* stats) override {
    return RasGetConnectionStatistics(connection, stats);
  }

  void SleepFor(DWORD milliseconds) override { Sleep(milliseconds); }
};

RasApi* SystemRasApi() {
  static WindowsRasApi api;
  return &api;
}

}  // namespace

RasEngine::RasEngine() : RasEngine(SystemRasApi(), nullptr) {}

RasEngine::RasEngine(RasApi* api, RouteApi* route_api)
    : api_(api == nullptr ? SystemRasApi() : api),
      route_policy_(route_api) {}

RasEngine::~RasEngine() {
  std::wstring ignored;
  DWORD ignored_code = ERROR_SUCCESS;
  Disconnect(&ignored, &ignored_code);
}

bool RasEngine::ConfigureEntry(const RasConnectConfig& config,
                               std::wstring* error, DWORD* error_code) {
  RASENTRYW entry{};
  entry.dwSize = sizeof(entry);
  entry.dwfOptions = RASEO_RequireEncryptedPw | RASEO_RequireDataEncryption;
  entry.dwfOptions2 = RASEO2_Internet;
  if (!config.ipv4 && !config.ipv6) {
    *error_code = ERROR_INVALID_PARAMETER;
    *error = L"At least one address family must be enabled.";
    return false;
  }
  if (config.tunnel_mode == L"full" || config.tunnel_mode == L"bypass") {
    if (config.ipv4) entry.dwfOptions |= RASEO_RemoteDefaultGateway;
    if (config.ipv6) entry.dwfOptions2 |= RASEO2_IPv6RemoteDefaultGateway;
  } else if (config.tunnel_mode != L"split") {
    *error_code = ERROR_INVALID_PARAMETER;
    *error = L"The requested routing mode is invalid.";
    return false;
  }
  entry.dwfNetProtocols = 0;
  if (config.ipv4) entry.dwfNetProtocols |= RASNP_Ip;
  if (config.ipv6) entry.dwfNetProtocols |= RASNP_Ipv6;
  entry.dwFramingProtocol = RASFP_Ppp;
  entry.dwType = RASET_Vpn;
  entry.dwEncryptionType = ET_Require;
  Copy(entry.szLocalPhoneNumber, std::size(entry.szLocalPhoneNumber),
       config.server);
  Copy(entry.szDeviceType, std::size(entry.szDeviceType), RASDT_Vpn);

  if (config.protocol == L"ikev2") {
    entry.dwVpnStrategy = kVpnStrategyIkev2Only;
    entry.dwfOptions |= RASEO_RequireEAP;
  } else if (config.protocol == L"sstp") {
    entry.dwVpnStrategy = kVpnStrategySstpOnly;
    entry.dwfOptions |= RASEO_RequireMsCHAP2;
  } else if (config.protocol == L"l2tpIpsec") {
    if (config.pre_shared_key.empty()) {
      *error_code = ERROR_INVALID_PARAMETER;
      *error = L"An L2TP/IPsec pre-shared key is required.";
      return false;
    }
    entry.dwVpnStrategy = VS_L2tpOnly;
    entry.dwfOptions |= RASEO_RequireMsCHAP2;
    entry.dwfOptions2 |= RASEO2_UsePreSharedKey;
  } else {
    *error_code = ERROR_NOT_SUPPORTED;
    *error = L"The requested protocol is not a Windows RAS backend.";
    return false;
  }

  entry_name_ = StableEntryName(config.profile_id);
  DWORD result = api_->ValidateEntryName(entry_name_.c_str());
  if (result != ERROR_SUCCESS && result != ERROR_ALREADY_EXISTS) {
    *error_code = result;
    *error = ErrorMessage(result);
    entry_name_.clear();
    return false;
  }
  result = api_->SetEntryProperties(entry_name_.c_str(), &entry);
  if (result != ERROR_SUCCESS) {
    *error_code = result;
    *error = ErrorMessage(result);
    AppendCleanupFailure(error);
    return false;
  }

  RASCREDENTIALSW credentials{};
  credentials.dwSize = sizeof(credentials);
  credentials.dwMask = RASCM_UserName | RASCM_Password;
  Copy(credentials.szUserName, std::size(credentials.szUserName),
       config.username);
  Copy(credentials.szPassword, std::size(credentials.szPassword),
       config.password);
  result = api_->SetCredentials(entry_name_.c_str(), &credentials);
  SecureZeroMemory(credentials.szPassword, sizeof(credentials.szPassword));
  if (result != ERROR_SUCCESS) {
    *error_code = result;
    *error = ErrorMessage(result);
    AppendCleanupFailure(error);
    return false;
  }

  if (config.protocol == L"l2tpIpsec") {
    RASCREDENTIALSW psk{};
    psk.dwSize = sizeof(psk);
    psk.dwMask = RASCM_PreSharedKey;
    Copy(psk.szPassword, std::size(psk.szPassword), config.pre_shared_key);
    result = api_->SetCredentials(entry_name_.c_str(), &psk);
    SecureZeroMemory(psk.szPassword, sizeof(psk.szPassword));
    if (result != ERROR_SUCCESS) {
      *error_code = result;
      *error = ErrorMessage(result);
      AppendCleanupFailure(error);
      return false;
    }
  }
  return true;
}

bool RasEngine::Connect(const RasConnectConfig& config, std::wstring* error,
                        DWORD* error_code) {
  std::lock_guard<std::recursive_mutex> lock(mutex_);
  if (connection_ != nullptr || connected_) {
    *error_code = ERROR_ALREADY_EXISTS;
    *error = L"A RAS connection is already active or awaiting cleanup.";
    return false;
  }
  reconnect_ready_ = false;
  reconnect_route_rules_.clear();
  if (!entry_name_.empty() && !DeleteEphemeralEntry(error, error_code)) {
    return false;
  }
  if (!route_policy_.Prepare(config.route_rules, error, error_code)) {
    return false;
  }
  if ((!config.ipv4 && route_policy_.has_prepared_family(AF_INET)) ||
      (!config.ipv6 && route_policy_.has_prepared_family(AF_INET6))) {
    std::wstring ignored;
    DWORD ignored_code = ERROR_SUCCESS;
    route_policy_.Cleanup(&ignored, &ignored_code);
    *error_code = ERROR_INVALID_PARAMETER;
    *error = L"A route rule targets an address family disabled by network settings.";
    return false;
  }
  if (!ConfigureEntry(config, error, error_code)) {
    std::wstring ignored;
    DWORD ignored_code = ERROR_SUCCESS;
    route_policy_.Cleanup(&ignored, &ignored_code);
    return false;
  }

  RASDIALPARAMSW parameters{};
  parameters.dwSize = sizeof(parameters);
  Copy(parameters.szEntryName, std::size(parameters.szEntryName), entry_name_);
  Copy(parameters.szUserName, std::size(parameters.szUserName), config.username);
  Copy(parameters.szPassword, std::size(parameters.szPassword), config.password);

  // A null notifier makes RasDial synchronous. Success is returned only after
  // RAS has authenticated and established the tunnel.
  const DWORD result = api_->Dial(&parameters, &connection_);
  SecureZeroMemory(parameters.szPassword, sizeof(parameters.szPassword));
  if (result != ERROR_SUCCESS) {
    const std::wstring primary_error = ErrorMessage(result);
    std::wstring cleanup_error;
    DWORD cleanup_code = ERROR_SUCCESS;
    if (connection_ != nullptr) {
      if (!DisconnectLocked(&cleanup_error, &cleanup_code)) {
        cleanup_error = L" Cleanup also failed: " + cleanup_error;
      } else {
        cleanup_error.clear();
      }
    } else if (!route_policy_.Cleanup(&cleanup_error, &cleanup_code) ||
               !DeleteEphemeralEntry(&cleanup_error, &cleanup_code)) {
      cleanup_error = L" Cleanup also failed: " + cleanup_error;
    } else {
      cleanup_error.clear();
    }
    connected_ = false;
    *error_code = result;
    *error = primary_error + cleanup_error;
    return false;
  }

  RASCONNSTATUSW status{};
  status.dwSize = sizeof(status);
  const DWORD status_result = api_->GetConnectStatus(connection_, &status);
  if (status_result != ERROR_SUCCESS || status.rasconnstate != RASCS_Connected) {
    const DWORD primary_code = status_result == ERROR_SUCCESS
                                   ? ERROR_NO_CONNECTION
                                   : status_result;
    const std::wstring primary_error = ErrorMessage(primary_code);
    std::wstring cleanup_error;
    DWORD cleanup_code = ERROR_SUCCESS;
    if (!DisconnectLocked(&cleanup_error, &cleanup_code)) {
      cleanup_error = L" Cleanup also failed: " + cleanup_error;
    } else {
      cleanup_error.clear();
    }
    *error_code = primary_code;
    *error = primary_error + cleanup_error;
    return false;
  }
  if (!route_policy_.Apply(connection_, error, error_code)) {
    const DWORD primary_code = *error_code;
    const std::wstring primary_error = *error;
    std::wstring cleanup_error;
    DWORD cleanup_code = ERROR_SUCCESS;
    if (!DisconnectLocked(&cleanup_error, &cleanup_code)) {
      cleanup_error = L" Cleanup also failed: " + cleanup_error;
    } else {
      cleanup_error.clear();
    }
    *error_code = primary_code;
    *error = primary_error + cleanup_error;
    return false;
  }

  reconnect_route_rules_ = config.route_rules;
  reconnect_ready_ = true;
  connected_ = true;
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

bool RasEngine::Reconnect(std::wstring* error, DWORD* error_code) {
  std::lock_guard<std::recursive_mutex> lock(mutex_);
  if (!reconnect_ready_ || entry_name_.empty()) {
    *error_code = ERROR_NO_CONNECTION;
    *error = L"No recoverable RAS connection is available.";
    return false;
  }
  if (!DisconnectConnectionPreservingEntry(error, error_code)) return false;
  if (!route_policy_.Prepare(reconnect_route_rules_, error, error_code)) {
    return false;
  }

  RASDIALPARAMSW parameters{};
  parameters.dwSize = sizeof(parameters);
  Copy(parameters.szEntryName, std::size(parameters.szEntryName), entry_name_);
  // Username/password/PSK remain in the Windows-managed ephemeral phonebook
  // entry. Recovery never retains or recreates plaintext process buffers.
  DWORD result = api_->Dial(&parameters, &connection_);
  if (result != ERROR_SUCCESS) {
    const std::wstring primary_error = ErrorMessage(result);
    std::wstring cleanup_error;
    DWORD cleanup_code = ERROR_SUCCESS;
    if (!DisconnectConnectionPreservingEntry(&cleanup_error, &cleanup_code)) {
      cleanup_error = L" Cleanup also failed: " + cleanup_error;
    } else {
      cleanup_error.clear();
    }
    *error_code = result;
    *error = primary_error + cleanup_error;
    return false;
  }

  RASCONNSTATUSW status{};
  status.dwSize = sizeof(status);
  const DWORD status_result = api_->GetConnectStatus(connection_, &status);
  if (status_result != ERROR_SUCCESS || status.rasconnstate != RASCS_Connected) {
    const DWORD primary_code = status_result == ERROR_SUCCESS
                                   ? ERROR_NO_CONNECTION
                                   : status_result;
    const std::wstring primary_error = ErrorMessage(primary_code);
    std::wstring cleanup_error;
    DWORD cleanup_code = ERROR_SUCCESS;
    if (!DisconnectConnectionPreservingEntry(&cleanup_error, &cleanup_code)) {
      cleanup_error = L" Cleanup also failed: " + cleanup_error;
    } else {
      cleanup_error.clear();
    }
    *error_code = primary_code;
    *error = primary_error + cleanup_error;
    return false;
  }
  if (!route_policy_.Apply(connection_, error, error_code)) {
    const DWORD primary_code = *error_code;
    const std::wstring primary_error = *error;
    std::wstring cleanup_error;
    DWORD cleanup_code = ERROR_SUCCESS;
    if (!DisconnectConnectionPreservingEntry(&cleanup_error, &cleanup_code)) {
      cleanup_error = L" Cleanup also failed: " + cleanup_error;
    } else {
      cleanup_error.clear();
    }
    *error_code = primary_code;
    *error = primary_error + cleanup_error;
    return false;
  }

  connected_ = true;
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

bool RasEngine::Disconnect(std::wstring* error, DWORD* error_code) {
  std::lock_guard<std::recursive_mutex> lock(mutex_);
  return DisconnectLocked(error, error_code);
}

bool RasEngine::DisconnectConnectionPreservingEntry(
    std::wstring* error, DWORD* error_code) {
  if (!route_policy_.Cleanup(error, error_code)) return false;
  if (connection_ != nullptr) {
    const DWORD result = api_->HangUp(connection_);
    const bool disconnected = result == ERROR_NO_CONNECTION ||
                              result == ERROR_INVALID_HANDLE;
    if (result != ERROR_SUCCESS && !disconnected) {
      *error_code = result;
      *error = ErrorMessage(result);
      return false;
    }
    if (!disconnected && !WaitForDisconnected(connection_, error, error_code)) {
      return false;
    }
    connection_ = nullptr;
  }
  connected_ = false;
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

bool RasEngine::DisconnectLocked(std::wstring* error, DWORD* error_code) {
  if (!DisconnectConnectionPreservingEntry(error, error_code)) return false;
  if (!DeleteEphemeralEntry(error, error_code)) return false;
  reconnect_ready_ = false;
  reconnect_route_rules_.clear();
  return true;
}

bool RasEngine::RecoverOwnedState(std::wstring* error, DWORD* error_code) {
  std::lock_guard<std::recursive_mutex> lock(mutex_);
  if (connection_ != nullptr || connected_) {
    *error_code = ERROR_ALREADY_EXISTS;
    *error = L"Cannot recover stale RAS state while this engine is active.";
    return false;
  }
  reconnect_ready_ = false;
  reconnect_route_rules_.clear();
  if (!route_policy_.Recover(error, error_code)) return false;

  std::vector<RasConnectionInfo> connections;
  DWORD result = api_->EnumerateConnections(&connections);
  if (result != ERROR_SUCCESS) {
    *error_code = result;
    *error = ErrorMessage(result);
    return false;
  }
  for (const auto& connection : connections) {
    if (connection.entry_name.rfind(L"ESMAIRO-V-", 0) != 0) continue;
    result = api_->HangUp(connection.handle);
    if (result != ERROR_SUCCESS && result != ERROR_NO_CONNECTION) {
      *error_code = result;
      *error = ErrorMessage(result);
      return false;
    }
    if (result == ERROR_SUCCESS &&
        !WaitForDisconnected(connection.handle, error, error_code)) {
      return false;
    }
  }

  std::vector<std::wstring> entry_names;
  result = api_->EnumerateEntries(&entry_names);
  if (result != ERROR_SUCCESS) {
    *error_code = result;
    *error = ErrorMessage(result);
    return false;
  }
  for (const auto& entry_name : entry_names) {
    if (entry_name.rfind(L"ESMAIRO-V-", 0) != 0) continue;
    result = api_->DeleteEntry(entry_name.c_str());
    if (result != ERROR_SUCCESS &&
        result != ERROR_CANNOT_FIND_PHONEBOOK_ENTRY) {
      *error_code = result;
      *error = ErrorMessage(result);
      return false;
    }
  }
  entry_name_.clear();
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

bool RasEngine::WaitForDisconnected(HRASCONN connection, std::wstring* error,
                                    DWORD* error_code) {
  RASCONNSTATUSW status{};
  status.dwSize = sizeof(status);
  for (int attempt = 0; attempt < kDisconnectPollAttempts; ++attempt) {
    const DWORD result = api_->GetConnectStatus(connection, &status);
    if (result == ERROR_INVALID_HANDLE || result == ERROR_NO_CONNECTION ||
        (result == ERROR_SUCCESS &&
         status.rasconnstate == RASCS_Disconnected)) {
      return true;
    }
    if (result != ERROR_SUCCESS) {
      *error_code = result;
      *error = ErrorMessage(result);
      return false;
    }
    api_->SleepFor(kDisconnectPollDelayMs);
  }
  *error_code = ERROR_TIMEOUT;
  *error = L"Timed out waiting for Windows RAS to disconnect.";
  return false;
}

bool RasEngine::GetStats(RasTransferStats* stats, std::wstring* error,
                         DWORD* error_code) const {
  std::lock_guard<std::recursive_mutex> lock(mutex_);
  if (connection_ == nullptr) {
    *error_code = ERROR_NO_CONNECTION;
    *error = L"No RAS connection is active.";
    return false;
  }
  RAS_STATS native_stats{};
  native_stats.dwSize = sizeof(native_stats);
  const DWORD result = api_->GetConnectionStatistics(connection_, &native_stats);
  if (result != ERROR_SUCCESS) {
    *error_code = result;
    *error = ErrorMessage(result);
    return false;
  }
  stats->received = native_stats.dwBytesRcved;
  stats->sent = native_stats.dwBytesXmited;
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

bool RasEngine::IdentifyTunnelInterface(std::wstring* error,
                                        DWORD* error_code) {
  std::lock_guard<std::recursive_mutex> lock(mutex_);
  if (connection_ == nullptr || !connected_) {
    *error_code = ERROR_NO_CONNECTION;
    *error = L"No connected RAS tunnel is available for interface discovery.";
    return false;
  }
  if (route_policy_.tunnel_interface_luid() != 0) {
    *error_code = ERROR_SUCCESS;
    error->clear();
    return true;
  }
  return route_policy_.IdentifyTunnel(connection_, error, error_code);
}

uint64_t RasEngine::tunnel_interface_luid() const {
  std::lock_guard<std::recursive_mutex> lock(mutex_);
  return route_policy_.tunnel_interface_luid();
}

std::vector<ResolvedPrefix> RasEngine::route_prefixes(
    RouteChoice choice) const {
  std::lock_guard<std::recursive_mutex> lock(mutex_);
  return route_policy_.prepared_prefixes(choice);
}

bool RasEngine::DeleteEphemeralEntry(std::wstring* error, DWORD* error_code) {
  if (entry_name_.empty()) {
    *error_code = ERROR_SUCCESS;
    error->clear();
    return true;
  }
  const DWORD result = api_->DeleteEntry(entry_name_.c_str());
  if (result != ERROR_SUCCESS &&
      result != ERROR_CANNOT_FIND_PHONEBOOK_ENTRY) {
    *error_code = result;
    *error = ErrorMessage(result);
    return false;
  }
  entry_name_.clear();
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

void RasEngine::AppendCleanupFailure(std::wstring* error) {
  std::wstring cleanup_error;
  DWORD cleanup_code = ERROR_SUCCESS;
  if (!DeleteEphemeralEntry(&cleanup_error, &cleanup_code)) {
    *error += L" Cleanup also failed: " + cleanup_error;
  }
}

std::wstring RasEngine::ErrorMessage(DWORD code) {
  wchar_t buffer[512]{};
  if (RasGetErrorStringW(code, buffer, static_cast<DWORD>(std::size(buffer))) ==
      ERROR_SUCCESS) {
    return buffer;
  }
  return L"Windows RAS error " + std::to_wstring(code);
}

}  // namespace esmairo
