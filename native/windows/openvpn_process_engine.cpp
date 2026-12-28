#include <winsock2.h>

#include "openvpn_process_engine.h"

#include <accctrl.h>
#include <aclapi.h>
#include <raserror.h>
#include <ws2def.h>
#include <ws2ipdef.h>
#include <iphlpapi.h>
#include <sddl.h>
#include <shlwapi.h>
#include <ws2tcpip.h>

#include <algorithm>
#include <array>
#include <cctype>
#include <cstring>
#include <iterator>
#include <vector>

namespace esmairo {
namespace {

constexpr DWORD kConnectDeadlineMs = 75000;
constexpr DWORD kDisconnectDeadlineMs = 15000;
constexpr DWORD kDnsProbeTimeoutMs = 5000;

std::wstring ParentDirectory(const std::wstring& path) {
  const size_t separator = path.find_last_of(L"\\/");
  return separator == std::wstring::npos ? std::wstring()
                                        : path.substr(0, separator);
}

bool FileExists(const std::wstring& path) {
  const DWORD attributes = GetFileAttributesW(path.c_str());
  return attributes != INVALID_FILE_ATTRIBUTES &&
         (attributes & FILE_ATTRIBUTE_DIRECTORY) == 0;
}

std::wstring Environment(const wchar_t* name) {
  const DWORD length = GetEnvironmentVariableW(name, nullptr, 0);
  if (length == 0) return {};
  std::wstring value(length, L'\0');
  const DWORD copied = GetEnvironmentVariableW(name, value.data(), length);
  if (copied == 0 || copied >= length) return {};
  value.resize(copied);
  return value;
}

std::wstring ModuleDirectory() {
  std::vector<wchar_t> path(MAX_PATH);
  for (;;) {
    const DWORD copied = GetModuleFileNameW(
        nullptr, path.data(), static_cast<DWORD>(path.size()));
    if (copied == 0) return {};
    if (copied < path.size() - 1) {
      return ParentDirectory(std::wstring(path.data(), copied));
    }
    path.resize(path.size() * 2);
  }
}

bool ReadProductVersion(const std::wstring& path, DWORD* major, DWORD* minor,
                        std::wstring* version) {
  DWORD ignored = 0;
  const DWORD size = GetFileVersionInfoSizeW(path.c_str(), &ignored);
  if (size == 0) return false;
  std::vector<unsigned char> bytes(size);
  if (!GetFileVersionInfoW(path.c_str(), 0, size, bytes.data())) return false;
  VS_FIXEDFILEINFO* info = nullptr;
  UINT info_size = 0;
  if (!VerQueryValueW(bytes.data(), L"\\", reinterpret_cast<void**>(&info),
                      &info_size) ||
      info == nullptr || info_size < sizeof(VS_FIXEDFILEINFO)) {
    return false;
  }
  *major = HIWORD(info->dwFileVersionMS);
  *minor = LOWORD(info->dwFileVersionMS);
  const DWORD patch = HIWORD(info->dwFileVersionLS);
  const DWORD build = LOWORD(info->dwFileVersionLS);
  *version = std::to_wstring(*major) + L"." + std::to_wstring(*minor) +
             L"." + std::to_wstring(patch) + L"." +
             std::to_wstring(build);
  return true;
}

std::wstring WindowsError(DWORD code) {
  wchar_t* buffer = nullptr;
  const DWORD length = FormatMessageW(
      FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM |
          FORMAT_MESSAGE_IGNORE_INSERTS,
      nullptr, code, 0, reinterpret_cast<wchar_t*>(&buffer), 0, nullptr);
  std::wstring message = length == 0 || buffer == nullptr
                             ? L"Windows error " + std::to_wstring(code)
                             : std::wstring(buffer, length);
  if (buffer != nullptr) LocalFree(buffer);
  while (!message.empty() &&
         (message.back() == L'\r' || message.back() == L'\n' ||
          message.back() == L' ')) {
    message.pop_back();
  }
  return message;
}

bool ApplyPrivateAcl(const std::wstring& path, std::wstring* error,
                     DWORD* error_code) {
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) {
    *error_code = GetLastError();
    *error = L"Could not inspect the current user token: " +
             WindowsError(*error_code);
    return false;
  }
  DWORD token_size = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &token_size);
  std::vector<unsigned char> token_bytes(token_size);
  if (!GetTokenInformation(token, TokenUser, token_bytes.data(), token_size,
                           &token_size)) {
    *error_code = GetLastError();
    *error = L"Could not read the current user SID: " +
             WindowsError(*error_code);
    CloseHandle(token);
    return false;
  }
  CloseHandle(token);
  const auto* token_user =
      reinterpret_cast<const TOKEN_USER*>(token_bytes.data());

  std::array<unsigned char, SECURITY_MAX_SID_SIZE> system_sid{};
  std::array<unsigned char, SECURITY_MAX_SID_SIZE> admin_sid{};
  DWORD system_size = static_cast<DWORD>(system_sid.size());
  DWORD admin_size = static_cast<DWORD>(admin_sid.size());
  if (!CreateWellKnownSid(WinLocalSystemSid, nullptr, system_sid.data(),
                          &system_size) ||
      !CreateWellKnownSid(WinBuiltinAdministratorsSid, nullptr,
                          admin_sid.data(), &admin_size)) {
    *error_code = GetLastError();
    *error = L"Could not create secure runtime ACL SIDs: " +
             WindowsError(*error_code);
    return false;
  }

  std::array<EXPLICIT_ACCESSW, 3> access{};
  const std::array<PSID, 3> sids{
      token_user->User.Sid,
      reinterpret_cast<PSID>(system_sid.data()),
      reinterpret_cast<PSID>(admin_sid.data()),
  };
  for (size_t index = 0; index < access.size(); ++index) {
    access[index].grfAccessPermissions = GENERIC_ALL;
    access[index].grfAccessMode = SET_ACCESS;
    access[index].grfInheritance = SUB_CONTAINERS_AND_OBJECTS_INHERIT;
    access[index].Trustee.TrusteeForm = TRUSTEE_IS_SID;
    access[index].Trustee.TrusteeType =
        index == 0 ? TRUSTEE_IS_USER : TRUSTEE_IS_WELL_KNOWN_GROUP;
    access[index].Trustee.ptstrName = reinterpret_cast<wchar_t*>(sids[index]);
  }
  PACL acl = nullptr;
  DWORD result = SetEntriesInAclW(static_cast<ULONG>(access.size()),
                                  access.data(), nullptr, &acl);
  if (result == ERROR_SUCCESS) {
    result = SetNamedSecurityInfoW(
        const_cast<wchar_t*>(path.c_str()), SE_FILE_OBJECT,
        DACL_SECURITY_INFORMATION | PROTECTED_DACL_SECURITY_INFORMATION,
        nullptr, nullptr, acl, nullptr);
  }
  if (acl != nullptr) LocalFree(acl);
  if (result != ERROR_SUCCESS) {
    *error_code = result;
    *error = L"Could not protect the OpenVPN runtime path: " +
             WindowsError(result);
    return false;
  }
  return true;
}

bool WritePrivateFile(const std::wstring& path, const std::string& contents,
                      std::wstring* error, DWORD* error_code) {
  HANDLE file = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW,
                            FILE_ATTRIBUTE_TEMPORARY, nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    *error_code = GetLastError();
    *error = L"Could not create the protected OpenVPN profile: " +
             WindowsError(*error_code);
    return false;
  }
  DWORD written = 0;
  const bool ok = contents.size() <= MAXDWORD &&
                  WriteFile(file, contents.data(),
                            static_cast<DWORD>(contents.size()), &written,
                            nullptr) &&
                  written == contents.size() && FlushFileBuffers(file);
  if (!ok) {
    *error_code = GetLastError();
    *error = L"Could not write the protected OpenVPN profile: " +
             WindowsError(*error_code);
  }
  CloseHandle(file);
  if (!ok) {
    DeleteFileW(path.c_str());
    return false;
  }
  return ApplyPrivateAcl(path, error, error_code);
}

void SecureDelete(const std::wstring& path) {
  HANDLE file = CreateFileW(path.c_str(), GENERIC_WRITE | GENERIC_READ, 0,
                            nullptr, OPEN_EXISTING,
                            FILE_ATTRIBUTE_TEMPORARY, nullptr);
  if (file != INVALID_HANDLE_VALUE) {
    LARGE_INTEGER size{};
    if (GetFileSizeEx(file, &size) && size.QuadPart > 0) {
      std::array<unsigned char, 4096> zeros{};
      LARGE_INTEGER start{};
      SetFilePointerEx(file, start, nullptr, FILE_BEGIN);
      LONGLONG remaining = size.QuadPart;
      while (remaining > 0) {
        const DWORD amount = static_cast<DWORD>(
            std::min<LONGLONG>(remaining, zeros.size()));
        DWORD written = 0;
        if (!WriteFile(file, zeros.data(), amount, &written, nullptr) ||
            written != amount) {
          break;
        }
        remaining -= amount;
      }
      FlushFileBuffers(file);
    }
    CloseHandle(file);
  }
  DeleteFileW(path.c_str());
}

std::string Lower(std::string value) {
  std::transform(value.begin(), value.end(), value.begin(),
                 [](unsigned char character) {
                   return static_cast<char>(std::tolower(character));
                 });
  return value;
}

std::wstring Lower(std::wstring value) {
  std::transform(value.begin(), value.end(), value.begin(),
                 [](wchar_t character) {
                   return static_cast<wchar_t>(towlower(character));
                 });
  return value;
}

bool IsOpenVpnAdapter(const IP_ADAPTER_ADDRESSES* adapter) {
  std::wstring name = adapter->FriendlyName == nullptr
                          ? std::wstring()
                          : Lower(adapter->FriendlyName);
  std::wstring description = adapter->Description == nullptr
                                 ? std::wstring()
                                 : Lower(adapter->Description);
  const std::array<const wchar_t*, 5> markers{
      L"openvpn", L"tap-windows", L"wintun", L"data channel offload",
      L"ovpn-dco"};
  return std::any_of(markers.begin(), markers.end(),
                     [&](const wchar_t* marker) {
                       return name.find(marker) != std::wstring::npos ||
                              description.find(marker) != std::wstring::npos;
                     });
}

bool Adapters(std::vector<unsigned char>* storage,
              IP_ADAPTER_ADDRESSES** adapters, DWORD* error_code) {
  ULONG size = 16 * 1024;
  storage->resize(size);
  for (int attempt = 0; attempt < 3; ++attempt) {
    auto* value =
        reinterpret_cast<IP_ADAPTER_ADDRESSES*>(storage->data());
    const DWORD result = GetAdaptersAddresses(
        AF_UNSPEC, GAA_FLAG_INCLUDE_PREFIX, nullptr, value, &size);
    if (result == ERROR_SUCCESS) {
      *adapters = value;
      *error_code = ERROR_SUCCESS;
      return true;
    }
    if (result != ERROR_BUFFER_OVERFLOW) {
      *error_code = result;
      return false;
    }
    storage->resize(size);
  }
  *error_code = ERROR_BUFFER_OVERFLOW;
  return false;
}

bool SameFamily(const SOCKADDR* left, const SOCKADDR* right) {
  return left != nullptr && right != nullptr &&
         left->sa_family == right->sa_family &&
         (left->sa_family == AF_INET || left->sa_family == AF_INET6);
}

class WinsockSession {
 public:
  WinsockSession() : result_(WSAStartup(MAKEWORD(2, 2), &data_)) {}
  ~WinsockSession() {
    if (result_ == 0) WSACleanup();
  }
  bool ready() const { return result_ == 0; }

 private:
  WSAData data_{};
  int result_;
};

bool ProbeDns(const IP_ADAPTER_ADDRESSES* adapter) {
  WinsockSession winsock;
  if (!winsock.ready()) return false;
  const IP_ADAPTER_UNICAST_ADDRESS* unicast = adapter->FirstUnicastAddress;
  const IP_ADAPTER_DNS_SERVER_ADDRESS* dns = adapter->FirstDnsServerAddress;
  while (unicast != nullptr && dns != nullptr &&
         !SameFamily(unicast->Address.lpSockaddr, dns->Address.lpSockaddr)) {
    if (unicast->Next != nullptr) {
      unicast = unicast->Next;
    } else {
      dns = dns->Next;
      unicast = adapter->FirstUnicastAddress;
    }
  }
  if (unicast == nullptr || dns == nullptr) return false;
  const int family = unicast->Address.lpSockaddr->sa_family;
  SOCKET socket_handle = socket(family, SOCK_DGRAM, IPPROTO_UDP);
  if (socket_handle == INVALID_SOCKET) return false;
  const DWORD timeout = kDnsProbeTimeoutMs;
  setsockopt(socket_handle, SOL_SOCKET, SO_RCVTIMEO,
             reinterpret_cast<const char*>(&timeout), sizeof(timeout));

  SOCKADDR_STORAGE local{};
  std::memcpy(&local, unicast->Address.lpSockaddr,
              unicast->Address.iSockaddrLength);
  if (family == AF_INET) {
    reinterpret_cast<SOCKADDR_IN*>(&local)->sin_port = 0;
  } else {
    reinterpret_cast<SOCKADDR_IN6*>(&local)->sin6_port = 0;
  }
  if (bind(socket_handle, reinterpret_cast<SOCKADDR*>(&local),
           unicast->Address.iSockaddrLength) == SOCKET_ERROR) {
    closesocket(socket_handle);
    return false;
  }

  SOCKADDR_STORAGE destination{};
  std::memcpy(&destination, dns->Address.lpSockaddr,
              dns->Address.iSockaddrLength);
  if (family == AF_INET) {
    reinterpret_cast<SOCKADDR_IN*>(&destination)->sin_port = htons(53);
  } else {
    reinterpret_cast<SOCKADDR_IN6*>(&destination)->sin6_port = htons(53);
  }
  const uint16_t id = static_cast<uint16_t>(GetTickCount64() & 0xffff);
  std::array<unsigned char, 17> query{
      static_cast<unsigned char>(id >> 8), static_cast<unsigned char>(id),
      0x01, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00,
      0x00, 0x00, 0x00,  // DNS header: one question
      0x00,              // root name
      0x00, 0x02,        // NS
      0x00, 0x01};       // IN
  const int sent = sendto(
      socket_handle, reinterpret_cast<const char*>(query.data()),
      static_cast<int>(query.size()), 0,
      reinterpret_cast<SOCKADDR*>(&destination),
      dns->Address.iSockaddrLength);
  std::array<unsigned char, 512> response{};
  const int received = sent == static_cast<int>(query.size())
                           ? recv(socket_handle,
                                  reinterpret_cast<char*>(response.data()),
                                  static_cast<int>(response.size()), 0)
                           : SOCKET_ERROR;
  closesocket(socket_handle);
  return received >= 12 && response[0] == query[0] &&
         response[1] == query[1] && (response[2] & 0x80) != 0;
}

void Wipe(std::string* value) {
  if (!value->empty()) SecureZeroMemory(value->data(), value->size());
  value->clear();
}

void WipeConfig(OpenVpnConnectConfig* config) {
  Wipe(&config->config_text);
  Wipe(&config->username);
  Wipe(&config->password);
  Wipe(&config->private_key);
  Wipe(&config->tls_auth_key);
  Wipe(&config->tls_crypt_key);
  Wipe(&config->pkcs12);
  config->auth_user_pass = false;
  config->has_private_key = false;
  config->has_tls_auth_key = false;
  config->has_tls_crypt_key = false;
  config->has_pkcs12 = false;
}

}  // namespace

OpenVpnProcessEngine::OpenVpnProcessEngine() {
  terminal_event_ = CreateEventW(nullptr, TRUE, FALSE, nullptr);
}

OpenVpnProcessEngine::~OpenVpnProcessEngine() {
  std::wstring ignored;
  DWORD ignored_code = ERROR_SUCCESS;
  Disconnect(&ignored, &ignored_code);
  if (terminal_event_ != nullptr) CloseHandle(terminal_event_);
}

bool OpenVpnProcessEngine::running() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return process_ != nullptr;
}

bool OpenVpnProcessEngine::Probe(std::wstring* executable,
                                 std::wstring* version,
                                 std::wstring* diagnostic) const {
  std::vector<std::wstring> candidates;
  const std::wstring module = ModuleDirectory();
  if (!module.empty()) {
    candidates.push_back(module + L"\\openvpn\\openvpn.exe");
    candidates.push_back(module + L"\\openvpn.exe");
  }
  const std::wstring program_files = Environment(L"ProgramFiles");
  const std::wstring program_files_x86 = Environment(L"ProgramFiles(x86)");
  if (!program_files.empty()) {
    candidates.push_back(program_files + L"\\OpenVPN\\bin\\openvpn.exe");
  }
  if (!program_files_x86.empty()) {
    candidates.push_back(program_files_x86 + L"\\OpenVPN\\bin\\openvpn.exe");
  }

  for (const auto& candidate : candidates) {
    if (!FileExists(candidate)) continue;
    DWORD major = 0;
    DWORD minor = 0;
    std::wstring detected;
    if (!ReadProductVersion(candidate, &major, &minor, &detected)) continue;
    if (major < 2 || (major == 2 && minor < 6)) continue;
    *executable = candidate;
    *version = detected;
    diagnostic->clear();
    return true;
  }
  executable->clear();
  version->clear();
  *diagnostic =
      L"OpenVPN Community 2.6 or newer was not found beside ESMAIRO V or in the protected OpenVPN Program Files directory.";
  return false;
}

bool OpenVpnProcessEngine::Connect(const OpenVpnConnectConfig& config,
                                   OpenVpnStageCallback stage_callback,
                                   std::wstring* error, DWORD* error_code) {
  std::unique_lock<std::mutex> lock(mutex_);
  if (process_ != nullptr || connected_) {
    *error_code = ERROR_ALREADY_EXISTS;
    *error = L"An OpenVPN process is already active.";
    return false;
  }
  WipeConfig(&last_config_);
  last_config_ = config;
  has_last_config_ = true;
  return StartConnectionUnderLock(config, std::move(stage_callback), lock,
                                  error, error_code);
}

bool OpenVpnProcessEngine::Reconnect(std::wstring* error, DWORD* error_code) {
  std::unique_lock<std::mutex> lock(mutex_);
  if (connected_) {
    *error_code = ERROR_ALREADY_EXISTS;
    *error = L"An OpenVPN tunnel is already active.";
    return false;
  }
  if (!has_last_config_) {
    *error_code = ERROR_INVALID_DATA;
    *error = L"No previous OpenVPN profile is available to reconnect.";
    return false;
  }

  // A crashed process can leave its handle and output pipe alive. Reap that
  // attempt before starting the recovery process, while preserving the
  // runtime-only profile needed for this reconnect.
  OpenVpnConnectConfig saved_config = last_config_;
  if (process_ != nullptr || monitor_.joinable()) {
    stopping_ = true;
    SignalExit();
    if (process_ != nullptr) {
      std::wstring stop_error;
      DWORD stop_code = ERROR_SUCCESS;
      if (!WaitAndCloseProcess(kDisconnectDeadlineMs, &stop_error, &stop_code)) {
        last_config_ = saved_config;
        has_last_config_ = true;
        WipeConfig(&saved_config);
        *error_code = stop_code;
        *error = stop_error;
        return false;
      }
    }
    if (monitor_.joinable()) monitor_.join();
    CleanupRuntime();
    last_config_ = saved_config;
    has_last_config_ = true;
  }
  WipeConfig(&saved_config);
  stopping_ = false;
  return StartConnectionUnderLock(last_config_, stage_callback_, lock, error,
                                  error_code);
}

bool OpenVpnProcessEngine::StartConnectionUnderLock(
    const OpenVpnConnectConfig& config, OpenVpnStageCallback stage_callback,
    std::unique_lock<std::mutex>& lock, std::wstring* error,
    DWORD* error_code) {
  std::wstring executable;
  std::wstring version;
  if (!Probe(&executable, &version, error)) {
    *error_code = ERROR_FILE_NOT_FOUND;
    return false;
  }
  stage_callback_ = std::move(stage_callback);
  {
    std::lock_guard<std::mutex> state_lock(state_mutex_);
    terminal_error_.clear();
    terminal_error_code_ = ERROR_SUCCESS;
  }
  connected_ = false;
  stopping_ = false;
  terminal_ = false;
  tunnel_luid_ = 0;
  ResetEvent(terminal_event_);
  SnapshotOpenVpnInterfaces();
  if (!CreateSecureRuntime(config, error, error_code)) return false;
  if (!StartProcess(executable, error, error_code)) {
    CleanupRuntime();
    return false;
  }
  NotifyStage("connecting");
  monitor_ = std::thread([this]() { MonitorOutput(); });
  lock.unlock();

  // Release only after a bounded handshake + interface + traffic result. The
  // plugin calls this method from its worker thread, so Flutter remains live.
  const DWORD wait = WaitForSingleObject(terminal_event_, kConnectDeadlineMs);
  if (wait == WAIT_TIMEOUT) {
    SetFailure(L"OpenVPN did not establish and verify a tunnel within 75 seconds.",
               ERROR_TIMEOUT);
    SignalExit();
  } else if (wait == WAIT_FAILED) {
    SetFailure(L"Waiting for OpenVPN failed: " + WindowsError(GetLastError()),
               GetLastError());
    SignalExit();
  }
  if (connected_) {
    *error_code = ERROR_SUCCESS;
    error->clear();
    return true;
  }
  std::wstring terminal_error;
  DWORD terminal_error_code = ERROR_SUCCESS;
  {
    std::lock_guard<std::mutex> state_lock(state_mutex_);
    terminal_error = terminal_error_;
    terminal_error_code = terminal_error_code_;
  }
  *error_code = terminal_error_code == ERROR_SUCCESS
                    ? ERROR_CONNECTION_ABORTED
                    : terminal_error_code;
  *error = terminal_error.empty() ? L"OpenVPN exited before verification."
                                  : terminal_error;
  return false;
}

bool OpenVpnProcessEngine::CreateSecureRuntime(
    const OpenVpnConnectConfig& config, std::wstring* error,
    DWORD* error_code) {
  wchar_t temp[MAX_PATH + 1]{};
  const DWORD length = GetTempPathW(static_cast<DWORD>(std::size(temp)), temp);
  if (length == 0 || length >= std::size(temp)) {
    *error_code = GetLastError();
    *error = L"Could not locate the Windows temporary directory.";
    return false;
  }
  for (int attempt = 0; attempt < 20; ++attempt) {
    runtime_directory_ =
        std::wstring(temp) + L"ESMAIRO-V-OpenVPN-" +
        std::to_wstring(GetCurrentProcessId()) + L"-" +
        std::to_wstring(GetTickCount64()) + L"-" + std::to_wstring(attempt);
    if (CreateDirectoryW(runtime_directory_.c_str(), nullptr)) break;
    if (GetLastError() != ERROR_ALREADY_EXISTS || attempt == 19) {
      *error_code = GetLastError();
      *error = L"Could not create the OpenVPN runtime directory: " +
               WindowsError(*error_code);
      runtime_directory_.clear();
      return false;
    }
  }
  if (!ApplyPrivateAcl(runtime_directory_, error, error_code)) {
    RemoveDirectoryW(runtime_directory_.c_str());
    runtime_directory_.clear();
    return false;
  }

  std::string profile = config.config_text;
  auto append_block = [&](bool required, const std::string& value,
                          const char* tag) -> bool {
    if (!required) return true;
    if (value.empty()) {
      *error_code = ERROR_INVALID_DATA;
      *error = L"Required OpenVPN secure-store material is missing.";
      return false;
    }
    profile += "\n<";
    profile += tag;
    profile += ">\n";
    profile += value;
    profile += "\n</";
    profile += tag;
    profile += ">\n";
    return true;
  };
  if (config.auth_user_pass) {
    if (config.username.empty() || config.password.empty() ||
        config.username.find_first_of("\r\n") != std::string::npos ||
        config.password.find_first_of("\r\n") != std::string::npos) {
      Wipe(&profile);
      *error_code = ERROR_INVALID_DATA;
      *error = L"OpenVPN username/password is missing or contains a line break.";
      CleanupRuntime();
      return false;
    }
    bool authentication_replaced = false;
    size_t line_start = 0;
    while (line_start <= profile.size()) {
      const size_t line_end = profile.find('\n', line_start);
      const size_t line_length = line_end == std::string::npos
                                     ? profile.size() - line_start
                                     : line_end - line_start;
      std::string line = profile.substr(line_start, line_length);
      const size_t first = line.find_first_not_of(" \t\r");
      if (first != std::string::npos) {
        size_t directive_start = first;
        if (line.compare(directive_start, 2, "--") == 0) {
          directive_start += 2;
          while (directive_start < line.size() &&
                 (line[directive_start] == ' ' ||
                  line[directive_start] == '\t')) {
            ++directive_start;
          }
        }
        const size_t last = line.find_last_not_of(" \t\r");
        if (last != std::string::npos && directive_start <= last &&
            line.compare(directive_start, last - directive_start + 1,
                         "auth-user-pass") == 0) {
          profile.replace(line_start, line_length,
                          "<auth-user-pass>\n" + config.username + "\n" +
                              config.password + "\n</auth-user-pass>");
          authentication_replaced = true;
          break;
        }
      }
      if (line_end == std::string::npos) break;
      line_start = line_end + 1;
    }
    if (!authentication_replaced) {
      Wipe(&profile);
      *error_code = ERROR_INVALID_DATA;
      *error = L"OpenVPN authentication metadata does not match the profile.";
      CleanupRuntime();
      return false;
    }
  }
  if (!append_block(config.has_private_key, config.private_key, "key") ||
      !append_block(config.has_tls_auth_key, config.tls_auth_key,
                    "tls-auth") ||
      !append_block(config.has_tls_crypt_key, config.tls_crypt_key,
                    "tls-crypt") ||
      !append_block(config.has_pkcs12, config.pkcs12, "pkcs12")) {
    Wipe(&profile);
    CleanupRuntime();
    return false;
  }
  profile += "\nauth-nocache\nverb 3\n";
  config_path_ = runtime_directory_ + L"\\profile.ovpn";
  const bool written =
      WritePrivateFile(config_path_, profile, error, error_code);
  Wipe(&profile);
  if (!written) {
    CleanupRuntime();
    return false;
  }
  return true;
}

bool OpenVpnProcessEngine::StartProcess(const std::wstring& executable,
                                        std::wstring* error,
                                        DWORD* error_code) {
  SECURITY_ATTRIBUTES pipe_security{};
  pipe_security.nLength = sizeof(pipe_security);
  pipe_security.bInheritHandle = TRUE;
  if (!CreatePipe(&output_read_, &output_write_, &pipe_security, 0) ||
      !SetHandleInformation(output_read_, HANDLE_FLAG_INHERIT, 0)) {
    *error_code = GetLastError();
    *error = L"Could not create the OpenVPN output channel: " +
             WindowsError(*error_code);
    return false;
  }
  exit_event_name_ = L"Global\\ESMAIRO_V_OpenVPN_" +
                     std::to_wstring(GetCurrentProcessId()) + L"_" +
                     std::to_wstring(GetTickCount64());
  exit_event_ = CreateEventW(nullptr, TRUE, FALSE, exit_event_name_.c_str());
  if (exit_event_ == nullptr) {
    *error_code = GetLastError();
    *error = L"Could not create the OpenVPN exit event: " +
             WindowsError(*error_code);
    return false;
  }

  std::wstring command = L"\"" + executable + L"\" --config \"" +
                         config_path_ + L"\" --service \"" +
                         exit_event_name_ + L"\" 0 --verb 3";
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  startup.dwFlags = STARTF_USESTDHANDLES;
  startup.hStdOutput = output_write_;
  startup.hStdError = output_write_;
  startup.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
  PROCESS_INFORMATION process{};
  const bool started = CreateProcessW(
      executable.c_str(), command.data(), nullptr, nullptr, TRUE,
      CREATE_NO_WINDOW | CREATE_UNICODE_ENVIRONMENT, nullptr,
      runtime_directory_.c_str(), &startup, &process);
  SecureZeroMemory(command.data(), command.size() * sizeof(wchar_t));
  if (!started) {
    *error_code = GetLastError();
    *error = L"Could not start OpenVPN Community: " +
             WindowsError(*error_code);
    return false;
  }
  process_ = process.hProcess;
  process_thread_ = process.hThread;
  CloseHandle(output_write_);
  output_write_ = nullptr;
  return true;
}

void OpenVpnProcessEngine::MonitorOutput() {
  std::string buffered;
  std::array<char, 2048> chunk{};
  for (;;) {
    DWORD read = 0;
    if (!ReadFile(output_read_, chunk.data(), static_cast<DWORD>(chunk.size()),
                  &read, nullptr) || read == 0) {
      break;
    }
    buffered.append(chunk.data(), read);
    for (;;) {
      const size_t newline = buffered.find('\n');
      if (newline == std::string::npos) break;
      std::string line = buffered.substr(0, newline);
      buffered.erase(0, newline + 1);
      if (!line.empty() && line.back() == '\r') line.pop_back();
      const std::string lower = Lower(line);
      if (lower.find("auth_failed") != std::string::npos) {
        SetFailure(L"OpenVPN authentication failed.", ERROR_LOGON_FAILURE);
        SignalExit();
      } else if (lower.find("peer connection initiated") !=
                 std::string::npos) {
        NotifyStage("authenticating");
      } else if (lower.find("push_reply") != std::string::npos ||
                 lower.find("assign_ip") != std::string::npos ||
                 lower.find("add_routes") != std::string::npos) {
        NotifyStage("establishingTunnel");
      } else if (lower.find("restart pause") != std::string::npos ||
                 lower.find("reconnecting") != std::string::npos) {
        connected_ = false;
        NotifyStage("reconnecting");
      } else if (lower.find("initialization sequence completed") !=
                 std::string::npos) {
        NotifyStage("establishingTunnel");
        std::wstring verification_error;
        DWORD verification_code = ERROR_SUCCESS;
        if (ConfirmTunnelTraffic(&verification_error, &verification_code)) {
          connected_ = true;
          terminal_ = true;
          NotifyStage("connected");
          SetEvent(terminal_event_);
        } else {
          SetFailure(verification_error, verification_code);
          SignalExit();
        }
      } else if (lower.find("options error:") != std::string::npos ||
                 lower.find("error opening configuration") !=
                     std::string::npos ||
                 lower.find("exiting due to fatal error") !=
                     std::string::npos) {
        SetFailure(L"OpenVPN rejected the validated runtime profile.",
                   ERROR_INVALID_DATA);
        SignalExit();
      }
      // Raw OpenVPN output is deliberately not forwarded to Flutter logs: it
      // can contain server-controlled text. Only redacted stage/error messages
      // defined above cross the native boundary.
    }
  }
  DWORD process_exit = ERROR_CONNECTION_ABORTED;
  if (process_ != nullptr) GetExitCodeProcess(process_, &process_exit);
  if (!stopping_) {
    connected_ = false;
    NotifyStage("failed");
    if (!terminal_) {
      SetFailure(L"OpenVPN stopped before a verified tunnel was available.",
                 process_exit == STILL_ACTIVE ? ERROR_CONNECTION_ABORTED
                                              : process_exit);
    }
  }
}

void OpenVpnProcessEngine::SnapshotOpenVpnInterfaces() {
  preexisting_interfaces_.clear();
  std::vector<unsigned char> storage;
  IP_ADAPTER_ADDRESSES* adapters = nullptr;
  DWORD code = ERROR_SUCCESS;
  if (!Adapters(&storage, &adapters, &code)) return;
  for (auto* adapter = adapters; adapter != nullptr; adapter = adapter->Next) {
    if (adapter->OperStatus == IfOperStatusUp && IsOpenVpnAdapter(adapter)) {
      preexisting_interfaces_.insert(adapter->Luid.Value);
    }
  }
}

bool OpenVpnProcessEngine::ConfirmTunnelTraffic(std::wstring* error,
                                                DWORD* error_code) {
  // Adapter creation and pushed DNS may lag the log marker briefly.
  for (int attempt = 0; attempt < 20 && !stopping_; ++attempt) {
    std::vector<unsigned char> storage;
    IP_ADAPTER_ADDRESSES* adapters = nullptr;
    DWORD code = ERROR_SUCCESS;
    if (!Adapters(&storage, &adapters, &code)) {
      *error_code = code;
      *error = L"Could not enumerate OpenVPN tunnel adapters: " +
               WindowsError(code);
      return false;
    }
    for (auto* adapter = adapters; adapter != nullptr;
         adapter = adapter->Next) {
      if (adapter->OperStatus != IfOperStatusUp ||
          !IsOpenVpnAdapter(adapter) ||
          preexisting_interfaces_.count(adapter->Luid.Value) != 0) {
        continue;
      }
      if (ProbeDns(adapter)) {
        tunnel_luid_ = adapter->Luid.Value;
        *error_code = ERROR_SUCCESS;
        error->clear();
        return true;
      }
    }
    Sleep(500);
  }
  *error_code = ERROR_NETWORK_UNREACHABLE;
  *error = L"OpenVPN completed its handshake, but no DNS response traversed a newly active OpenVPN tunnel interface.";
  return false;
}

bool OpenVpnProcessEngine::Disconnect(std::wstring* error,
                                      DWORD* error_code) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (process_ == nullptr) {
    if (monitor_.joinable()) monitor_.join();
    CleanupRuntime();
    connected_ = false;
    *error_code = ERROR_SUCCESS;
    error->clear();
    return true;
  }
  stopping_ = true;
  connected_ = false;
  {
    std::lock_guard<std::mutex> state_lock(state_mutex_);
    terminal_error_ = L"OpenVPN connection was cancelled.";
    terminal_error_code_ = ERROR_OPERATION_ABORTED;
  }
  terminal_ = true;
  SetEvent(terminal_event_);
  SignalExit();
  const bool stopped =
      WaitAndCloseProcess(kDisconnectDeadlineMs, error, error_code);
  if (monitor_.joinable()) monitor_.join();
  CleanupRuntime();
  stopping_ = false;
  terminal_ = false;
  tunnel_luid_ = 0;
  return stopped;
}

void OpenVpnProcessEngine::SignalExit() {
  if (exit_event_ != nullptr) SetEvent(exit_event_);
}

bool OpenVpnProcessEngine::WaitAndCloseProcess(DWORD timeout_ms,
                                               std::wstring* error,
                                               DWORD* error_code) {
  if (process_ == nullptr) {
    *error_code = ERROR_SUCCESS;
    error->clear();
    return true;
  }
  DWORD wait = WaitForSingleObject(process_, timeout_ms);
  bool graceful = wait == WAIT_OBJECT_0;
  if (!graceful) {
    TerminateProcess(process_, ERROR_OPERATION_ABORTED);
    WaitForSingleObject(process_, 5000);
    *error_code = wait == WAIT_FAILED ? GetLastError() : ERROR_TIMEOUT;
    *error = L"OpenVPN did not stop gracefully before its cleanup deadline.";
  } else {
    *error_code = ERROR_SUCCESS;
    error->clear();
  }
  if (process_thread_ != nullptr) CloseHandle(process_thread_);
  CloseHandle(process_);
  process_thread_ = nullptr;
  process_ = nullptr;
  return graceful;
}

bool OpenVpnProcessEngine::GetStats(OpenVpnTransferStats* stats,
                                    std::wstring* error,
                                    DWORD* error_code) const {
  const uint64_t tunnel_luid = tunnel_luid_.load();
  if (!connected_ || tunnel_luid == 0) {
    *error_code = ERROR_NO_CONNECTION;
    *error = L"No verified OpenVPN interface is active.";
    return false;
  }
  MIB_IF_ROW2 row{};
  row.InterfaceLuid.Value = tunnel_luid;
  const DWORD result = GetIfEntry2(&row);
  if (result != ERROR_SUCCESS) {
    *error_code = result;
    *error = L"Could not read OpenVPN interface counters: " +
             WindowsError(result);
    return false;
  }
  stats->received = row.InOctets;
  stats->sent = row.OutOctets;
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

void OpenVpnProcessEngine::SetFailure(const std::wstring& message, DWORD code) {
  {
    std::lock_guard<std::mutex> state_lock(state_mutex_);
    terminal_error_ = message;
    terminal_error_code_ = code;
  }
  terminal_ = true;
  connected_ = false;
  SetEvent(terminal_event_);
}

void OpenVpnProcessEngine::NotifyStage(const std::string& stage) {
  if (stage_callback_) stage_callback_(stage);
}

void OpenVpnProcessEngine::CleanupRuntime() {
  if (output_write_ != nullptr) {
    CloseHandle(output_write_);
    output_write_ = nullptr;
  }
  if (output_read_ != nullptr) {
    CloseHandle(output_read_);
    output_read_ = nullptr;
  }
  if (exit_event_ != nullptr) {
    CloseHandle(exit_event_);
    exit_event_ = nullptr;
  }
  if (!config_path_.empty()) SecureDelete(config_path_);
  if (!runtime_directory_.empty()) RemoveDirectoryW(runtime_directory_.c_str());
  config_path_.clear();
  runtime_directory_.clear();
  exit_event_name_.clear();
  WipeConfig(&last_config_);
  has_last_config_ = false;
}

}  // namespace esmairo
