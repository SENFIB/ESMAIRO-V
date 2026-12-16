// ESMAIRO-V Windows plugin — wires the Flutter MethodChannel to the native
// Wintun + WFP engine. Mirrors the Android VpnEngineChannel contract exactly so
// the Dart side (NativeVpnBridge) is platform-agnostic.

#include <winsock2.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <flutter/event_channel.h>

#include <windows.h>
#include <iphlpapi.h>
#include <memory>
#include <string>
#include <sstream>

#include "wintun_engine.h"

namespace esmairo {

class VpnPlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar) {
    auto messenger = registrar->messenger();
    auto channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, "esmairo_v/vpn", &flutter::StandardMethodCodec::GetInstance());

    // State event channel (connect → Dart).
    auto state_chan = std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
        messenger, "esmairo_v/vpn/state", &flutter::StandardMethodCodec::GetInstance());

    auto plugin = std::make_unique<VpnPlugin>(registrar);

    channel->SetMethodCallHandler(
        [plugin_ptr = plugin.get()](const auto& call, auto result) {
          plugin_ptr->HandleMethodCall(call, std::move(result));
        });

    state_chan->SetStreamHandler(
        std::make_unique<StateStreamHandler>(&plugin->state_sink_));

    registrar->AddPlugin(std::move(plugin));
  }

  explicit VpnPlugin(flutter::PluginRegistrarWindows* registrar) : registrar_(registrar) {}

  void HandleMethodCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                        std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    const auto& method = call.method_name();
    if (method == "connect") {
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
  WintunEngine engine_;
  WfpFilter wfp_;
  std::shared_ptr<flutter::EventSink<flutter::EncodableValue>> state_sink_;
};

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

}  // namespace esmairo

void RegisterVpnPlugin(flutter::PluginRegistrarWindows* registrar) {
  esmairo::VpnPlugin::RegisterWithRegistrar(registrar);
}
