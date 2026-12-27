#include "vpn_plugin.h"

#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <iphlpapi.h>
#include <raserror.h>
#include <ws2tcpip.h>
#include <windows.h>

#include <array>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <functional>
#include <limits>
#include <memory>
#include <mutex>
#include <optional>
#include <sstream>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "ras_engine.h"

namespace esmairo {
namespace {

constexpr int kInterfaceVersion = 1;
constexpr UINT kStateMessage = WM_APP + 0x455;
constexpr UINT_PTR kStatsTimer = 0x455;
constexpr int kReconnectAttempts = 3;
constexpr std::array<int, kReconnectAttempts> kReconnectDelaySeconds{1, 2, 4};

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

const EncodableValue* Find(const EncodableMap& map, const char* key) {
  auto iterator = map.find(EncodableValue(key));
  return iterator == map.end() ? nullptr : &iterator->second;
}

const EncodableMap* AsMap(const EncodableValue* value) {
  return value == nullptr ? nullptr : std::get_if<EncodableMap>(value);
}

const EncodableList* AsList(const EncodableValue* value) {
  return value == nullptr ? nullptr : std::get_if<EncodableList>(value);
}

std::string StringAt(const EncodableMap& map, const char* key) {
  const auto* value = Find(map, key);
  const auto* string = value == nullptr ? nullptr : std::get_if<std::string>(value);
  return string == nullptr ? std::string() : *string;
}

std::wstring Wide(const std::string& value);

bool BoolAt(const EncodableMap& map, const char* key) {
  const auto* value = Find(map, key);
  const auto* boolean = value == nullptr ? nullptr : std::get_if<bool>(value);
  return boolean != nullptr && *boolean;
}

int IntAt(const EncodableMap& map, const char* key, int fallback) {
  const auto* value = Find(map, key);
  if (value == nullptr) return fallback;
  if (const auto* number = std::get_if<int32_t>(value)) return *number;
  if (const auto* number = std::get_if<int64_t>(value)) {
    if (*number > std::numeric_limits<int>::max() ||
        *number < std::numeric_limits<int>::min()) {
      return fallback;
    }
    return static_cast<int>(*number);
  }
  return fallback;
}

bool EffectiveRouteRules(const EncodableList* rules, const std::string& mode,
                         std::vector<NativeRouteRule>* native,
                         std::string* error) {
  native->clear();
  if (rules == nullptr) return true;
  const std::string default_route = mode == "split" ? "direct" : "vpn";
  for (const auto& value : *rules) {
    const auto* rule = std::get_if<EncodableMap>(&value);
    if (rule == nullptr) continue;
    const auto* enabled_value = Find(*rule, "enabled");
    const auto* enabled = enabled_value == nullptr
                              ? nullptr
                              : std::get_if<bool>(enabled_value);
    if (enabled != nullptr && !*enabled) continue;
    const std::string route = StringAt(*rule, "route");
    if (route == default_route) continue;
    if (route != "vpn" && route != "direct") {
      *error = "A routing rule contains an invalid route choice.";
      return false;
    }
    const std::string type = StringAt(*rule, "type");
    if (type == "app") {
      *error = "Windows application routing requires a signed WFP redirect callout and is not integrated.";
      return false;
    }
    if (type != "domain" && type != "ipRange") {
      *error = "A routing rule contains an invalid target type.";
      return false;
    }
    const std::wstring target = Wide(StringAt(*rule, "target"));
    if (target.empty()) {
      *error = "A routing rule target is empty or not valid UTF-8.";
      return false;
    }
    NativeRouteRule parsed;
    parsed.type = type == "domain" ? RouteRuleType::kDomain
                                    : RouteRuleType::kIp;
    parsed.target = target;
    parsed.route = route == "vpn" ? RouteChoice::kVpn
                                    : RouteChoice::kDirect;
    parsed.priority = IntAt(*rule, "priority", 100);
    native->push_back(std::move(parsed));
  }
  return true;
}

std::wstring Wide(const std::string& value) {
  if (value.empty()) return std::wstring();
  const int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                         value.data(),
                                         static_cast<int>(value.size()), nullptr,
                                         0);
  if (length <= 0) return std::wstring();
  std::wstring result(length, L'\0');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
                      static_cast<int>(value.size()), result.data(), length);
  return result;
}

std::string Utf8(const std::wstring& value) {
  if (value.empty()) return std::string();
  const int length = WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, value.data(),
      static_cast<int>(value.size()), nullptr, 0, nullptr, nullptr);
  if (length <= 0) return std::string();
  std::string result(length, '\0');
  WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, value.data(),
                      static_cast<int>(value.size()), result.data(), length,
                      nullptr, nullptr);
  return result;
}

std::string RasErrorCode(DWORD code) {
  switch (code) {
    case ERROR_AUTHENTICATION_FAILURE:
      return "AUTHENTICATION_FAILED";
    case ERROR_ACCESS_DENIED:
    case ERROR_CANNOT_OPEN_PHONEBOOK:
    case ERROR_CANNOT_LOAD_PHONEBOOK:
    case ERROR_CANNOT_WRITE_PHONEBOOK:
      return "PERMISSION_DENIED";
    case ERROR_NO_CONNECTION:
    case ERROR_PORT_NOT_AVAILABLE:
    case ERROR_PORT_DISCONNECTED:
    case ERROR_REMOTE_DISCONNECTION:
    case ERROR_LINE_BUSY:
    case ERROR_NO_ANSWER:
    case ERROR_NO_DIALTONE:
      return "SERVER_UNAVAILABLE";
    case ERROR_TIMEOUT:
      return "CONNECTION_TIMEOUT";
    case ERROR_INVALID_PARAMETER:
    case ERROR_INVALID_SIZE:
    case ERROR_INVALID_DATA:
    case ERROR_BUFFER_OVERFLOW:
    case ERROR_CANNOT_FIND_PHONEBOOK_ENTRY:
      return "INVALID_PROFILE";
    case ERROR_NOT_FOUND:
    case ERROR_NETWORK_UNREACHABLE:
    case ERROR_OBJECT_ALREADY_EXISTS:
      return "ROUTE_CONFIGURATION_FAILED";
    case ERROR_DEVICE_DOES_NOT_EXIST:
    case ERROR_WRONG_DEVICE_ATTACHED:
    case ERROR_INVALID_FUNCTION_FOR_ENTRY:
      return "ENGINE_NOT_AVAILABLE";
    default:
      return "TUNNEL_INITIALIZATION_FAILED";
  }
}

std::string RasErrorComponent(DWORD code) {
  switch (code) {
    case ERROR_INVALID_DATA:
    case ERROR_BUFFER_OVERFLOW:
    case ERROR_NOT_FOUND:
    case ERROR_NETWORK_UNREACHABLE:
    case ERROR_OBJECT_ALREADY_EXISTS:
      return "windows_ras_route";
    default:
      return "windows_ras";
  }
}

std::string RasErrorMessage(const std::wstring& message, DWORD code) {
  return Utf8(message) + " (Windows RAS " + std::to_string(code) + ")";
}

class SinkHandler : public flutter::StreamHandler<EncodableValue> {
 public:
  using InitialEvent = std::function<EncodableMap()>;

  explicit SinkHandler(std::unique_ptr<flutter::EventSink<EncodableValue>>* sink,
                       InitialEvent initial_event = nullptr)
      : sink_(sink), initial_event_(std::move(initial_event)) {}

 protected:
  std::unique_ptr<flutter::StreamHandlerError<EncodableValue>> OnListenInternal(
      const EncodableValue*,
      std::unique_ptr<flutter::EventSink<EncodableValue>>&& events) override {
    *sink_ = std::move(events);
    if (initial_event_ != nullptr) {
      (*sink_)->Success(EncodableValue(initial_event_()));
    }
    return nullptr;
  }

  std::unique_ptr<flutter::StreamHandlerError<EncodableValue>> OnCancelInternal(
      const EncodableValue*) override {
    sink_->reset();
    return nullptr;
  }

 private:
  std::unique_ptr<flutter::EventSink<EncodableValue>>* sink_;
  InitialEvent initial_event_;
};

}  // namespace

class VpnPlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(
      flutter::PluginRegistrarWindows* registrar) {
    auto plugin = std::make_unique<VpnPlugin>(registrar);
    registrar->AddPlugin(std::move(plugin));
  }

  explicit VpnPlugin(flutter::PluginRegistrarWindows* registrar)
      : registrar_(registrar) {
    method_channel_ =
        std::make_unique<flutter::MethodChannel<EncodableValue>>(
            registrar_->messenger(), "esmairo_v/vpn",
            &flutter::StandardMethodCodec::GetInstance());
    method_channel_->SetMethodCallHandler(
        [this](const auto& call, auto result) {
          HandleMethodCall(call, std::move(result));
        });

    state_channel_ = std::make_unique<flutter::EventChannel<EncodableValue>>(
        registrar_->messenger(), "esmairo_v/vpn/state",
        &flutter::StandardMethodCodec::GetInstance());
    state_channel_->SetStreamHandler(std::make_unique<SinkHandler>(
        &state_sink_, [this]() { return InitialState(); }));

    stats_channel_ = std::make_unique<flutter::EventChannel<EncodableValue>>(
        registrar_->messenger(), "esmairo_v/vpn/stats",
        &flutter::StandardMethodCodec::GetInstance());
    stats_channel_->SetStreamHandler(
        std::make_unique<SinkHandler>(&stats_sink_));

    if (registrar_->GetView() != nullptr) {
      window_ = registrar_->GetView()->GetNativeWindow();
      window_proc_id_ = registrar_->RegisterTopLevelWindowProcDelegate(
          [this](HWND, UINT message, WPARAM wparam,
                 LPARAM) -> std::optional<LRESULT> {
            if (message == kStateMessage) {
              DrainStateEvents();
              return 0;
            }
            if (message == WM_TIMER && wparam == kStatsTimer) {
              EmitStats();
              return 0;
            }
            return std::nullopt;
          });
    }

    startup_recovery_ok_ = engine_.RecoverOwnedState(
        &startup_recovery_error_, &startup_recovery_code_);
  }

  ~VpnPlugin() override {
    if (worker_.joinable()) worker_.join();
    if (window_ != nullptr) KillTimer(window_, kStatsTimer);
    if (window_proc_id_ >= 0) {
      registrar_->UnregisterTopLevelWindowProcDelegate(window_proc_id_);
    }
    std::wstring ignored;
    DWORD ignored_code = ERROR_SUCCESS;
    engine_.Disconnect(&ignored, &ignored_code);
  }

 private:
  EncodableMap InitialState() const {
    if (startup_recovery_ok_) return State("disconnected");
    EncodableMap state;
    state[EncodableValue("status")] = EncodableValue("failed");
    state[EncodableValue("errorCode")] =
        EncodableValue(RasErrorCode(startup_recovery_code_));
    state[EncodableValue("errorComponent")] =
        EncodableValue("windows_ras_recovery");
    state[EncodableValue("errorMessage")] = EncodableValue(
        RasErrorMessage(startup_recovery_error_, startup_recovery_code_));
    state[EncodableValue("nativeErrorCode")] =
        EncodableValue(static_cast<int64_t>(startup_recovery_code_));
    return state;
  }

  void HandleMethodCall(
      const flutter::MethodCall<EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
    const auto* arguments = AsMap(call.arguments());
    if (call.method_name() == "getCapabilities") {
      EncodableMap response;
      response[EncodableValue("interfaceVersion")] =
          EncodableValue(kInterfaceVersion);
      response[EncodableValue("platform")] = EncodableValue("windows");
      response[EncodableValue("osVersion")] =
          EncodableValue("Windows 10/11 x64");
      response[EncodableValue("protocols")] = EncodableValue(EncodableList{
          EncodableValue("l2tpIpsec"), EncodableValue("ikev2"),
          EncodableValue("sstp")});
      response[EncodableValue("appRouting")] = EncodableValue(false);
      response[EncodableValue("domainRouting")] = EncodableValue(true);
      response[EncodableValue("ipRouting")] = EncodableValue(true);
      response[EncodableValue("killSwitch")] = EncodableValue(false);
      const EncodableMap route_capabilities{
          {EncodableValue("appRouting"), EncodableValue(false)},
          {EncodableValue("domainRouting"), EncodableValue(true)},
          {EncodableValue("ipRouting"), EncodableValue(true)},
          {EncodableValue("killSwitch"), EncodableValue(false)}};
      response[EncodableValue("protocolCapabilities")] = EncodableValue(
          EncodableMap{{EncodableValue("l2tpIpsec"),
                        EncodableValue(route_capabilities)},
                       {EncodableValue("ikev2"),
                        EncodableValue(route_capabilities)},
                       {EncodableValue("sstp"),
                        EncodableValue(route_capabilities)}});
      response[EncodableValue("startupRecovery")] =
          EncodableValue(startup_recovery_ok_ ? "clean" : "failed");
      result->Success(EncodableValue(response));
      return;
    }
    if (!CheckVersion(arguments, result.get())) return;

    if (call.method_name() == "connect") {
      Connect(arguments, std::move(result));
    } else if (call.method_name() == "disconnect") {
      Disconnect(std::move(result));
    } else if (call.method_name() == "listApps") {
      // Windows application policy routing is not advertised until a signed WFP
      // callout/redirect layer is integrated. Returning no identities is honest.
      result->Success(EncodableValue(EncodableList{}));
    } else if (call.method_name() == "getRouteTable") {
      result->Success(EncodableValue(RouteTable()));
    } else if (call.method_name() == "getDnsStatus") {
      EncodableMap response;
      response[EncodableValue("status")] =
          EncodableValue(engine_.connected() ? "ras-managed" : "system");
      response[EncodableValue("note")] = EncodableValue(
          "Windows RAS restores interface DNS when the connection closes.");
      result->Success(EncodableValue(response));
    } else {
      result->NotImplemented();
    }
  }

  bool CheckVersion(const EncodableMap* arguments,
                    flutter::MethodResult<EncodableValue>* result) {
    if (arguments == nullptr) {
      result->Error("INTERFACE_VERSION_MISMATCH", "Arguments are missing.",
                    EncodableValue(EncodableMap{
                        {EncodableValue("component"),
                         EncodableValue("windows_method_channel")}}));
      return false;
    }
    const auto* version_value = Find(*arguments, "interfaceVersion");
    const auto* version = version_value == nullptr
                              ? nullptr
                              : std::get_if<int32_t>(version_value);
    if (version == nullptr || *version != kInterfaceVersion) {
      result->Error("INTERFACE_VERSION_MISMATCH",
                    "Dart/native interface versions differ.",
                    EncodableValue(EncodableMap{
                        {EncodableValue("component"),
                         EncodableValue("windows_method_channel")}}));
      return false;
    }
    return true;
  }

  void Connect(const EncodableMap* arguments,
               std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
    if (busy_.exchange(true)) {
      result->Error("INVALID_STATE_TRANSITION",
                    "A native connection operation is already running.",
                    FailureDetails("windows_ras", true));
      return;
    }
    if (engine_.connected()) {
      busy_ = false;
      result->Error("INVALID_STATE_TRANSITION",
                    "A Windows RAS tunnel is already connected.",
                    FailureDetails("windows_ras", false));
      return;
    }
    startup_recovery_ok_ = engine_.RecoverOwnedState(
        &startup_recovery_error_, &startup_recovery_code_);
    if (!startup_recovery_ok_) {
      busy_ = false;
      result->Error(
          RasErrorCode(startup_recovery_code_),
          RasErrorMessage(startup_recovery_error_, startup_recovery_code_),
          FailureDetails("windows_ras_recovery", true));
      return;
    }
    const EncodableMap* profile = AsMap(Find(*arguments, "profile"));
    const EncodableMap* credentials = AsMap(Find(*arguments, "credentials"));
    const EncodableMap* settings = AsMap(Find(*arguments, "settings"));
    const EncodableList* rules = AsList(Find(*arguments, "rules"));
    const std::string mode = StringAt(*arguments, "mode");
    if (profile == nullptr || credentials == nullptr || settings == nullptr) {
      busy_ = false;
      result->Error("INVALID_PROFILE", "Connection payload is incomplete.",
                    FailureDetails("windows_method_channel", false));
      return;
    }
    if (mode != "full" && mode != "split" && mode != "bypass") {
      busy_ = false;
      result->Error(
          "UNSUPPORTED_ROUTING_MODE",
          "The requested Windows routing mode is invalid.",
          FailureDetails("windows_ras_route", false));
      return;
    }
    std::vector<NativeRouteRule> route_rules;
    std::string route_error;
    if (!EffectiveRouteRules(rules, mode, &route_rules, &route_error)) {
      busy_ = false;
      result->Error(
          "CAPABILITY_UNAVAILABLE", route_error,
          FailureDetails("windows_ras_route", false));
      return;
    }
    if (mode != "full" && route_rules.empty()) {
      busy_ = false;
      result->Error(
          "UNSUPPORTED_ROUTING_MODE",
          "The selected Windows split-tunnel mode has no effective domain or IP routes.",
          FailureDetails("windows_ras_route", false));
      return;
    }
    if (StringAt(*settings, "killSwitchMode") != "disabled") {
      busy_ = false;
      result->Error(
          "CAPABILITY_UNAVAILABLE",
          "The audited Windows kill switch is not integrated; disable it to connect.",
          FailureDetails("windows_wfp", false));
      return;
    }
    if (BoolAt(*settings, "dnsLeakProtection")) {
      busy_ = false;
      result->Error(
          "CAPABILITY_UNAVAILABLE",
          "Audited DNS leak protection is not integrated with this RAS backend.",
          FailureDetails("windows_ras_dns", false));
      return;
    }
    if (StringAt(*settings, "dnsMode") != "automatic") {
      busy_ = false;
      result->Error(
          "CAPABILITY_UNAVAILABLE",
          "This RAS backend currently accepts authenticated server DNS only.",
          FailureDetails("windows_ras_dns", false));
      return;
    }

    RasConnectConfig config;
    config.profile_id = Wide(StringAt(*profile, "id"));
    config.server = Wide(StringAt(*profile, "server"));
    config.protocol = Wide(StringAt(*profile, "vpnType"));
    config.username = Wide(StringAt(*profile, "username"));
    config.password = Wide(StringAt(*credentials, "password"));
    config.pre_shared_key = Wide(StringAt(*credentials, "preSharedKey"));
    config.tunnel_mode = Wide(mode);
    config.route_rules = std::move(route_rules);
    const std::string profile_id = StringAt(*profile, "id");
    const std::string profile_name = StringAt(*profile, "name");
    const std::string protocol = StringAt(*profile, "vpnType");

    if (config.profile_id.empty() || config.server.empty() ||
        config.protocol.empty()) {
      busy_ = false;
      result->Error("INVALID_PROFILE", "Profile ID, server, and protocol are required.",
                    FailureDetails("windows_ras", false));
      return;
    }
    if (protocol == "ikev2") {
      const EncodableMap* ikev2 = AsMap(Find(*profile, "ikev2"));
      if (ikev2 != nullptr && StringAt(*ikev2, "authType") == "psk") {
        busy_ = false;
        result->Error(
            "ENGINE_NOT_AVAILABLE",
            "Windows RAS IKEv2 PSK authentication is not exposed; use EAP credentials or a certificate profile.",
            FailureDetails("windows_ras_ikev2", false));
        return;
      }
    }
    if (config.username.empty() || config.password.empty()) {
      busy_ = false;
      result->Error("INVALID_PROFILE",
                    "Username/password is missing from secure storage.",
                    FailureDetails("windows_ras_credentials", false));
      return;
    }
    if (protocol == "l2tpIpsec" && config.pre_shared_key.empty()) {
      busy_ = false;
      result->Error("INVALID_PROFILE",
                    "The L2TP/IPsec pre-shared key is missing from secure storage.",
                    FailureDetails("windows_ras_credentials", false));
      return;
    }

    current_profile_id_ = profile_id;
    current_profile_name_ = profile_name;
    current_protocol_ = protocol;
    current_mode_ = mode;
    const auto* auto_reconnect_value = Find(*settings, "autoReconnect");
    const auto* auto_reconnect = auto_reconnect_value == nullptr
                                     ? nullptr
                                     : std::get_if<bool>(auto_reconnect_value);
    current_auto_reconnect_ =
        auto_reconnect == nullptr ? true : *auto_reconnect;
    QueueState(State("connecting"));
    if (worker_.joinable()) worker_.join();
    worker_ = std::thread([this, config = std::move(config)]() mutable {
      QueueState(State("authenticating"));
      std::wstring error;
      DWORD error_code = ERROR_SUCCESS;
      if (engine_.Connect(config, &error, &error_code)) {
        QueueState(State("connected", true));
        if (window_ != nullptr) PostMessage(window_, kStateMessage, 0, 0);
      } else {
        auto state = State("failed");
        state[EncodableValue("errorCode")] =
            EncodableValue(RasErrorCode(error_code));
        state[EncodableValue("errorComponent")] =
            EncodableValue(RasErrorComponent(error_code));
        state[EncodableValue("errorMessage")] =
            EncodableValue(RasErrorMessage(error, error_code));
        state[EncodableValue("nativeErrorCode")] =
            EncodableValue(static_cast<int64_t>(error_code));
        QueueState(std::move(state));
      }
      SecureZeroMemory(config.password.data(),
                       config.password.size() * sizeof(wchar_t));
      SecureZeroMemory(config.pre_shared_key.data(),
                       config.pre_shared_key.size() * sizeof(wchar_t));
      busy_ = false;
    });
    result->Success();
  }

  void Disconnect(
      std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
    if (busy_) {
      result->Error("INVALID_STATE_TRANSITION",
                    "Wait for the current RAS dial operation to finish.",
                    FailureDetails("windows_ras", true));
      return;
    }
    busy_ = true;
    QueueState(State("disconnecting"));
    if (window_ != nullptr) KillTimer(window_, kStatsTimer);
    if (worker_.joinable()) worker_.join();
    worker_ = std::thread([this]() {
      std::wstring error;
      DWORD error_code = ERROR_SUCCESS;
      if (engine_.Disconnect(&error, &error_code)) {
        QueueState(State("disconnected"));
      } else {
        auto state = State("failed");
        state[EncodableValue("errorCode")] =
            EncodableValue("TUNNEL_INITIALIZATION_FAILED");
        state[EncodableValue("errorComponent")] =
            EncodableValue("windows_ras_cleanup");
        state[EncodableValue("errorMessage")] =
            EncodableValue(RasErrorMessage(error, error_code));
        state[EncodableValue("nativeErrorCode")] =
            EncodableValue(static_cast<int64_t>(error_code));
        QueueState(std::move(state));
      }
      busy_ = false;
    });
    result->Success();
  }

  EncodableMap State(const std::string& status,
                     bool include_connected_time = false) const {
    EncodableMap state;
    state[EncodableValue("status")] = EncodableValue(status);
    if (status != "disconnected") {
      state[EncodableValue("profileId")] =
          EncodableValue(current_profile_id_);
      state[EncodableValue("serverName")] =
          EncodableValue(current_profile_name_);
      state[EncodableValue("activeProtocol")] =
          EncodableValue(current_protocol_);
      state[EncodableValue("tunnelMode")] = EncodableValue(current_mode_);
    }
    if (include_connected_time) {
      SYSTEMTIME utc{};
      GetSystemTime(&utc);
      char timestamp[32]{};
      std::snprintf(timestamp, sizeof(timestamp),
                    "%04u-%02u-%02uT%02u:%02u:%02u.%03uZ", utc.wYear,
                    utc.wMonth, utc.wDay, utc.wHour, utc.wMinute, utc.wSecond,
                    utc.wMilliseconds);
      state[EncodableValue("connectedAt")] = EncodableValue(timestamp);
    }
    return state;
  }

  EncodableValue FailureDetails(const std::string& component,
                                bool retryable) const {
    return EncodableValue(EncodableMap{
        {EncodableValue("component"), EncodableValue(component)},
        {EncodableValue("retryable"), EncodableValue(retryable)}});
  }

  void QueueState(EncodableMap state) {
    {
      std::lock_guard<std::mutex> lock(events_mutex_);
      pending_states_.push_back(std::move(state));
    }
    if (window_ != nullptr) PostMessage(window_, kStateMessage, 0, 0);
  }

  void DrainStateEvents() {
    std::vector<EncodableMap> events;
    {
      std::lock_guard<std::mutex> lock(events_mutex_);
      events.swap(pending_states_);
    }
    for (auto& state : events) {
      const auto status = StringAt(state, "status");
      if (status == "connected" && window_ != nullptr) {
        last_stats_time_ = std::chrono::steady_clock::now();
        last_received_ = 0;
        last_sent_ = 0;
        SetTimer(window_, kStatsTimer, 1000, nullptr);
      } else if ((status == "disconnected" || status == "failed") &&
                 window_ != nullptr) {
        KillTimer(window_, kStatsTimer);
      }
      if (state_sink_ != nullptr) {
        state_sink_->Success(EncodableValue(state));
      }
    }
  }

  void EmitStats() {
    if (!engine_.connected()) return;
    RasTransferStats stats;
    std::wstring error;
    DWORD error_code = ERROR_SUCCESS;
    if (!engine_.GetStats(&stats, &error, &error_code)) {
      KillTimer(window_, kStatsTimer);
      if (busy_.exchange(true)) return;
      if (!current_auto_reconnect_) {
        auto state = State("failed");
        state[EncodableValue("errorCode")] =
            EncodableValue(RasErrorCode(error_code));
        state[EncodableValue("errorComponent")] =
            EncodableValue("windows_ras_monitor");
        state[EncodableValue("errorMessage")] = EncodableValue(
            RasErrorMessage(error, error_code) +
            " Automatic reconnect is disabled.");
        state[EncodableValue("nativeErrorCode")] =
            EncodableValue(static_cast<int64_t>(error_code));
        if (worker_.joinable()) worker_.join();
        worker_ = std::thread([this, state = std::move(state)]() mutable {
          std::wstring cleanup_error;
          DWORD cleanup_code = ERROR_SUCCESS;
          if (!engine_.Disconnect(&cleanup_error, &cleanup_code)) {
            const std::string message = StringAt(state, "errorMessage") +
                " Cleanup also failed: " +
                RasErrorMessage(cleanup_error, cleanup_code);
            state[EncodableValue("errorMessage")] = EncodableValue(message);
          }
          QueueState(std::move(state));
          busy_ = false;
        });
        return;
      }
      QueueState(State("reconnecting"));
      if (worker_.joinable()) worker_.join();
      worker_ = std::thread(
          [this, monitor_error = std::move(error), monitor_code = error_code]() {
        std::wstring reconnect_error = monitor_error;
        DWORD reconnect_code = monitor_code;
        for (int attempt = 0; attempt < kReconnectAttempts; ++attempt) {
          std::this_thread::sleep_for(
              std::chrono::seconds(kReconnectDelaySeconds[attempt]));
          if (engine_.Reconnect(&reconnect_error, &reconnect_code)) {
            QueueState(State("connected", true));
            busy_ = false;
            return;
          }
        }

        auto state = State("failed");
        state[EncodableValue("errorCode")] =
            EncodableValue(RasErrorCode(reconnect_code));
        state[EncodableValue("errorComponent")] =
            EncodableValue("windows_ras_reconnect");
        state[EncodableValue("errorMessage")] = EncodableValue(
            "RAS monitoring failed: " +
            RasErrorMessage(monitor_error, monitor_code) +
            " Recovery exhausted after 3 attempts: " +
            RasErrorMessage(reconnect_error, reconnect_code));
        state[EncodableValue("nativeErrorCode")] =
            EncodableValue(static_cast<int64_t>(reconnect_code));

        std::wstring cleanup_error;
        DWORD cleanup_code = ERROR_SUCCESS;
        if (!engine_.Disconnect(&cleanup_error, &cleanup_code)) {
          const std::string message = StringAt(state, "errorMessage") +
              " Cleanup also failed: " +
              RasErrorMessage(cleanup_error, cleanup_code);
          state[EncodableValue("errorMessage")] = EncodableValue(message);
        }
        QueueState(std::move(state));
        busy_ = false;
      });
      return;
    }
    if (stats_sink_ == nullptr) return;
    const auto now = std::chrono::steady_clock::now();
    const double elapsed = std::chrono::duration<double>(now - last_stats_time_).count();
    EncodableMap event;
    event[EncodableValue("rxTotalBytes")] =
        EncodableValue(static_cast<int64_t>(stats.received));
    event[EncodableValue("txTotalBytes")] =
        EncodableValue(static_cast<int64_t>(stats.sent));
    event[EncodableValue("rxSpeedBps")] = EncodableValue(
        elapsed > 0 ? (stats.received - last_received_) / elapsed : 0.0);
    event[EncodableValue("txSpeedBps")] = EncodableValue(
        elapsed > 0 ? (stats.sent - last_sent_) / elapsed : 0.0);
    last_received_ = stats.received;
    last_sent_ = stats.sent;
    last_stats_time_ = now;
    stats_sink_->Success(EncodableValue(event));
  }

  std::string RouteTable() const {
    ULONG size = 0;
    GetIpForwardTable(nullptr, &size, FALSE);
    if (size == 0) return "(IPv4 route table unavailable)";
    std::vector<unsigned char> storage(size);
    auto* table = reinterpret_cast<MIB_IPFORWARDTABLE*>(storage.data());
    if (GetIpForwardTable(table, &size, FALSE) != NO_ERROR) {
      return "(IPv4 route table unavailable)";
    }
    std::ostringstream output;
    output << "destination\tmask\tgateway\tmetric\n";
    for (DWORD index = 0; index < table->dwNumEntries; ++index) {
      const auto& row = table->table[index];
      IN_ADDR destination{};
      IN_ADDR mask{};
      IN_ADDR gateway{};
      destination.S_un.S_addr = row.dwForwardDest;
      mask.S_un.S_addr = row.dwForwardMask;
      gateway.S_un.S_addr = row.dwForwardNextHop;
      char destination_text[INET_ADDRSTRLEN]{};
      char mask_text[INET_ADDRSTRLEN]{};
      char gateway_text[INET_ADDRSTRLEN]{};
      InetNtopA(AF_INET, &destination, destination_text, sizeof(destination_text));
      InetNtopA(AF_INET, &mask, mask_text, sizeof(mask_text));
      InetNtopA(AF_INET, &gateway, gateway_text, sizeof(gateway_text));
      output << destination_text << '\t' << mask_text << '\t' << gateway_text
             << '\t' << row.dwForwardMetric1 << '\n';
    }
    output << "IPv6 routes are available through Windows Get-NetRoute diagnostics.";
    return output.str();
  }

  flutter::PluginRegistrarWindows* registrar_;
  std::unique_ptr<flutter::MethodChannel<EncodableValue>> method_channel_;
  std::unique_ptr<flutter::EventChannel<EncodableValue>> state_channel_;
  std::unique_ptr<flutter::EventChannel<EncodableValue>> stats_channel_;
  std::unique_ptr<flutter::EventSink<EncodableValue>> state_sink_;
  std::unique_ptr<flutter::EventSink<EncodableValue>> stats_sink_;
  RasEngine engine_;
  bool startup_recovery_ok_ = true;
  std::wstring startup_recovery_error_;
  DWORD startup_recovery_code_ = ERROR_SUCCESS;
  HWND window_ = nullptr;
  int window_proc_id_ = -1;
  std::thread worker_;
  std::atomic<bool> busy_{false};
  std::mutex events_mutex_;
  std::vector<EncodableMap> pending_states_;
  std::string current_profile_id_;
  std::string current_profile_name_;
  std::string current_protocol_;
  std::string current_mode_ = "full";
  bool current_auto_reconnect_ = true;
  uint64_t last_received_ = 0;
  uint64_t last_sent_ = 0;
  std::chrono::steady_clock::time_point last_stats_time_ =
      std::chrono::steady_clock::now();
};

}  // namespace esmairo

void VpnPluginRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  esmairo::VpnPlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
