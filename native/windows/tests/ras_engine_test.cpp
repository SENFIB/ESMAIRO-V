#include "ras_engine.h"

#include <raserror.h>

#include <condition_variable>
#include <deque>
#include <iostream>
#include <mutex>
#include <string>
#include <thread>
#include <utility>
#include <vector>

namespace {

constexpr DWORD kVpnStrategySstpOnly = 5;
constexpr DWORD kVpnStrategyIkev2Only = 7;

struct StatusResponse {
  DWORD result;
  RASCONNSTATE state;
};

class FakeRasApi final : public esmairo::RasApi {
 public:
  DWORD ValidateEntryName(const wchar_t* entry_name) override {
    validated_name = entry_name;
    return validate_result;
  }

  DWORD SetEntryProperties(const wchar_t* entry_name,
                           RASENTRYW* entry) override {
    configured_name = entry_name;
    configured_entry = *entry;
    ++set_entry_calls;
    return set_entry_result;
  }

  DWORD SetCredentials(const wchar_t*,
                       RASCREDENTIALSW* credentials) override {
    credential_masks.push_back(credentials->dwMask);
    credential_users.emplace_back(credentials->szUserName);
    credential_passwords.emplace_back(credentials->szPassword);
    if (!credential_results.empty()) {
      const DWORD result = credential_results.front();
      credential_results.pop_front();
      return result;
    }
    return ERROR_SUCCESS;
  }

  DWORD Dial(RASDIALPARAMSW* parameters, HRASCONN* connection) override {
    dial_entry = parameters->szEntryName;
    dial_user = parameters->szUserName;
    dial_password = parameters->szPassword;
    ++dial_calls;
    if (dial_sets_handle) *connection = handle;
    if (block_dial) {
      std::unique_lock<std::mutex> lock(dial_mutex);
      dial_started = true;
      dial_cv.notify_all();
      dial_cv.wait(lock, [this]() { return hang_up_requested; });
      return ERROR_OPERATION_ABORTED;
    }
    return dial_result;
  }

  void WaitForDial() {
    std::unique_lock<std::mutex> lock(dial_mutex);
    dial_cv.wait(lock, [this]() { return dial_started; });
  }

  DWORD GetConnectStatus(HRASCONN, RASCONNSTATUSW* status) override {
    ++status_calls;
    StatusResponse response = default_status;
    if (!status_responses.empty()) {
      response = status_responses.front();
      status_responses.pop_front();
    }
    status->rasconnstate = response.state;
    return response.result;
  }

  DWORD HangUp(HRASCONN connection) override {
    hung_up_handles.push_back(connection);
    ++hang_up_calls;
    {
      std::lock_guard<std::mutex> lock(dial_mutex);
      hang_up_requested = true;
    }
    dial_cv.notify_all();
    return hang_up_result;
  }

  DWORD EnumerateConnections(
      std::vector<esmairo::RasConnectionInfo>* connections) override {
    *connections = enumerated_connections;
    if (block_dial) {
      std::lock_guard<std::mutex> lock(dial_mutex);
      if (dial_started) {
        connections->push_back(
            {handle, L"ESMAIRO-V-profile-123"});
      }
    }
    return enumerate_connections_result;
  }

  DWORD EnumerateEntries(std::vector<std::wstring>* entry_names) override {
    *entry_names = enumerated_entries;
    return enumerate_entries_result;
  }

  DWORD DeleteEntry(const wchar_t* entry_name) override {
    deleted_names.emplace_back(entry_name);
    if (!delete_results.empty()) {
      const DWORD result = delete_results.front();
      delete_results.pop_front();
      return result;
    }
    return delete_result;
  }

  DWORD GetConnectionStatistics(HRASCONN, RAS_STATS* stats) override {
    ++stats_calls;
    stats->dwBytesRcved = received;
    stats->dwBytesXmited = sent;
    return stats_result;
  }

  void SleepFor(DWORD) override { ++sleep_calls; }

  DWORD validate_result = ERROR_SUCCESS;
  DWORD set_entry_result = ERROR_SUCCESS;
  std::deque<DWORD> credential_results;
  DWORD dial_result = ERROR_SUCCESS;
  bool block_dial = false;
  std::mutex dial_mutex;
  std::condition_variable dial_cv;
  bool dial_started = false;
  bool hang_up_requested = false;
  bool dial_sets_handle = true;
  HRASCONN handle = reinterpret_cast<HRASCONN>(static_cast<UINT_PTR>(1));
  std::deque<StatusResponse> status_responses;
  StatusResponse default_status{ERROR_INVALID_HANDLE, RASCS_Disconnected};
  DWORD hang_up_result = ERROR_SUCCESS;
  DWORD enumerate_connections_result = ERROR_SUCCESS;
  DWORD enumerate_entries_result = ERROR_SUCCESS;
  std::vector<esmairo::RasConnectionInfo> enumerated_connections;
  std::vector<std::wstring> enumerated_entries;
  DWORD delete_result = ERROR_SUCCESS;
  std::deque<DWORD> delete_results;
  DWORD stats_result = ERROR_SUCCESS;
  DWORD received = 1234;
  DWORD sent = 5678;

  int set_entry_calls = 0;
  int dial_calls = 0;
  int status_calls = 0;
  int hang_up_calls = 0;
  int stats_calls = 0;
  int sleep_calls = 0;
  std::wstring validated_name;
  std::wstring configured_name;
  RASENTRYW configured_entry{};
  std::vector<DWORD> credential_masks;
  std::vector<std::wstring> credential_users;
  std::vector<std::wstring> credential_passwords;
  std::wstring dial_entry;
  std::wstring dial_user;
  std::wstring dial_password;
  std::vector<HRASCONN> hung_up_handles;
  std::vector<std::wstring> deleted_names;
};

class FakeRouteApi final : public esmairo::RouteApi {
 public:
  DWORD ResolveDomain(
      const std::wstring&,
      std::vector<esmairo::ResolvedPrefix>*) override {
    return ERROR_NOT_SUPPORTED;
  }

  DWORD BestDirectPath(const esmairo::ResolvedPrefix&,
                       esmairo::RoutePath*) override {
    return ERROR_NOT_SUPPORTED;
  }

  DWORD TunnelInterface(HRASCONN connection,
                        uint64_t* interface_luid) override {
    tunnel_connection = connection;
    *interface_luid = 77;
    ++tunnel_calls;
    return ERROR_SUCCESS;
  }

  DWORD AddRoute(const esmairo::OwnedRoute& route) override {
    installed_luids.push_back(route.path.interface_luid);
    return add_result;
  }

  DWORD DeleteRoute(const esmairo::OwnedRoute& route) override {
    deleted_tokens.push_back(route.metric);
    return delete_result;
  }

  DWORD add_result = ERROR_SUCCESS;
  DWORD delete_result = ERROR_SUCCESS;
  int tunnel_calls = 0;
  HRASCONN tunnel_connection = nullptr;
  std::vector<uint64_t> installed_luids;
  std::vector<uint32_t> deleted_tokens;
};

int failures = 0;

void Check(bool condition, const char* description) {
  if (!condition) {
    std::cerr << "FAILED: " << description << '\n';
    ++failures;
  }
}

esmairo::RasConnectConfig Config(const wchar_t* protocol) {
  esmairo::RasConnectConfig config;
  config.profile_id = L"profile-{123}";
  config.server = L"vpn.example.test";
  config.protocol = protocol;
  config.username = L"alice";
  config.password = L"correct horse battery staple";
  if (config.protocol == L"l2tpIpsec") config.pre_shared_key = L"test-psk";
  return config;
}

bool Connect(esmairo::RasEngine* engine,
             const esmairo::RasConnectConfig& config, DWORD* code = nullptr) {
  std::wstring error;
  DWORD local_code = ERROR_SUCCESS;
  const bool connected = engine->Connect(config, &error, &local_code);
  if (code != nullptr) *code = local_code;
  return connected;
}

bool Reconnect(esmairo::RasEngine* engine, DWORD* code = nullptr) {
  std::wstring error;
  DWORD local_code = ERROR_SUCCESS;
  const bool connected = engine->Reconnect(&error, &local_code);
  if (code != nullptr) *code = local_code;
  return connected;
}

bool Disconnect(esmairo::RasEngine* engine, DWORD* code = nullptr) {
  std::wstring error;
  DWORD local_code = ERROR_SUCCESS;
  const bool disconnected = engine->Disconnect(&error, &local_code);
  if (code != nullptr) *code = local_code;
  return disconnected;
}

void TestIkev2LifecycleAndStats() {
  FakeRasApi api;
  api.status_responses.push_back({ERROR_SUCCESS, RASCS_Connected});
  api.status_responses.push_back({ERROR_INVALID_HANDLE, RASCS_Disconnected});
  esmairo::RasEngine engine(&api);

  Check(Connect(&engine, Config(L"ikev2")), "IKEv2 connect succeeds");
  Check(engine.connected(), "engine records connected state");
  Check(api.configured_name == L"ESMAIRO-V-profile-123",
        "profile ID becomes a stable owned entry name");
  Check(api.configured_entry.dwVpnStrategy == kVpnStrategyIkev2Only,
        "IKEv2-only strategy is configured");
  Check((api.configured_entry.dwfOptions & RASEO_RequireEAP) != 0,
        "IKEv2 requires EAP");
  Check((api.configured_entry.dwfOptions & RASEO_RemoteDefaultGateway) != 0,
        "IPv4 remote default gateway is configured");
  Check((api.configured_entry.dwfOptions2 &
         RASEO2_IPv6RemoteDefaultGateway) != 0,
        "IPv6 remote default gateway is configured");
  Check((api.configured_entry.dwfNetProtocols & RASNP_Ip) != 0 &&
            (api.configured_entry.dwfNetProtocols & RASNP_Ipv6) != 0,
        "IPv4 and IPv6 are negotiated");
  Check(api.credential_masks.size() == 1 &&
            api.credential_masks[0] == (RASCM_UserName | RASCM_Password),
        "username/password credentials are written once");
  Check(api.dial_user == L"alice" &&
            api.dial_password == L"correct horse battery staple",
        "dial receives the requested credentials");

  esmairo::RasTransferStats stats;
  std::wstring stats_error;
  DWORD stats_code = ERROR_SUCCESS;
  Check(engine.GetStats(&stats, &stats_error, &stats_code),
        "connected statistics succeed");
  Check(stats.received == 1234 && stats.sent == 5678,
        "native byte counters are preserved");

  Check(Disconnect(&engine), "IKEv2 disconnect succeeds");
  Check(!engine.connected(), "engine records disconnected state");
  Check(api.hang_up_calls == 1, "disconnect hangs up exactly once");
  Check(api.deleted_names.size() == 1,
        "disconnect deletes the ephemeral entry");
}

void TestProtocolSpecificProfiles() {
  {
    FakeRasApi api;
    api.status_responses.push_back({ERROR_SUCCESS, RASCS_Connected});
    api.status_responses.push_back(
        {ERROR_INVALID_HANDLE, RASCS_Disconnected});
    esmairo::RasEngine engine(&api);
    Check(Connect(&engine, Config(L"l2tpIpsec")), "L2TP connect succeeds");
    Check(api.configured_entry.dwVpnStrategy == VS_L2tpOnly,
          "L2TP-only strategy is configured");
    Check((api.configured_entry.dwfOptions2 & RASEO2_UsePreSharedKey) != 0,
          "L2TP PSK mode is configured");
    Check(api.credential_masks.size() == 2 &&
              api.credential_masks[1] == RASCM_PreSharedKey &&
              api.credential_passwords[1] == L"test-psk",
          "L2TP pre-shared key is written separately");
    Check(Disconnect(&engine), "L2TP disconnect succeeds");
  }
  {
    FakeRasApi api;
    api.status_responses.push_back({ERROR_SUCCESS, RASCS_Connected});
    api.status_responses.push_back(
        {ERROR_INVALID_HANDLE, RASCS_Disconnected});
    esmairo::RasEngine engine(&api);
    Check(Connect(&engine, Config(L"sstp")), "SSTP connect succeeds");
    Check(api.configured_entry.dwVpnStrategy == kVpnStrategySstpOnly,
          "SSTP-only strategy is configured");
    Check((api.configured_entry.dwfOptions & RASEO_RequireMsCHAP2) != 0,
          "SSTP requires MS-CHAPv2");
    Check(Disconnect(&engine), "SSTP disconnect succeeds");
  }
}

void TestInvalidAndFailedDialCleanup() {
  {
    FakeRasApi api;
    esmairo::RasEngine engine(&api);
    auto config = Config(L"l2tpIpsec");
    config.pre_shared_key.clear();
    DWORD code = ERROR_SUCCESS;
    Check(!Connect(&engine, config, &code), "L2TP without PSK is rejected");
    Check(code == ERROR_INVALID_PARAMETER,
          "missing L2TP PSK has an identifiable error");
    Check(api.set_entry_calls == 0,
          "invalid L2TP profile creates no phonebook entry");
  }
  {
    FakeRasApi api;
    api.dial_result = ERROR_AUTHENTICATION_FAILURE;
    api.dial_sets_handle = false;
    esmairo::RasEngine engine(&api);
    DWORD code = ERROR_SUCCESS;
    Check(!Connect(&engine, Config(L"ikev2"), &code),
          "authentication failure is returned");
    Check(code == ERROR_AUTHENTICATION_FAILURE,
          "authentication failure preserves the RAS code");
    Check(api.deleted_names.size() == 1,
          "failed dial deletes credentials and entry");
  }
  {
    FakeRasApi api;
    api.dial_result = ERROR_AUTHENTICATION_FAILURE;
    api.dial_sets_handle = true;
    api.status_responses.push_back(
        {ERROR_INVALID_HANDLE, RASCS_Disconnected});
    esmairo::RasEngine engine(&api);
    Check(!Connect(&engine, Config(L"ikev2")),
          "failed dial with a returned handle is rejected");
    Check(api.hang_up_calls == 1,
          "failed dial handle is explicitly hung up");
    Check(api.deleted_names.size() == 1,
          "failed dial handle cleanup deletes the entry");
  }
}

void TestConnectionVerificationAndDisconnectFailures() {
  {
    FakeRasApi api;
    api.status_responses.push_back({ERROR_SUCCESS, RASCS_Authenticate});
    api.status_responses.push_back(
        {ERROR_INVALID_HANDLE, RASCS_Disconnected});
    esmairo::RasEngine engine(&api);
    DWORD code = ERROR_SUCCESS;
    Check(!Connect(&engine, Config(L"sstp"), &code),
          "non-connected post-dial state is rejected");
    Check(code == ERROR_NO_CONNECTION,
          "post-dial verification reports no connection");
    Check(api.hang_up_calls == 1 && api.deleted_names.size() == 1,
          "post-dial verification failure is cleaned up");
  }
  {
    FakeRasApi api;
    api.status_responses.push_back({ERROR_SUCCESS, RASCS_Connected});
    api.hang_up_result = ERROR_ACCESS_DENIED;
    esmairo::RasEngine engine(&api);
    Check(Connect(&engine, Config(L"ikev2")),
          "connect before hang-up failure succeeds");
    DWORD code = ERROR_SUCCESS;
    Check(!Disconnect(&engine, &code), "hang-up failure is reported");
    Check(code == ERROR_ACCESS_DENIED,
          "hang-up failure preserves the native code");
    Check(engine.connected(), "failed hang-up preserves connected state");
    Check(api.deleted_names.empty(),
          "entry is not deleted while hang-up failed");
    api.hang_up_result = ERROR_SUCCESS;
    api.status_responses.push_back(
        {ERROR_INVALID_HANDLE, RASCS_Disconnected});
    Check(Disconnect(&engine), "hang-up can be retried");
  }
  {
    FakeRasApi api;
    api.status_responses.push_back({ERROR_SUCCESS, RASCS_Connected});
    api.default_status = {ERROR_SUCCESS, RASCS_Connected};
    esmairo::RasEngine engine(&api);
    Check(Connect(&engine, Config(L"ikev2")),
          "connect before disconnect timeout succeeds");
    DWORD code = ERROR_SUCCESS;
    Check(!Disconnect(&engine, &code), "disconnect timeout is reported");
    Check(code == ERROR_TIMEOUT, "disconnect timeout has a stable native code");
    Check(engine.connected(), "timeout retains state for cleanup retry");
    Check(api.deleted_names.empty(),
          "timeout does not delete an active entry");
    api.default_status = {ERROR_INVALID_HANDLE, RASCS_Disconnected};
    Check(Disconnect(&engine), "timed-out cleanup can be retried");
  }
}

void TestOwnedStateRecovery() {
  {
    FakeRasApi api;
    const HRASCONN owned =
        reinterpret_cast<HRASCONN>(static_cast<UINT_PTR>(10));
    const HRASCONN unrelated =
        reinterpret_cast<HRASCONN>(static_cast<UINT_PTR>(11));
    api.enumerated_connections = {
        {owned, L"ESMAIRO-V-stale"},
        {unrelated, L"User VPN"},
    };
    api.enumerated_entries = {L"ESMAIRO-V-stale", L"User VPN"};
    api.status_responses.push_back(
        {ERROR_INVALID_HANDLE, RASCS_Disconnected});
    esmairo::RasEngine engine(&api);
    std::wstring error;
    DWORD code = ERROR_SUCCESS;
    Check(engine.RecoverOwnedState(&error, &code),
          "startup recovery succeeds");
    Check(api.hung_up_handles.size() == 1 &&
              api.hung_up_handles[0] == owned,
          "startup recovery hangs up only owned connections");
    Check(api.deleted_names.size() == 1 &&
              api.deleted_names[0] == L"ESMAIRO-V-stale",
          "startup recovery deletes only owned entries");
  }
  {
    FakeRasApi api;
    api.enumerate_connections_result = ERROR_ACCESS_DENIED;
    esmairo::RasEngine engine(&api);
    std::wstring error;
    DWORD code = ERROR_SUCCESS;
    Check(!engine.RecoverOwnedState(&error, &code),
          "startup enumeration failure is reported");
    Check(code == ERROR_ACCESS_DENIED,
          "startup recovery preserves enumeration error code");
  }
}

void TestSplitRouteIntegrationAndCleanupOrdering() {
  FakeRasApi ras;
  FakeRouteApi routes;
  ras.status_responses.push_back({ERROR_SUCCESS, RASCS_Connected});
  ras.status_responses.push_back({ERROR_INVALID_HANDLE, RASCS_Disconnected});
  esmairo::RasEngine engine(&ras, &routes);
  auto config = Config(L"ikev2");
  config.tunnel_mode = L"split";
  esmairo::NativeRouteRule rule;
  rule.type = esmairo::RouteRuleType::kIp;
  rule.target = L"10.20.0.0/16";
  rule.route = esmairo::RouteChoice::kVpn;
  config.route_rules.push_back(rule);

  Check(Connect(&engine, config), "split RAS connection succeeds");
  Check((ras.configured_entry.dwfOptions & RASEO_RemoteDefaultGateway) == 0,
        "split mode leaves the IPv4 default route direct");
  Check((ras.configured_entry.dwfOptions2 &
         RASEO2_IPv6RemoteDefaultGateway) == 0,
        "split mode leaves the IPv6 default route direct");
  Check(routes.tunnel_calls == 1 && routes.installed_luids.size() == 1 &&
            routes.installed_luids[0] == 77,
        "split prefix is installed on the verified RAS interface");
  Check(Disconnect(&engine), "split RAS disconnect succeeds");
  Check(routes.deleted_tokens.size() == 1,
        "owned route is removed during disconnect");
  Check(ras.hang_up_calls == 1,
        "RAS tunnel is hung up after route cleanup succeeds");
}

void TestRouteCleanupFailureKeepsTunnelForRetry() {
  FakeRasApi ras;
  FakeRouteApi routes;
  ras.status_responses.push_back({ERROR_SUCCESS, RASCS_Connected});
  esmairo::RasEngine engine(&ras, &routes);
  auto config = Config(L"ikev2");
  config.tunnel_mode = L"split";
  esmairo::NativeRouteRule rule;
  rule.type = esmairo::RouteRuleType::kIp;
  rule.target = L"2001:db8:55::/48";
  rule.route = esmairo::RouteChoice::kVpn;
  config.route_rules.push_back(rule);
  Check(Connect(&engine, config),
        "connect before route cleanup failure succeeds");

  routes.delete_result = ERROR_ACCESS_DENIED;
  DWORD code = ERROR_SUCCESS;
  Check(!Disconnect(&engine, &code),
        "route cleanup failure is reported before hang-up");
  Check(code == ERROR_ACCESS_DENIED,
        "route cleanup preserves native failure");
  Check(engine.connected(),
        "tunnel remains connected while route ownership is unresolved");
  Check(ras.hang_up_calls == 0,
        "RAS is not disconnected before route cleanup");

  routes.delete_result = ERROR_SUCCESS;
  ras.status_responses.push_back({ERROR_INVALID_HANDLE, RASCS_Disconnected});
  Check(Disconnect(&engine), "route cleanup and disconnect can be retried");
  Check(ras.hang_up_calls == 1,
        "retry hangs up after deleting the route");
}

void TestLossReconnectReusesWindowsCredentialsAndRoutes() {
  FakeRasApi ras;
  FakeRouteApi routes;
  ras.status_responses.push_back({ERROR_SUCCESS, RASCS_Connected});
  ras.status_responses.push_back({ERROR_INVALID_HANDLE, RASCS_Disconnected});
  ras.status_responses.push_back({ERROR_SUCCESS, RASCS_Connected});
  ras.status_responses.push_back({ERROR_INVALID_HANDLE, RASCS_Disconnected});
  esmairo::RasEngine engine(&ras, &routes);
  auto config = Config(L"ikev2");
  config.tunnel_mode = L"split";
  esmairo::NativeRouteRule rule;
  rule.type = esmairo::RouteRuleType::kIp;
  rule.target = L"10.88.0.0/16";
  rule.route = esmairo::RouteChoice::kVpn;
  config.route_rules.push_back(rule);

  Check(Connect(&engine, config), "connection before monitored loss succeeds");
  Check(Reconnect(&engine), "lost RAS tunnel reconnect succeeds");
  Check(engine.connected(), "successful recovery restores connected state");
  Check(ras.dial_calls == 2, "recovery performs exactly one additional dial");
  Check(ras.set_entry_calls == 1 && ras.credential_masks.size() == 1,
        "recovery reuses the Windows-managed entry and credentials");
  Check(ras.dial_user.empty() && ras.dial_password.empty(),
        "recovery passes no plaintext credentials to RasDial");
  Check(ras.deleted_names.empty(),
        "recoverable entry is retained while reconnecting");
  Check(routes.installed_luids.size() == 2 &&
            routes.deleted_tokens.size() == 1,
        "recovery removes and reinstalls the owned route policy");
  Check(Disconnect(&engine), "recovered tunnel cleanup succeeds");
  Check(ras.deleted_names.size() == 1,
        "final disconnect deletes the recoverable entry");
  Check(routes.deleted_tokens.size() == 2,
        "final disconnect removes the recovered route");
}

void TestDeleteRetryAndReconnect() {
  {
    FakeRasApi api;
    api.status_responses.push_back({ERROR_SUCCESS, RASCS_Connected});
    api.status_responses.push_back(
        {ERROR_INVALID_HANDLE, RASCS_Disconnected});
    api.delete_results.push_back(ERROR_ACCESS_DENIED);
    api.delete_results.push_back(ERROR_SUCCESS);
    esmairo::RasEngine engine(&api);
    Check(Connect(&engine, Config(L"ikev2")),
          "connect before delete failure succeeds");
    DWORD code = ERROR_SUCCESS;
    Check(!Disconnect(&engine, &code), "entry deletion failure is reported");
    Check(code == ERROR_ACCESS_DENIED,
          "entry deletion preserves the native error");
    Check(!engine.connected(), "tunnel is down even when entry deletion fails");
    Check(Disconnect(&engine), "entry deletion can be retried");
    Check(api.deleted_names.size() == 2,
          "retry attempts entry deletion again");
  }
  {
    FakeRasApi api;
    api.status_responses.push_back({ERROR_SUCCESS, RASCS_Connected});
    api.status_responses.push_back(
        {ERROR_INVALID_HANDLE, RASCS_Disconnected});
    api.status_responses.push_back({ERROR_SUCCESS, RASCS_Connected});
    api.status_responses.push_back(
        {ERROR_INVALID_HANDLE, RASCS_Disconnected});
    esmairo::RasEngine engine(&api);
    Check(Connect(&engine, Config(L"sstp")), "first connection succeeds");
    Check(Disconnect(&engine), "first cleanup succeeds");
    Check(Connect(&engine, Config(L"sstp")), "reconnection succeeds");
    Check(Disconnect(&engine), "reconnection cleanup succeeds");
    Check(api.dial_calls == 2 && api.deleted_names.size() == 2,
          "reconnect runs two complete lifecycles");
  }
}

void TestDisconnectCancelsInflightDial() {
  FakeRasApi api;
  api.block_dial = true;
  esmairo::RasEngine engine(&api);
  DWORD connect_code = ERROR_SUCCESS;
  bool connected = false;
  std::thread worker([&]() {
    connected = Connect(&engine, Config(L"ikev2"), &connect_code);
  });
  api.WaitForDial();

  DWORD disconnect_code = ERROR_SUCCESS;
  Check(Disconnect(&engine, &disconnect_code),
        "disconnect requests cancellation without waiting for the dial worker");
  worker.join();
  Check(!connected, "cancelled dial never reports connected");
  Check(!engine.connected(), "cancelled engine remains disconnected");
  Check(connect_code == ERROR_OPERATION_ABORTED,
        "cancellation preserves a bounded native error");
  Check(api.hang_up_calls >= 1, "cancellation hangs up the in-flight RAS handle");
}

}  // namespace

int main() {
  TestIkev2LifecycleAndStats();
  TestProtocolSpecificProfiles();
  TestInvalidAndFailedDialCleanup();
  TestConnectionVerificationAndDisconnectFailures();
  TestOwnedStateRecovery();
  TestSplitRouteIntegrationAndCleanupOrdering();
  TestRouteCleanupFailureKeepsTunnelForRetry();
  TestLossReconnectReusesWindowsCredentialsAndRoutes();
  TestDeleteRetryAndReconnect();
  TestDisconnectCancelsInflightDial();
  if (failures != 0) {
    std::cerr << failures << " native RAS lifecycle assertion(s) failed.\n";
    return 1;
  }
  std::cout << "All native RAS lifecycle assertions passed.\n";
  return 0;
}
