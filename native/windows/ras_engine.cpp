#include "ras_engine.h"

#include <raserror.h>
#include <strsafe.h>

#include <algorithm>
#include <iterator>

namespace esmairo {
namespace {

// These strategies are available in the Windows 10 SDK but older compatibility
// headers do not always declare the names.
constexpr DWORD kVpnStrategySstpOnly = 5;
constexpr DWORD kVpnStrategyIkev2Only = 7;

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

}  // namespace

RasEngine::~RasEngine() {
  std::wstring ignored;
  DWORD ignored_code = ERROR_SUCCESS;
  Disconnect(&ignored, &ignored_code);
}

bool RasEngine::ConfigureEntry(const RasConnectConfig& config,
                               std::wstring* error, DWORD* error_code) {
  entry_name_ = StableEntryName(config.profile_id);
  RASENTRYW entry{};
  entry.dwSize = sizeof(entry);
  entry.dwfOptions = RASEO_RemoteDefaultGateway | RASEO_RequireEncryptedPw |
                     RASEO_RequireDataEncryption;
  entry.dwfOptions2 = RASEO2_Internet;
  entry.dwfNetProtocols = RASNP_Ip;
  entry.dwFramingProtocol = RASFP_Ppp;
  entry.dwType = RASET_Vpn;
  entry.dwEncryptionType = ET_Require;
  Copy(entry.szLocalPhoneNumber, std::size(entry.szLocalPhoneNumber),
       config.server);
  Copy(entry.szDeviceType, std::size(entry.szDeviceType), RASDT_Vpn);

  if (config.protocol == L"ikev2") {
    entry.dwVpnStrategy = kVpnStrategyIkev2Only;
  } else if (config.protocol == L"sstp") {
    entry.dwVpnStrategy = kVpnStrategySstpOnly;
  } else if (config.protocol == L"l2tpIpsec") {
    entry.dwVpnStrategy = VS_L2tpOnly;
    if (!config.pre_shared_key.empty()) {
      entry.dwfOptions2 |= RASEO2_UsePreSharedKey;
    }
  } else {
    *error_code = ERROR_NOT_SUPPORTED;
    *error = L"The requested protocol is not a Windows RAS backend.";
    return false;
  }

  DWORD result = RasValidateEntryNameW(nullptr, entry_name_.c_str());
  if (result != ERROR_SUCCESS && result != ERROR_ALREADY_EXISTS) {
    *error_code = result;
    *error = ErrorMessage(result);
    return false;
  }
  result = RasSetEntryPropertiesW(nullptr, entry_name_.c_str(), &entry,
                                  sizeof(entry), nullptr, 0);
  if (result != ERROR_SUCCESS) {
    *error_code = result;
    *error = ErrorMessage(result);
    return false;
  }

  RASCREDENTIALSW credentials{};
  credentials.dwSize = sizeof(credentials);
  credentials.dwMask = RASCM_UserName | RASCM_Password;
  Copy(credentials.szUserName, std::size(credentials.szUserName),
       config.username);
  Copy(credentials.szPassword, std::size(credentials.szPassword),
       config.password);
  result = RasSetCredentialsW(nullptr, entry_name_.c_str(), &credentials, FALSE);
  SecureZeroMemory(credentials.szPassword, sizeof(credentials.szPassword));
  if (result != ERROR_SUCCESS) {
    *error_code = result;
    *error = ErrorMessage(result);
    DeleteEphemeralEntry();
    return false;
  }

  if (!config.pre_shared_key.empty()) {
    RASCREDENTIALSW psk{};
    psk.dwSize = sizeof(psk);
    psk.dwMask = RASCM_PreSharedKey;
    Copy(psk.szPassword, std::size(psk.szPassword), config.pre_shared_key);
    result = RasSetCredentialsW(nullptr, entry_name_.c_str(), &psk, FALSE);
    SecureZeroMemory(psk.szPassword, sizeof(psk.szPassword));
    if (result != ERROR_SUCCESS) {
      *error_code = result;
      *error = ErrorMessage(result);
      DeleteEphemeralEntry();
      return false;
    }
  }
  return true;
}

bool RasEngine::Connect(const RasConnectConfig& config, std::wstring* error,
                        DWORD* error_code) {
  if (connection_ != nullptr) {
    *error_code = ERROR_ALREADY_EXISTS;
    *error = L"A RAS connection is already active.";
    return false;
  }
  if (!ConfigureEntry(config, error, error_code)) return false;

  RASDIALPARAMSW parameters{};
  parameters.dwSize = sizeof(parameters);
  Copy(parameters.szEntryName, std::size(parameters.szEntryName), entry_name_);
  Copy(parameters.szUserName, std::size(parameters.szUserName), config.username);
  Copy(parameters.szPassword, std::size(parameters.szPassword), config.password);

  // A null notifier makes RasDial synchronous. This guarantees that success is
  // returned only after RAS has authenticated and established the tunnel.
  const DWORD result = RasDialW(nullptr, nullptr, &parameters, 0, nullptr,
                                &connection_);
  SecureZeroMemory(parameters.szPassword, sizeof(parameters.szPassword));
  if (result != ERROR_SUCCESS) {
    connection_ = nullptr;
    *error_code = result;
    *error = ErrorMessage(result);
    DeleteEphemeralEntry();
    return false;
  }

  RASCONNSTATUSW status{};
  status.dwSize = sizeof(status);
  const DWORD status_result = RasGetConnectStatusW(connection_, &status);
  if (status_result != ERROR_SUCCESS || status.rasconnstate != RASCS_Connected) {
    *error_code = status_result == ERROR_SUCCESS ? ERROR_NO_CONNECTION
                                                 : status_result;
    *error = ErrorMessage(*error_code);
    std::wstring ignored;
    DWORD ignored_code = ERROR_SUCCESS;
    Disconnect(&ignored, &ignored_code);
    return false;
  }
  connected_ = true;
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

bool RasEngine::Disconnect(std::wstring* error, DWORD* error_code) {
  connected_ = false;
  if (connection_ != nullptr) {
    DWORD result = RasHangUpW(connection_);
    if (result != ERROR_SUCCESS && result != ERROR_NO_CONNECTION) {
      *error_code = result;
      *error = ErrorMessage(result);
      return false;
    }
    RASCONNSTATUSW status{};
    status.dwSize = sizeof(status);
    for (int attempt = 0; attempt < 100; ++attempt) {
      result = RasGetConnectStatusW(connection_, &status);
      if (result == ERROR_INVALID_HANDLE || result == ERROR_NO_CONNECTION ||
          status.rasconnstate == RASCS_Disconnected) {
        break;
      }
      Sleep(50);
    }
    connection_ = nullptr;
  }
  DeleteEphemeralEntry();
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

bool RasEngine::GetStats(RasTransferStats* stats, std::wstring* error) const {
  if (connection_ == nullptr) {
    *error = L"No RAS connection is active.";
    return false;
  }
  RAS_STATS native_stats{};
  native_stats.dwSize = sizeof(native_stats);
  const DWORD result = RasGetConnectionStatistics(connection_, &native_stats);
  if (result != ERROR_SUCCESS) {
    *error = ErrorMessage(result);
    return false;
  }
  stats->received = native_stats.dwBytesRcved;
  stats->sent = native_stats.dwBytesXmited;
  error->clear();
  return true;
}

void RasEngine::DeleteEphemeralEntry() {
  if (!entry_name_.empty()) {
    RasDeleteEntryW(nullptr, entry_name_.c_str());
    entry_name_.clear();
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
