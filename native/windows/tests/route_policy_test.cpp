#include "route_policy.h"

#include <ws2tcpip.h>

#include <deque>
#include <iostream>
#include <string>
#include <utility>
#include <vector>

namespace {

esmairo::ResolvedPrefix Prefix(const wchar_t* address,
                               unsigned char prefix_length) {
  esmairo::ResolvedPrefix prefix;
  if (InetPtonW(AF_INET, address,
                prefix.address.bytes.data()) == 1) {
    prefix.address.family = AF_INET;
  } else {
    InetPtonW(AF_INET6, address, prefix.address.bytes.data());
    prefix.address.family = AF_INET6;
  }
  prefix.prefix_length = prefix_length;
  return prefix;
}

class FakeRouteApi final : public esmairo::RouteApi {
 public:
  DWORD ResolveDomain(
      const std::wstring& domain,
      std::vector<esmairo::ResolvedPrefix>* prefixes) override {
    resolved_domains.push_back(domain);
    if (resolve_result != ERROR_SUCCESS) return resolve_result;
    *prefixes = domain_prefixes;
    return ERROR_SUCCESS;
  }

  DWORD BestDirectPath(const esmairo::ResolvedPrefix& destination,
                       esmairo::RoutePath* path) override {
    direct_destinations.push_back(destination);
    if (best_path_result != ERROR_SUCCESS) return best_path_result;
    path->interface_luid =
        destination.address.family == AF_INET ? 10 : 20;
    path->next_hop.family = destination.address.family;
    return ERROR_SUCCESS;
  }

  DWORD TunnelInterface(HRASCONN connection,
                        uint64_t* interface_luid) override {
    ++tunnel_interface_calls;
    tunnel_connection = connection;
    if (tunnel_result != ERROR_SUCCESS) return tunnel_result;
    *interface_luid = 99;
    return ERROR_SUCCESS;
  }

  DWORD AddRoute(const esmairo::OwnedRoute& route) override {
    added_destinations.push_back(route.destination);
    added_paths.push_back(route.path);
    DWORD result = ERROR_SUCCESS;
    if (!add_results.empty()) {
      result = add_results.front();
      add_results.pop_front();
    }
    return result;
  }

  DWORD DeleteRoute(const esmairo::OwnedRoute& route) override {
    deleted_tokens.push_back(route.metric);
    if (!delete_results.empty()) {
      const DWORD result = delete_results.front();
      delete_results.pop_front();
      return result;
    }
    return ERROR_SUCCESS;
  }

  DWORD resolve_result = ERROR_SUCCESS;
  DWORD best_path_result = ERROR_SUCCESS;
  DWORD tunnel_result = ERROR_SUCCESS;
  std::vector<esmairo::ResolvedPrefix> domain_prefixes;
  std::deque<DWORD> add_results;
  std::deque<DWORD> delete_results;
  std::vector<std::wstring> resolved_domains;
  std::vector<esmairo::ResolvedPrefix> direct_destinations;
  std::vector<esmairo::ResolvedPrefix> added_destinations;
  std::vector<esmairo::RoutePath> added_paths;
  std::vector<uint32_t> deleted_tokens;
  int tunnel_interface_calls = 0;
  HRASCONN tunnel_connection = nullptr;
};

class FakeRouteJournal final : public esmairo::RouteJournal {
 public:
  DWORD Load(std::vector<esmairo::OwnedRoute>* routes) override {
    ++load_calls;
    if (load_result != ERROR_SUCCESS) return load_result;
    *routes = persisted;
    return ERROR_SUCCESS;
  }

  DWORD Save(const std::vector<esmairo::OwnedRoute>& routes) override {
    ++save_calls;
    if (!save_results.empty()) {
      const DWORD result = save_results.front();
      save_results.pop_front();
      if (result != ERROR_SUCCESS) return result;
    }
    persisted = routes;
    snapshots.push_back(routes);
    return ERROR_SUCCESS;
  }

  DWORD load_result = ERROR_SUCCESS;
  std::deque<DWORD> save_results;
  std::vector<esmairo::OwnedRoute> persisted;
  std::vector<std::vector<esmairo::OwnedRoute>> snapshots;
  int load_calls = 0;
  int save_calls = 0;
};

int failures = 0;

void Check(bool condition, const char* description) {
  if (!condition) {
    std::cerr << "FAILED: " << description << '\n';
    ++failures;
  }
}

bool Prepare(esmairo::RoutePolicy* policy,
             const std::vector<esmairo::NativeRouteRule>& rules,
             DWORD* code = nullptr) {
  std::wstring error;
  DWORD local_code = ERROR_SUCCESS;
  const bool result = policy->Prepare(rules, &error, &local_code);
  if (code != nullptr) *code = local_code;
  return result;
}

bool Apply(esmairo::RoutePolicy* policy, DWORD* code = nullptr) {
  std::wstring error;
  DWORD local_code = ERROR_SUCCESS;
  const auto connection =
      reinterpret_cast<HRASCONN>(static_cast<UINT_PTR>(42));
  const bool result = policy->Apply(connection, &error, &local_code);
  if (code != nullptr) *code = local_code;
  return result;
}

bool Cleanup(esmairo::RoutePolicy* policy, DWORD* code = nullptr) {
  std::wstring error;
  DWORD local_code = ERROR_SUCCESS;
  const bool result = policy->Cleanup(&error, &local_code);
  if (code != nullptr) *code = local_code;
  return result;
}

esmairo::NativeRouteRule Ip(const wchar_t* target,
                            esmairo::RouteChoice choice) {
  esmairo::NativeRouteRule rule;
  rule.type = esmairo::RouteRuleType::kIp;
  rule.target = target;
  rule.route = choice;
  return rule;
}

esmairo::NativeRouteRule Domain(const wchar_t* target,
                                esmairo::RouteChoice choice) {
  esmairo::NativeRouteRule rule;
  rule.type = esmairo::RouteRuleType::kDomain;
  rule.target = target;
  rule.route = choice;
  return rule;
}

void TestVpnIpv4Ipv6AndRangeLifecycle() {
  FakeRouteApi api;
  esmairo::RoutePolicy policy(&api);
  const std::vector<esmairo::NativeRouteRule> rules{
      Ip(L"10.0.0.0/24", esmairo::RouteChoice::kVpn),
      Ip(L"2001:db8::/32", esmairo::RouteChoice::kVpn),
      Ip(L"192.168.1.1-192.168.1.3", esmairo::RouteChoice::kVpn),
  };
  Check(Prepare(&policy, rules), "IPv4, IPv6, and range policy prepares");
  Check(policy.prepared_route_count() == 4,
        "three-address range is represented by two CIDR routes");
  Check(api.direct_destinations.empty(),
        "VPN routes do not snapshot direct paths");
  Check(Apply(&policy), "VPN routes apply transactionally");
  Check(api.tunnel_interface_calls == 1,
        "RAS tunnel interface is resolved exactly once");
  Check(api.added_paths.size() == 4,
        "every prepared VPN prefix is installed");
  for (const auto& path : api.added_paths) {
    Check(path.interface_luid == 99,
          "VPN routes use the resolved RAS interface");
  }
  Check(Cleanup(&policy), "VPN routes clean up");
  Check(api.deleted_tokens.size() == 4,
        "cleanup removes every installed route");
  Check(!policy.active(), "policy is inactive after cleanup");
}

void TestDomainDirectPathSnapshotAndCleanupRetry() {
  FakeRouteApi api;
  api.domain_prefixes = {Prefix(L"203.0.113.9", 32),
                         Prefix(L"2001:db8::9", 128)};
  esmairo::RoutePolicy policy(&api);
  Check(Prepare(&policy,
                {Domain(L"example.test", esmairo::RouteChoice::kDirect)}),
        "domain resolves before tunnel connection");
  Check(api.resolved_domains.size() == 1 &&
            api.resolved_domains[0] == L"example.test",
        "requested domain is resolved once");
  Check(api.direct_destinations.size() == 2,
        "IPv4 and IPv6 direct paths are snapshotted");
  Check(Apply(&policy), "direct domain routes apply");
  Check(api.tunnel_interface_calls == 0,
        "direct-only policy does not query the tunnel interface");
  Check(api.added_paths[0].interface_luid == 10 &&
            api.added_paths[1].interface_luid == 20,
        "domain addresses retain family-specific direct interfaces");

  api.delete_results.push_back(ERROR_ACCESS_DENIED);
  api.delete_results.push_back(ERROR_SUCCESS);
  DWORD code = ERROR_SUCCESS;
  Check(!Cleanup(&policy, &code), "route deletion failure is reported");
  Check(code == ERROR_ACCESS_DENIED,
        "cleanup preserves route deletion error");
  Check(policy.active(), "failed route remains owned for retry");
  Check(Cleanup(&policy), "route cleanup can be retried");
  Check(!policy.active(), "retry clears remaining route ownership");
}

void TestTransactionalRollback() {
  FakeRouteApi api;
  api.add_results.push_back(ERROR_SUCCESS);
  api.add_results.push_back(ERROR_ACCESS_DENIED);
  esmairo::RoutePolicy policy(&api);
  Check(Prepare(&policy,
                {Ip(L"10.1.0.0/16", esmairo::RouteChoice::kVpn),
                 Ip(L"10.2.0.0/16", esmairo::RouteChoice::kVpn)}),
        "rollback policy prepares");
  DWORD code = ERROR_SUCCESS;
  Check(!Apply(&policy, &code), "partial route installation fails closed");
  Check(code == ERROR_ACCESS_DENIED,
        "installation preserves the primary error");
  Check(api.deleted_tokens.size() == 1,
        "partial installation is rolled back");
  Check(!policy.active(), "rollback leaves no owned route");
}

void TestDurableJournalRecovery() {
  FakeRouteApi api;
  FakeRouteJournal journal;
  esmairo::RoutePolicy active(&api, &journal);
  Check(Prepare(&active,
                {Ip(L"198.51.100.0/24", esmairo::RouteChoice::kVpn)}),
        "journal policy prepares");
  Check(Apply(&active), "journaled route applies");
  Check(journal.persisted.size() == 1,
        "active route ownership is durably journaled");
  Check(journal.persisted[0].destination == Prefix(L"198.51.100.0", 24),
        "journal stores the exact destination prefix");

  esmairo::RoutePolicy restarted(&api, &journal);
  std::wstring error;
  DWORD code = ERROR_SUCCESS;
  Check(restarted.Recover(&error, &code),
        "new process recovers the stale route journal");
  Check(api.deleted_tokens.size() == 1,
        "startup recovery deletes the exact stale route");
  Check(journal.persisted.empty(),
        "startup recovery clears durable ownership");
}

void TestJournalFailuresFailClosedAndRetry() {
  {
    FakeRouteApi api;
    FakeRouteJournal journal;
    journal.save_results.push_back(ERROR_ACCESS_DENIED);
    journal.save_results.push_back(ERROR_SUCCESS);
    esmairo::RoutePolicy policy(&api, &journal);
    Check(Prepare(&policy,
                  {Ip(L"203.0.113.0/24", esmairo::RouteChoice::kVpn)}),
          "journal failure policy prepares");
    DWORD code = ERROR_SUCCESS;
    Check(!Apply(&policy, &code),
          "route installation fails before an unjournaled mutation");
    Check(code == ERROR_ACCESS_DENIED,
          "journal write failure preserves its native code");
    Check(api.added_destinations.empty(),
          "no route is added when ownership cannot be persisted");
  }
  {
    FakeRouteApi api;
    FakeRouteJournal journal;
    esmairo::OwnedRoute stale;
    stale.destination = Prefix(L"2001:db8:77::", 48);
    stale.path.interface_luid = 77;
    stale.path.next_hop.family = AF_INET6;
    stale.metric = 7;
    journal.persisted.push_back(stale);
    api.delete_results.push_back(ERROR_ACCESS_DENIED);
    esmairo::RoutePolicy restarted(&api, &journal);
    std::wstring error;
    DWORD code = ERROR_SUCCESS;
    Check(!restarted.Recover(&error, &code),
          "failed startup route deletion is reported");
    Check(code == ERROR_ACCESS_DENIED,
          "startup cleanup preserves the deletion error");
    Check(journal.persisted.size() == 1,
          "failed startup cleanup retains durable ownership");
    Check(restarted.Recover(&error, &code),
          "startup cleanup can be retried");
    Check(journal.persisted.empty(),
          "successful retry clears durable ownership");
  }
}

void TestConflictsAndMalformedTargetsFailClosed() {
  {
    FakeRouteApi api;
    api.domain_prefixes = {Prefix(L"10.20.30.40", 32)};
    esmairo::RoutePolicy policy(&api);
    DWORD code = ERROR_SUCCESS;
    Check(!Prepare(&policy,
                   {Ip(L"10.0.0.0/8", esmairo::RouteChoice::kVpn),
                    Domain(L"conflict.test",
                           esmairo::RouteChoice::kDirect)},
                   &code),
          "overlapping opposite routes are rejected");
    Check(code == ERROR_INVALID_DATA,
          "route conflict has a stable error code");
  }
  {
    FakeRouteApi api;
    esmairo::RoutePolicy policy(&api);
    DWORD code = ERROR_SUCCESS;
    Check(!Prepare(&policy,
                   {Ip(L"10.0.0.1/99", esmairo::RouteChoice::kVpn)},
                   &code),
          "invalid IPv4 prefix is rejected");
    Check(code == ERROR_INVALID_PARAMETER,
          "invalid prefix is an invalid parameter");
  }
  {
    FakeRouteApi api;
    esmairo::RoutePolicy policy(&api);
    Check(!Prepare(&policy,
                   {Ip(L"192.0.2.10-192.0.2.1",
                       esmairo::RouteChoice::kDirect)}),
          "reversed range is rejected");
  }
}

}  // namespace

int main() {
  TestVpnIpv4Ipv6AndRangeLifecycle();
  TestDomainDirectPathSnapshotAndCleanupRetry();
  TestTransactionalRollback();
  TestDurableJournalRecovery();
  TestJournalFailuresFailClosedAndRetry();
  TestConflictsAndMalformedTargetsFailClosed();
  if (failures != 0) {
    std::cerr << failures << " route policy assertion(s) failed.\n";
    return 1;
  }
  std::cout << "All native route policy assertions passed.\n";
  return 0;
}
