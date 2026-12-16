// ESMAIRO-V Windows plugin — wires the Flutter MethodChannel to the native
// Wintun + WFP engine. Mirrors the Android VpnEngineChannel contract exactly so
// the Dart side (NativeVpnBridge) is platform-agnostic.

#include <winsock2.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <flutter/event_channel.h>
#include <esmairo_windows_vpn/esmairo_windows_vpn_plugin.h>

#include <windows.h>
#include <iphlpapi.h>
#include <memory>
#include <string>
#include <sstream>
#include <vector>
#include <algorithm>

#include "wintun_engine.h"

namespace {

std::wstring PsQuote(const std::wstring& value) {
  std::wstring escaped;
  escaped.reserve(value.size() + 2);
  escaped.push_back(L'\'');
  for (wchar_t c : value) {
    if (c == L'\'') escaped.push_back(L'\'');
    escaped.push_back(c);
  }
  escaped.push_back(L'\'');
  return escaped;
}

std::wstring GetStringArg(const flutter::EncodableMap& args, const char* key) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return L"";
  const auto* value = std::get_if<std::string>(&it->second);
  if (!value) return L"";
  if (value->empty()) return L"";
  const int count = MultiByteToWideChar(CP_UTF8, 0, value->c_str(), -1, nullptr, 0);
  std::wstring wide(count > 0 ? count : 0, L'\0');
  if (count > 0) {
    MultiByteToWideChar(CP_UTF8, 0, value->c_str(), -1, wide.data(), count);
    wide.resize(count - 1);
  }
  return wide;
}

bool RunPowerShell(const std::wstring& script, std::wstring* output) {
  SECURITY_ATTRIBUTES sa{sizeof(SECURITY_ATTRIBUTES), nullptr, TRUE};
  HANDLE child_stdin_read = nullptr, parent_stdin_write = nullptr;
  HANDLE parent_stdout_read = nullptr, child_stdout_write = nullptr;
  if (!CreatePipe(&child_stdin_read, &parent_stdin_write, &sa, 0) ||
      !CreatePipe(&parent_stdout_read, &child_stdout_write, &sa, 0)) return false;
  SetHandleInformation(parent_stdin_write, HANDLE_FLAG_INHERIT, 0);
  SetHandleInformation(parent_stdout_read, HANDLE_FLAG_INHERIT, 0);
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  startup.dwFlags = STARTF_USESTDHANDLES | STARTF_USESHOWWINDOW;
  startup.wShowWindow = SW_HIDE;
  startup.hStdInput = child_stdin_read;
  startup.hStdOutput = child_stdout_write;
  startup.hStdError = child_stdout_write;
  PROCESS_INFORMATION process{};
  std::wstring command = L"powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command -";
  const BOOL created = CreateProcessW(nullptr, command.data(), nullptr, nullptr, TRUE,
      CREATE_NO_WINDOW, nullptr, nullptr, &startup, &process);
  CloseHandle(child_stdin_read);
  CloseHandle(child_stdout_write);
  if (!created) {
    CloseHandle(parent_stdin_write); CloseHandle(parent_stdout_read); return false;
  }
  int bytes_needed = WideCharToMultiByte(CP_UTF8, 0, script.c_str(), -1, nullptr, 0, nullptr, nullptr);
  std::string utf8(bytes_needed > 0 ? bytes_needed : 0, '\0');
  if (bytes_needed > 0) {
    WideCharToMultiByte(CP_UTF8, 0, script.c_str(), -1, utf8.data(), bytes_needed, nullptr, nullptr);
    utf8.resize(bytes_needed - 1);
  }
  DWORD written = 0;
  if (!utf8.empty()) WriteFile(parent_stdin_write, utf8.data(), static_cast<DWORD>(utf8.size()), &written, nullptr);
  CloseHandle(parent_stdin_write);
  char buffer[2048]; DWORD read = 0;
  std::string captured;
  while (ReadFile(parent_stdout_read, buffer, sizeof(buffer), &read, nullptr) && read > 0) captured.append(buffer, read);
  CloseHandle(parent_stdout_read);
  WaitForSingleObject(process.hProcess, INFINITE);
  DWORD exit_code = 1; GetExitCodeProcess(process.hProcess, &exit_code);
  CloseHandle(process.hThread); CloseHandle(process.hProcess);
  if (output && !captured.empty()) {
    int chars = MultiByteToWideChar(CP_UTF8, 0, captured.data(), static_cast<int>(captured.size()), nullptr, 0);
    output->resize(chars);
    if (chars) MultiByteToWideChar(CP_UTF8, 0, captured.data(), static_cast<int>(captured.size()), output->data(), chars);
  }
  return exit_code == 0;
}

}  // namespace

namespace esmairo {

// Simple EventSink holder for the state channel.
class StateStreamHandler : public flutter::StreamHandler<flutter::EncodableValue> {
 public:
  explicit StateStreamHandler(std::shared_ptr<flutter::EventSink<flutter::EncodableValue>>* sink)
      : sink_(sink) {}
  std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>> OnListenInternal(
      const flutter::EncodableValue* arguments,
      std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&& events) override {
    *sink_ = std::move(events);
    return nullptr;
  }
  std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>> OnCancelInternal(
      const flutter::EncodableValue* arguments) override {
    *sink_ = nullptr;
    return nullptr;
  }

 private:
  std::shared_ptr<flutter::EventSink<flutter::EncodableValue>>* sink_;
};

class VpnPlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar) {
    auto plugin = std::make_unique<VpnPlugin>(registrar);
    plugin->RegisterChannels();
    registrar->AddPlugin(std::move(plugin));
  }

  void RegisterChannels() {
    auto messenger = registrar_->messenger();
    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, "esmairo_v/vpn", &flutter::StandardMethodCodec::GetInstance());
    state_channel_ = std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
        messenger, "esmairo_v/vpn/state", &flutter::StandardMethodCodec::GetInstance());

    channel_->SetMethodCallHandler(
        [this](const auto& call, auto result) {
          HandleMethodCall(call, std::move(result));
        });
    state_channel_->SetStreamHandler(
        std::make_unique<StateStreamHandler>(&state_sink_));
  }

  explicit VpnPlugin(flutter::PluginRegistrarWindows* registrar) : registrar_(registrar) {}

  void HandleMethodCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                        std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    const auto& method = call.method_name();
    if (method == "connectWindowsVpn") {
      const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
      if (!args) { result->Error("INVALID_ARGUMENT", "Missing Windows VPN profile data."); return; }
      const auto tunnel = GetStringArg(*args, "tunnelType");
      const std::vector<std::wstring> allowed = {L"Automatic", L"Pptp", L"L2tp", L"Sstp", L"Ikev2"};
      if (std::find(allowed.begin(), allowed.end(), tunnel) == allowed.end()) {
        result->Error("INVALID_ARGUMENT", "Unsupported Windows VPN tunnel type."); return;
      }
      const auto profile_id = GetStringArg(*args, "profileId");
      const auto server = GetStringArg(*args, "server");
      const auto user = GetStringArg(*args, "username");
      const auto password = GetStringArg(*args, "password");
      const auto psk = GetStringArg(*args, "preSharedKey");
      if (profile_id.empty() || server.empty()) {
        result->Error("INVALID_ARGUMENT", "Profile ID and VPN server are required."); return;
      }
      if (tunnel == L"L2tp" && psk.empty()) {
        result->Error("INVALID_ARGUMENT", "L2TP/IPsec requires the pre-shared key from your VPN provider."); return;
      }
      if (user.empty() || password.empty()) {
        result->Error("INVALID_ARGUMENT", "Enter the username and password provided by your VPN service."); return;
      }
      std::wstring safe_id;
      for (wchar_t c : profile_id) if ((c >= L'a' && c <= L'z') || (c >= L'A' && c <= L'Z') || (c >= L'0' && c <= L'9')) safe_id.push_back(c);
      const std::wstring name = L"ESMAIRO-" + safe_id;
      // Use the Windows built-in VPN service. Secrets are sent to PowerShell over
      // an inherited stdin pipe, never in its command-line arguments.
      std::wstring script = L"$ErrorActionPreference='Stop'; try { $n=" + PsQuote(name) + L"; $s=" + PsQuote(server) + L"; ";
      script += L"$old=Get-VpnConnection -Name $n -ErrorAction SilentlyContinue; if ($old) { & rasdial.exe $n /disconnect | Out-Null; Remove-VpnConnection -Name $n -Force }; ";
      script += L"$common=@{Name=$n;ServerAddress=$s;TunnelType=" + PsQuote(tunnel) + L";AuthenticationMethod=@('MSChapv2');EncryptionLevel='Required';RememberCredential=$true;Force=$true}; ";
      if (tunnel == L"L2tp") script += L"$common['L2tpPsk']=" + PsQuote(psk) + L"; ";
      script += L"Add-VpnConnection @common; $r=& rasdial.exe $n " + PsQuote(user) + L" " + PsQuote(password) +
          L"; if ($LASTEXITCODE -ne 0) { throw ('rasdial failed: ' + ($r -join ' ')) }; } catch { [Console]::Error.WriteLine($_.Exception.Message); exit 1 }";
      std::wstring output;
      if (!RunPowerShell(script, &output)) {
        result->Error("WINDOWS_VPN_FAILED", output.empty() ? "Windows could not create or connect this VPN profile. Verify the server, protocol and credentials." : std::string(output.begin(), output.end()));
        return;
      }
      windows_vpn_name_ = name;
      result->Success();
    } else if (method == "disconnectWindowsVpn") {
      if (!windows_vpn_name_.empty()) {
        std::wstring output;
        const auto script = L"$ErrorActionPreference='Stop'; & rasdial.exe " + PsQuote(windows_vpn_name_) + L" /disconnect; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }";
        if (!RunPowerShell(script, &output)) { result->Error("WINDOWS_VPN_DISCONNECT_FAILED", "Windows VPN disconnect failed."); return; }
        windows_vpn_name_.clear();
      }
      result->Success();
    } else if (method == "connect") {
      // Wintun only creates a virtual network adapter. This build does not link
      // an OpenVPN/WireGuard/IKEv2 packet transport, so starting it would create
      // a black-hole interface and falsely report a VPN connection. Fail closed.
      result->Error("BACKEND_UNAVAILABLE",
                    "No VPN protocol transport is linked in this build. No connection was started.");
    } else if (method == "disconnect") {
      // No session is started while the protocol backend is unavailable.
      result->Success();
    } else if (method == "reconnectLast") {
      result->Error("BACKEND_UNAVAILABLE",
                    "No VPN protocol transport is linked in this build.");
    } else if (method == "listApps") {
      result->Success(flutter::EncodableValue(std::vector<flutter::EncodableValue>{}));
    } else if (method == "getRouteTable") {
      ULONG bytes = 0;
      DWORD status = GetIpForwardTable(nullptr, &bytes, FALSE);
      if (status != ERROR_INSUFFICIENT_BUFFER || bytes == 0) {
        result->Success(flutter::EncodableValue(std::string("(route table unavailable)")));
        return;
      }
      std::vector<BYTE> storage(bytes);
      auto* table = reinterpret_cast<MIB_IPFORWARDTABLE*>(storage.data());
      status = GetIpForwardTable(table, &bytes, FALSE);
      if (status != NO_ERROR) {
        result->Success(flutter::EncodableValue(std::string("(route table unavailable)")));
        return;
      }
      std::ostringstream routes;
      routes << "IPv4 routes: " << table->dwNumEntries;
      result->Success(flutter::EncodableValue(routes.str()));
    } else if (method == "getDnsStatus") {
      flutter::EncodableMap m;
      m[flutter::EncodableValue("status")] = flutter::EncodableValue("ok");
      result->Success(flutter::EncodableValue(m));
    } else if (method == "simulateNetworkChange") {
      result->Success();
    } else {
      result->NotImplemented();
    }
  }

 private:
  flutter::PluginRegistrarWindows* registrar_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> state_channel_;
  WintunEngine engine_;
  WfpFilter wfp_;
  std::shared_ptr<flutter::EventSink<flutter::EncodableValue>> state_sink_;
  std::wstring windows_vpn_name_;
};

}  // namespace esmairo

void EsmairoWindowsVpnPluginRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  auto* plugin_registrar = flutter::PluginRegistrarManager::GetInstance()
      ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar);
  esmairo::VpnPlugin::RegisterWithRegistrar(plugin_registrar);
}
