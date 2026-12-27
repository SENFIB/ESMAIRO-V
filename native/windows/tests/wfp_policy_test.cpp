#include "wfp_policy.h"

#include <ws2tcpip.h>

#include <iostream>
#include <string>
#include <vector>

namespace {

esmairo::ResolvedPrefix Prefix(const wchar_t* address,
                               unsigned char prefix_length) {
  esmairo::ResolvedPrefix prefix;
  if (InetPtonW(AF_INET, address, prefix.address.bytes.data()) == 1) {
    prefix.address.family = AF_INET;
  } else {
    InetPtonW(AF_INET6, address, prefix.address.bytes.data());
    prefix.address.family = AF_INET6;
  }
  prefix.prefix_length = prefix_length;
  return prefix;
}

class FakeWfpApi final : public esmairo::WfpApi {
 public:
  DWORD Replace(const std::vector<esmairo::WfpRule>& rules) override {
    ++replace_calls;
    if (replace_result != ERROR_SUCCESS) return replace_result;
    installed = rules;
    return ERROR_SUCCESS;
  }

  DWORD Remove() override {
    ++remove_calls;
    if (remove_result != ERROR_SUCCESS) return remove_result;
    installed.clear();
    return ERROR_SUCCESS;
  }

  DWORD replace_result = ERROR_SUCCESS;
  DWORD remove_result = ERROR_SUCCESS;
  int replace_calls = 0;
  int remove_calls = 0;
  std::vector<esmairo::WfpRule> installed;
};

int failures = 0;

void Check(bool condition, const char* message) {
  if (condition) return;
  ++failures;
  std::cerr << "FAIL: " << message << '\n';
}

int Count(const std::vector<esmairo::WfpRule>& rules,
          esmairo::WfpAction action, esmairo::WfpMatch match,
          ADDRESS_FAMILY family) {
  int count = 0;
  for (const auto& rule : rules) {
    if (rule.action == action && rule.match == match &&
        rule.family == family) {
      ++count;
    }
  }
  return count;
}

void TestStrictPreconnect() {
  esmairo::WfpPolicyConfig config;
  config.kill_switch_mode = L"strict";
  config.endpoint_prefixes = {Prefix(L"198.51.100.7", 32),
                              Prefix(L"2001:db8::7", 128)};
  std::wstring error;
  Check(esmairo::WfpPolicyPlanner::Validate(config, &error),
        "strict endpoint snapshot validates");
  const auto rules = esmairo::WfpPolicyPlanner::Build(config);
  Check(Count(rules, esmairo::WfpAction::kPermit,
              esmairo::WfpMatch::kLoopback, AF_INET) == 1,
        "strict IPv4 permits loopback");
  Check(Count(rules, esmairo::WfpAction::kPermit,
              esmairo::WfpMatch::kRemotePrefix, AF_INET6) == 1,
        "strict IPv6 permits the outer endpoint");
  Check(Count(rules, esmairo::WfpAction::kBlock,
              esmairo::WfpMatch::kAll, AF_INET) == 1 &&
            Count(rules, esmairo::WfpAction::kBlock,
                  esmairo::WfpMatch::kAll, AF_INET6) == 1,
        "strict preconnect blocks every other flow");

  config.endpoint_prefixes.clear();
  Check(!esmairo::WfpPolicyPlanner::Validate(config, &error),
        "strict mode fails closed without a resolved endpoint");
}

void TestConnectedFullPolicy() {
  esmairo::WfpPolicyConfig config;
  config.connected = true;
  config.tunnel_interface_luid = 42;
  config.kill_switch_mode = L"onUnexpectedDisconnect";
  config.dns_leak_protection = true;
  config.tunnel_mode = L"bypass";
  config.endpoint_prefixes = {Prefix(L"198.51.100.8", 32)};
  config.direct_prefixes = {Prefix(L"203.0.113.0", 24)};
  const auto rules = esmairo::WfpPolicyPlanner::Build(config);
  Check(Count(rules, esmairo::WfpAction::kPermit,
              esmairo::WfpMatch::kTunnelInterface, AF_INET) == 1,
        "connected full policy permits the verified tunnel LUID");
  Check(Count(rules, esmairo::WfpAction::kPermit,
              esmairo::WfpMatch::kRemotePrefix, AF_INET) == 2,
        "connected bypass permits endpoint and explicit direct prefix");
  Check(Count(rules, esmairo::WfpAction::kPermit,
              esmairo::WfpMatch::kDnsOnTunnel, AF_INET) == 2 &&
            Count(rules, esmairo::WfpAction::kBlock,
                  esmairo::WfpMatch::kDns, AF_INET) == 2,
        "classic TCP and UDP DNS are permitted only on the tunnel");
  Check(Count(rules, esmairo::WfpAction::kBlock,
              esmairo::WfpMatch::kAll, AF_INET) == 1,
        "full/bypass policy blocks unmatched physical egress");
}

void TestConnectedSplitAndDisabledFamily() {
  esmairo::WfpPolicyConfig config;
  config.connected = true;
  config.tunnel_interface_luid = 99;
  config.kill_switch_mode = L"onUnexpectedDisconnect";
  config.tunnel_mode = L"split";
  config.ipv6 = false;
  config.endpoint_prefixes = {Prefix(L"192.0.2.9", 32)};
  config.vpn_prefixes = {Prefix(L"10.20.0.0", 16)};
  const auto rules = esmairo::WfpPolicyPlanner::Build(config);
  Check(Count(rules, esmairo::WfpAction::kBlock,
              esmairo::WfpMatch::kRemotePrefix, AF_INET) == 1,
        "split policy blocks VPN-only destinations from falling back direct");
  Check(Count(rules, esmairo::WfpAction::kBlock,
              esmairo::WfpMatch::kAll, AF_INET) == 0,
        "split policy preserves intentional default direct traffic");
  Check(Count(rules, esmairo::WfpAction::kBlock,
              esmairo::WfpMatch::kAll, AF_INET6) == 1,
        "disabled IPv6 is fail-closed while the session is active");
}

void TestPolicyLifecycle() {
  FakeWfpApi api;
  esmairo::WfpPolicy policy(&api);
  esmairo::WfpPolicyConfig config;
  config.connected = true;
  config.tunnel_interface_luid = 55;
  config.kill_switch_mode = L"strict";
  config.endpoint_prefixes = {Prefix(L"203.0.113.55", 32)};
  std::wstring error;
  DWORD code = ERROR_SUCCESS;
  Check(policy.Apply(config, &error, &code), "policy applies atomically");
  Check(policy.active() && policy.rule_count() == api.installed.size(),
        "successful replacement records active ownership");

  api.remove_result = ERROR_ACCESS_DENIED;
  Check(!policy.Cleanup(&error, &code) && code == ERROR_ACCESS_DENIED,
        "cleanup failure remains explicit");
  Check(policy.active(), "failed cleanup retains active ownership state");
  api.remove_result = ERROR_SUCCESS;
  Check(policy.Recover(&error, &code), "startup recovery removes owned filters");
  Check(!policy.active() && api.installed.empty(),
        "successful recovery clears policy state");
}

}  // namespace

int main() {
  TestStrictPreconnect();
  TestConnectedFullPolicy();
  TestConnectedSplitAndDisabledFamily();
  TestPolicyLifecycle();
  if (failures != 0) {
    std::cerr << failures << " WFP policy assertion(s) failed.\n";
    return 1;
  }
  std::cout << "WFP kill-switch and DNS policy tests passed.\n";
  return 0;
}
