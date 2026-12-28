#include "ras_engine.h"

#include <raserror.h>
#include <strsafe.h>

#include <iterator>
#include <memory>
#include <unordered_map>

namespace esmairo {

// The callback id is the context address. A weak registry keeps the context
// alive while Ras may still be delivering a callback, without retaining any
// credentials in the callback context.
struct RasAttemptContext {
  RasAttemptContext()
      : event(CreateEventW(nullptr, TRUE, FALSE, nullptr)) {}
  ~RasAttemptContext() {
    if (event != nullptr) CloseHandle(event);
  }

  std::mutex mutex;
  HANDLE event = nullptr;
  HRASCONN handle = nullptr;
  RASCONNSTATE state = RASCS_OpenPort;
  DWORD error = ERROR_SUCCESS;
  bool terminal = false;
  RasStageCallback stage_callback;
};

namespace {

constexpr DWORD kDialTimeoutMs = 75000;
constexpr DWORD kDialCancelWaitMs = 5000;

std::mutex attempt_registry_mutex;
std::unordered_map<ULONG_PTR, std::weak_ptr<RasAttemptContext>>
    attempt_registry;

ULONG_PTR RegisterAttempt(const std::shared_ptr<RasAttemptContext>& context) {
  if (context == nullptr || context->event == nullptr) return 0;
  const ULONG_PTR id = reinterpret_cast<ULONG_PTR>(context.get());
  std::lock_guard<std::mutex> lock(attempt_registry_mutex);
  attempt_registry[id] = context;
  return id;
}

void UnregisterAttempt(ULONG_PTR id) {
  std::lock_guard<std::mutex> lock(attempt_registry_mutex);
  attempt_registry.erase(id);
}

void NotifyRasDialCallback(ULONG_PTR id, HRASCONN connection,
                           RASCONNSTATE state, DWORD error) {
  std::shared_ptr<RasAttemptContext> context;
  {
    std::lock_guard<std::mutex> lock(attempt_registry_mutex);
    const auto found = attempt_registry.find(id);
    if (found != attempt_registry.end()) context = found->second.lock();
  }
  if (context == nullptr) return;

  RasStageCallback stage_callback;
  bool terminal = false;
  {
    std::lock_guard<std::mutex> lock(context->mutex);
    if (connection != nullptr) context->handle = connection;
    context->state = state;
    context->error = error;
    terminal = state == RASCS_Connected || state == RASCS_Disconnected ||
               error != ERROR_SUCCESS;
    context->terminal = terminal;
    if (context->stage_callback &&
        (state == RASCS_Connected || !terminal)) {
      stage_callback = context->stage_callback;
    }
  }

  // Never call back into the plugin while holding the context lock. The plugin
  // only queues an event; it does not call back into RasEngine here.
  if (stage_callback) {
    stage_callback(state == RASCS_Connected ? "establishingTunnel"
                                            : "authenticating");
  }
  if (terminal && context->event != nullptr) SetEvent(context->event);
}

DWORD CALLBACK RasDialFunc2Callback(ULONG_PTR callback_id, DWORD sub_entry,
                                    HRASCONN connection, UINT message,
                                    RASCONNSTATE state, DWORD error,
                                    DWORD extended_error) {
  (void)sub_entry;
  (void)message;
  (void)extended_error;
  NotifyRasDialCallback(callback_id, connection, state, error);
  return (state == RASCS_Connected || state == RASCS_Disconnected ||
          error != ERROR_SUCCESS)
             ? 0
             : 1;
}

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

  DWORD DialAsync(RASDIALPARAMSW* parameters, HRASCONN* connection,
                  ULONG_PTR callback_id) override {
    parameters->dwCallbackId = callback_id;
    // A non-null RasDialFunc2 notifier makes RasDialW asynchronous. The
    // callback id is ULONG_PTR on current Windows SDKs, so no pointer is
    // truncated on x64.
    return RasDialW(nullptr, nullptr, parameters, 2,
                    reinterpret_cast<LPVOID>(&RasDialFunc2Callback),
                    connection);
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

DWORD RasApi::DialAsync(RASDIALPARAMSW* parameters, HRASCONN* connection,
                        ULONG_PTR callback_id) {
  // Test fakes and embedders that only implement the legacy synchronous Dial
  // method still get deterministic terminal notification. Production uses the
  // override above and never takes this path.
  const DWORD result = Dial(parameters, connection);
  const HRASCONN handle = connection == nullptr ? nullptr : *connection;
  NotifyRasDialCallback(callback_id, handle,
                        result == ERROR_SUCCESS ? RASCS_Connected
                                                : RASCS_Disconnected,
                        result);
  return result;
}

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

void RasEngine::RequestDialCancellation() {
  std::shared_ptr<RasAttemptContext> context;
  {
    std::lock_guard<std::recursive_mutex> lock(mutex_);
    if (!connecting_ || active_attempt_ == nullptr) return;
    cancel_requested_ = true;
    context = active_attempt_;
  }

  HRASCONN handle = nullptr;
  {
    std::lock_guard<std::mutex> lock(context->mutex);
    handle = context->handle;
  }
  if (handle == nullptr) {
    // Very early RAS failures can occur before the first callback supplies a
    // handle. Enumerate only our ephemeral entry as a bounded fallback; never
    // hang up an unrelated user connection.
    std::vector<RasConnectionInfo> connections;
    if (api_->EnumerateConnections(&connections) == ERROR_SUCCESS) {
      for (const auto& candidate : connections) {
        if (candidate.entry_name == entry_name_) {
          handle = candidate.handle;
          break;
        }
      }
    }
  }
  if (handle != nullptr) {
    // RasHangUp is explicitly supported from a dial callback and is also safe
    // while another thread is waiting for the terminal notification.
    api_->HangUp(handle);
  }
}

bool RasEngine::DialAndWait(RASDIALPARAMSW* parameters, HRASCONN* connection,
                            std::wstring* error, DWORD* error_code) {
  if (parameters == nullptr || connection == nullptr) {
    *error_code = ERROR_INVALID_PARAMETER;
    *error = L"Invalid RAS dial parameters.";
    return false;
  }
  auto context = std::make_shared<RasAttemptContext>();
  if (context->event == nullptr) {
    *error_code = GetLastError();
    *error = L"Could not create the RAS connection notification event.";
    return false;
  }
  {
    std::lock_guard<std::recursive_mutex> lock(mutex_);
    context->stage_callback = stage_callback_;
    active_attempt_ = context;
    connecting_ = true;
    cancel_requested_ = false;
    *connection = nullptr;
  }
  const ULONG_PTR callback_id = RegisterAttempt(context);
  if (callback_id == 0) {
    std::lock_guard<std::recursive_mutex> lock(mutex_);
    active_attempt_.reset();
    connecting_ = false;
    *error_code = ERROR_NOT_ENOUGH_MEMORY;
    *error = L"Could not register the RAS connection callback.";
    return false;
  }
  struct RegistrationGuard {
    ULONG_PTR id;
    ~RegistrationGuard() { UnregisterAttempt(id); }
  } registration{callback_id};

  HRASCONN dial_connection = nullptr;
  const DWORD immediate_result =
      api_->DialAsync(parameters, &dial_connection, callback_id);
  {
    std::lock_guard<std::mutex> context_lock(context->mutex);
    if (dial_connection != nullptr && context->handle == nullptr) {
      context->handle = dial_connection;
    }
  }
  if (immediate_result != ERROR_SUCCESS) {
    NotifyRasDialCallback(callback_id, dial_connection, RASCS_Disconnected,
                          immediate_result);
  }

  DWORD wait_result = WaitForSingleObject(context->event, kDialTimeoutMs);
  if (wait_result == WAIT_TIMEOUT) {
    RequestDialCancellation();
    WaitForSingleObject(context->event, kDialCancelWaitMs);
    *error_code = ERROR_TIMEOUT;
    *error = L"Windows RAS did not complete authentication and tunnel setup within 75 seconds.";
  } else if (wait_result == WAIT_FAILED) {
    const DWORD wait_error = GetLastError();
    RequestDialCancellation();
    *error_code = wait_error;
    *error = L"Waiting for the Windows RAS connection notification failed: " +
             ErrorMessage(wait_error);
  } else {
    HRASCONN callback_handle = nullptr;
    RASCONNSTATE callback_state = RASCS_Disconnected;
    DWORD callback_error = ERROR_SUCCESS;
    bool cancelled = false;
    {
      std::lock_guard<std::mutex> context_lock(context->mutex);
      callback_handle = context->handle;
      callback_state = context->state;
      callback_error = context->error;
    }
    {
      std::lock_guard<std::recursive_mutex> lock(mutex_);
      cancelled = cancel_requested_;
    }
    if (dial_connection == nullptr) dial_connection = callback_handle;

    DWORD primary_code = ERROR_SUCCESS;
    std::wstring primary_error;
    if (cancelled) {
      primary_code = ERROR_OPERATION_ABORTED;
      primary_error = L"The Windows RAS connection attempt was cancelled.";
    } else if (immediate_result != ERROR_SUCCESS) {
      primary_code = immediate_result;
      primary_error = ErrorMessage(immediate_result);
    } else if (callback_error != ERROR_SUCCESS) {
      primary_code = callback_error;
      primary_error = ErrorMessage(callback_error);
    } else if (callback_state != RASCS_Connected || dial_connection == nullptr) {
      primary_code = ERROR_NO_CONNECTION;
      primary_error = L"Windows RAS ended without a connected tunnel.";
    } else {
      RASCONNSTATUSW status{};
      status.dwSize = sizeof(status);
      const DWORD status_result =
          api_->GetConnectStatus(dial_connection, &status);
      if (status_result != ERROR_SUCCESS) {
        primary_code = status_result;
        primary_error = ErrorMessage(status_result);
      } else if (status.rasconnstate != RASCS_Connected) {
        primary_code = ERROR_NO_CONNECTION;
        primary_error = L"Windows RAS status is not connected.";
      }
    }

    {
      std::lock_guard<std::recursive_mutex> lock(mutex_);
      *connection = dial_connection;
    }
    if (primary_code != ERROR_SUCCESS) {
      *error_code = primary_code;
      *error = primary_error;
      return false;
    }
    *error_code = ERROR_SUCCESS;
    error->clear();
    return true;
  }

  {
    std::lock_guard<std::mutex> context_lock(context->mutex);
    if (dial_connection == nullptr) dial_connection = context->handle;
  }
  {
    std::lock_guard<std::recursive_mutex> lock(mutex_);
    *connection = dial_connection;
  }
  return false;
}

bool RasEngine::Connect(const RasConnectConfig& config, std::wstring* error,
                        DWORD* error_code) {
  std::unique_lock<std::recursive_mutex> lock(mutex_);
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

  // Do not hold the engine mutex while RAS is dialing. A concurrent
  // Disconnect can now hang up the in-flight handle instead of waiting for the
  // synchronous dial to finish. Fake adapters use the synchronous compatibility
  // path, but still deliver a terminal callback before returning.
  lock.unlock();
  const bool dial_ready =
      DialAndWait(&parameters, &connection_, error, error_code);
  lock.lock();
  SecureZeroMemory(parameters.szPassword, sizeof(parameters.szPassword));

  auto fail_after_dial = [&](DWORD primary_code,
                             const std::wstring& primary_error) {
    std::wstring cleanup_error;
    DWORD cleanup_code = ERROR_SUCCESS;
    if (!DisconnectLocked(&cleanup_error, &cleanup_code)) {
      cleanup_error = L" Cleanup also failed: " + cleanup_error;
    } else {
      cleanup_error.clear();
    }
    connected_ = false;
    connecting_ = false;
    active_attempt_.reset();
    reconnect_ready_ = false;
    reconnect_route_rules_.clear();
    *error_code = primary_code;
    *error = primary_error + cleanup_error;
    return false;
  };

  if (!dial_ready) return fail_after_dial(*error_code, *error);
  if (cancel_requested_) {
    return fail_after_dial(ERROR_OPERATION_ABORTED,
                           L"The Windows RAS connection attempt was cancelled.");
  }
  if (!route_policy_.Apply(connection_, error, error_code)) {
    const DWORD primary_code = *error_code;
    const std::wstring primary_error = *error;
    return fail_after_dial(primary_code, primary_error);
  }
  if (cancel_requested_) {
    return fail_after_dial(ERROR_OPERATION_ABORTED,
                           L"The Windows RAS connection attempt was cancelled during route setup.");
  }

  reconnect_route_rules_ = config.route_rules;
  reconnect_ready_ = true;
  connected_ = true;
  connecting_ = false;
  active_attempt_.reset();
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

bool RasEngine::Reconnect(std::wstring* error, DWORD* error_code) {
  std::unique_lock<std::recursive_mutex> lock(mutex_);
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
  // Credentials remain in the Windows-managed ephemeral phone-book entry.
  lock.unlock();
  const bool dial_ready =
      DialAndWait(&parameters, &connection_, error, error_code);
  lock.lock();

  auto fail_after_dial = [&](DWORD primary_code,
                             const std::wstring& primary_error) {
    std::wstring cleanup_error;
    DWORD cleanup_code = ERROR_SUCCESS;
    if (!DisconnectConnectionPreservingEntry(&cleanup_error, &cleanup_code)) {
      cleanup_error = L" Cleanup also failed: " + cleanup_error;
    } else {
      cleanup_error.clear();
    }
    connected_ = false;
    connecting_ = false;
    active_attempt_.reset();
    *error_code = primary_code;
    *error = primary_error + cleanup_error;
    return false;
  };

  if (!dial_ready) return fail_after_dial(*error_code, *error);
  if (cancel_requested_) {
    return fail_after_dial(ERROR_OPERATION_ABORTED,
                           L"The Windows RAS reconnect attempt was cancelled.");
  }
  if (!route_policy_.Apply(connection_, error, error_code)) {
    const DWORD primary_code = *error_code;
    const std::wstring primary_error = *error;
    return fail_after_dial(primary_code, primary_error);
  }
  if (cancel_requested_) {
    return fail_after_dial(ERROR_OPERATION_ABORTED,
                           L"The Windows RAS reconnect attempt was cancelled during route setup.");
  }
  connected_ = true;
  connecting_ = false;
  active_attempt_.reset();
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

bool RasEngine::Disconnect(std::wstring* error, DWORD* error_code) {
  std::unique_lock<std::recursive_mutex> lock(mutex_);
  if (connecting_ && active_attempt_ != nullptr) {
    // The connect worker performs the final route/phone-book cleanup after the
    // terminal RAS callback. Do not wait for that worker while holding mutex_.
    lock.unlock();
    RequestDialCancellation();
    connected_ = false;
    *error_code = ERROR_SUCCESS;
    error->clear();
    return true;
  }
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
