#include "wfp_policy.h"

#include <fwpmu.h>
#include <ws2tcpip.h>

#include <algorithm>
#include <array>
#include <cstring>
#include <iterator>
#include <memory>
#include <utility>

namespace esmairo {
namespace {

// Stable project-owned WFP identities. They are deliberately not generated at
// runtime: startup recovery must be able to find filters after a process crash.
const GUID kProviderKey = {0x8c795655, 0xd621, 0x4f36,
                           {0xa8, 0xe0, 0x8f, 0xb8, 0x86, 0x90, 0x8e, 0x9e}};
const GUID kSublayerKey = {0x6c8767c7, 0x83b6, 0x49ec,
                           {0x8b, 0xec, 0x64, 0xd3, 0xb5, 0xfd, 0x91, 0xf1}};
constexpr wchar_t kProviderName[] = L"ESMAIRO V traffic protection";
constexpr wchar_t kSublayerName[] = L"ESMAIRO V VPN policy";
constexpr wchar_t kFilterName[] = L"ESMAIRO V owned traffic rule";
constexpr uint8_t kLoopbackWeight = 15;
constexpr uint8_t kEndpointWeight = 14;
constexpr uint8_t kTunnelWeight = 13;
constexpr uint8_t kSelectiveBlockWeight = 3;
constexpr uint8_t kDefaultBlockWeight = 1;
constexpr uint16_t kDnsPort = 53;

bool SamePrefix(const ResolvedPrefix& left, const ResolvedPrefix& right) {
  return left == right;
}

void AddUnique(std::vector<ResolvedPrefix>* prefixes, ResolvedPrefix value) {
  if (std::find_if(prefixes->begin(), prefixes->end(),
                   [&](const ResolvedPrefix& current) {
                     return SamePrefix(current, value);
                   }) == prefixes->end()) {
    prefixes->push_back(std::move(value));
  }
}

void AddLoopback(std::vector<WfpRule>* rules, ADDRESS_FAMILY family) {
  rules->push_back({family, WfpAction::kPermit, WfpMatch::kLoopback, 0, {},
                    0, 0, kLoopbackWeight});
}

void AddPrefixRules(std::vector<WfpRule>* rules, WfpAction action,
                    WfpMatch match,
                    const std::vector<ResolvedPrefix>& prefixes,
                    ADDRESS_FAMILY family, uint8_t weight) {
  for (const auto& prefix : prefixes) {
    if (prefix.address.family != family) continue;
    WfpRule rule;
    rule.family = family;
    rule.action = action;
    rule.match = match;
    rule.prefix = prefix;
    rule.weight = weight;
    rules->push_back(rule);
  }
}

void AddTunnelPermit(std::vector<WfpRule>* rules, ADDRESS_FAMILY family,
                     uint64_t luid) {
  WfpRule rule;
  rule.family = family;
  rule.action = WfpAction::kPermit;
  rule.match = WfpMatch::kTunnelInterface;
  rule.interface_luid = luid;
  rule.weight = kTunnelWeight;
  rules->push_back(rule);
}

void AddDnsRules(std::vector<WfpRule>* rules, ADDRESS_FAMILY family,
                 uint64_t luid) {
  for (const uint8_t protocol : {static_cast<uint8_t>(IPPROTO_TCP),
                                 static_cast<uint8_t>(IPPROTO_UDP)}) {
    WfpRule permit;
    permit.family = family;
    permit.action = WfpAction::kPermit;
    permit.match = WfpMatch::kDnsOnTunnel;
    permit.interface_luid = luid;
    permit.protocol = protocol;
    permit.remote_port = kDnsPort;
    permit.weight = kTunnelWeight;
    rules->push_back(permit);

    WfpRule block = permit;
    block.action = WfpAction::kBlock;
    block.match = WfpMatch::kDns;
    block.interface_luid = 0;
    block.weight = kSelectiveBlockWeight;
    rules->push_back(block);
  }
}

bool IgnoreMissing(DWORD code) {
  return code == ERROR_SUCCESS || code == FWP_E_FILTER_NOT_FOUND ||
         code == FWP_E_SUBLAYER_NOT_FOUND ||
         code == FWP_E_PROVIDER_NOT_FOUND || code == FWP_E_NEVER_MATCH;
}

DWORD DeleteOwned(HANDLE engine) {
  FWPM_FILTER_ENUM_TEMPLATE0 filter_template{};
  filter_template.providerKey = const_cast<GUID*>(&kProviderKey);
  HANDLE enum_handle = nullptr;
  DWORD result =
      FwpmFilterCreateEnumHandle0(engine, &filter_template, &enum_handle);
  // A clean machine has no matching ESMAIRO V provider. Treat that state as
  // already clean so recovery and MSI uninstall remain idempotent.
  if (result != ERROR_SUCCESS) {
    return IgnoreMissing(result) ? ERROR_SUCCESS : result;
  }

  std::vector<UINT64> ids;
  for (;;) {
    FWPM_FILTER0** entries = nullptr;
    UINT32 count = 0;
    result = FwpmFilterEnum0(engine, enum_handle, 64, &entries, &count);
    if (result != ERROR_SUCCESS) {
      if (entries != nullptr) FwpmFreeMemory0(reinterpret_cast<void**>(&entries));
      FwpmFilterDestroyEnumHandle0(engine, enum_handle);
      return IgnoreMissing(result) ? ERROR_SUCCESS : result;
    }
    for (UINT32 index = 0; index < count; ++index) {
      ids.push_back(entries[index]->filterId);
    }
    if (entries != nullptr) FwpmFreeMemory0(reinterpret_cast<void**>(&entries));
    if (count == 0) break;
  }
  FwpmFilterDestroyEnumHandle0(engine, enum_handle);

  for (const UINT64 id : ids) {
    result = FwpmFilterDeleteById0(engine, id);
    if (!IgnoreMissing(result)) return result;
  }
  result = FwpmSubLayerDeleteByKey0(engine, &kSublayerKey);
  if (!IgnoreMissing(result)) return result;
  result = FwpmProviderDeleteByKey0(engine, &kProviderKey);
  if (!IgnoreMissing(result)) return result;
  return ERROR_SUCCESS;
}

class WindowsWfpApi final : public WfpApi {
 public:
  DWORD Replace(const std::vector<WfpRule>& rules) override {
    HANDLE engine = nullptr;
    DWORD result =
        FwpmEngineOpen0(nullptr, RPC_C_AUTHN_WINNT, nullptr, nullptr, &engine);
    if (result != ERROR_SUCCESS) return result;
    result = FwpmTransactionBegin0(engine, 0);
    if (result != ERROR_SUCCESS) {
      FwpmEngineClose0(engine);
      return result;
    }

    result = DeleteOwned(engine);
    if (result == ERROR_SUCCESS && !rules.empty()) {
      FWPM_PROVIDER0 provider{};
      provider.providerKey = kProviderKey;
      provider.displayData.name = const_cast<wchar_t*>(kProviderName);
      provider.displayData.description = const_cast<wchar_t*>(
          L"Persistent filters owned exclusively by ESMAIRO V.");
      provider.flags = FWPM_PROVIDER_FLAG_PERSISTENT;
      result = FwpmProviderAdd0(engine, &provider, nullptr);

      if (result == ERROR_SUCCESS) {
        FWPM_SUBLAYER0 sublayer{};
        sublayer.subLayerKey = kSublayerKey;
        sublayer.displayData.name = const_cast<wchar_t*>(kSublayerName);
        sublayer.displayData.description = const_cast<wchar_t*>(
            L"Atomic VPN kill-switch and classic DNS egress policy.");
        sublayer.flags = FWPM_SUBLAYER_FLAG_PERSISTENT;
        sublayer.providerKey = const_cast<GUID*>(&kProviderKey);
        sublayer.weight = 0x7000;
        result = FwpmSubLayerAdd0(engine, &sublayer, nullptr);
      }

      for (size_t index = 0; result == ERROR_SUCCESS && index < rules.size();
           ++index) {
        result = AddRule(engine, rules[index], index);
      }
    }

    if (result == ERROR_SUCCESS) {
      result = FwpmTransactionCommit0(engine);
    } else {
      FwpmTransactionAbort0(engine);
    }
    FwpmEngineClose0(engine);
    return result;
  }

  DWORD Remove() override { return Replace({}); }

 private:
  static DWORD AddRule(HANDLE engine, const WfpRule& rule, size_t index) {
    FWPM_FILTER0 filter{};
    filter.displayData.name = const_cast<wchar_t*>(kFilterName);
    filter.displayData.description = const_cast<wchar_t*>(
        L"Generated from an explicit ESMAIRO V connection policy.");
    filter.flags = FWPM_FILTER_FLAG_PERSISTENT;
    filter.providerKey = const_cast<GUID*>(&kProviderKey);
    filter.layerKey = rule.family == AF_INET ? FWPM_LAYER_ALE_AUTH_CONNECT_V4
                                             : FWPM_LAYER_ALE_AUTH_CONNECT_V6;
    filter.subLayerKey = kSublayerKey;
    filter.weight.type = FWP_UINT8;
    filter.weight.uint8 = rule.weight;
    filter.action.type = rule.action == WfpAction::kPermit
                             ? FWP_ACTION_PERMIT
                             : FWP_ACTION_BLOCK;

    // Give every filter a deterministic key. This makes diagnostics stable and
    // avoids accidental duplicate identity inside a transaction.
    filter.filterKey = kProviderKey;
    filter.filterKey.Data1 ^= static_cast<unsigned long>(index + 1);
    filter.filterKey.Data4[7] ^= static_cast<unsigned char>(rule.family);

    std::array<FWPM_FILTER_CONDITION0, 3> conditions{};
    UINT32 condition_count = 0;
    UINT64 luid = rule.interface_luid;
    FWP_V4_ADDR_AND_MASK v4{};
    FWP_V6_ADDR_AND_MASK v6{};

    auto add_interface = [&]() {
      auto& condition = conditions[condition_count++];
      condition.fieldKey = FWPM_CONDITION_IP_LOCAL_INTERFACE;
      condition.matchType = FWP_MATCH_EQUAL;
      condition.conditionValue.type = FWP_UINT64;
      condition.conditionValue.uint64 = &luid;
    };
    auto add_dns = [&]() {
      auto& protocol = conditions[condition_count++];
      protocol.fieldKey = FWPM_CONDITION_IP_PROTOCOL;
      protocol.matchType = FWP_MATCH_EQUAL;
      protocol.conditionValue.type = FWP_UINT8;
      protocol.conditionValue.uint8 = rule.protocol;
      auto& port = conditions[condition_count++];
      port.fieldKey = FWPM_CONDITION_IP_REMOTE_PORT;
      port.matchType = FWP_MATCH_EQUAL;
      port.conditionValue.type = FWP_UINT16;
      port.conditionValue.uint16 = rule.remote_port;
    };

    switch (rule.match) {
      case WfpMatch::kLoopback: {
        auto& condition = conditions[condition_count++];
        condition.fieldKey = FWPM_CONDITION_FLAGS;
        condition.matchType = FWP_MATCH_FLAGS_ALL_SET;
        condition.conditionValue.type = FWP_UINT32;
        condition.conditionValue.uint32 = FWP_CONDITION_FLAG_IS_LOOPBACK;
        break;
      }
      case WfpMatch::kTunnelInterface:
        add_interface();
        break;
      case WfpMatch::kRemotePrefix: {
        auto& condition = conditions[condition_count++];
        condition.fieldKey = FWPM_CONDITION_IP_REMOTE_ADDRESS;
        condition.matchType = FWP_MATCH_EQUAL;
        if (rule.family == AF_INET) {
          UINT32 network = 0;
          std::memcpy(&network, rule.prefix.address.bytes.data(), sizeof(network));
          v4.addr = ntohl(network);
          v4.mask = rule.prefix.prefix_length == 0
                        ? 0
                        : 0xffffffffu << (32 - rule.prefix.prefix_length);
          condition.conditionValue.type = FWP_V4_ADDR_MASK;
          condition.conditionValue.v4AddrMask = &v4;
        } else {
          std::copy_n(rule.prefix.address.bytes.begin(), 16, v6.addr);
          v6.prefixLength = rule.prefix.prefix_length;
          condition.conditionValue.type = FWP_V6_ADDR_MASK;
          condition.conditionValue.v6AddrMask = &v6;
        }
        break;
      }
      case WfpMatch::kDnsOnTunnel:
        add_interface();
        add_dns();
        break;
      case WfpMatch::kDns:
        add_dns();
        break;
      case WfpMatch::kAll:
        break;
    }
    filter.numFilterConditions = condition_count;
    filter.filterCondition = condition_count == 0 ? nullptr : conditions.data();
    return FwpmFilterAdd0(engine, &filter, nullptr, nullptr);
  }
};

WfpApi* SystemWfpApi() {
  static WindowsWfpApi api;
  return &api;
}

}  // namespace

bool WfpRule::operator==(const WfpRule& other) const {
  return family == other.family && action == other.action &&
         match == other.match && interface_luid == other.interface_luid &&
         prefix == other.prefix && protocol == other.protocol &&
         remote_port == other.remote_port && weight == other.weight;
}

bool WfpPolicyPlanner::Validate(const WfpPolicyConfig& config,
                                std::wstring* error) {
  if (config.tunnel_mode != L"full" && config.tunnel_mode != L"split" &&
      config.tunnel_mode != L"bypass") {
    *error = L"The WFP policy contains an invalid tunnel mode.";
    return false;
  }
  if (config.kill_switch_mode != L"disabled" &&
      config.kill_switch_mode != L"onUnexpectedDisconnect" &&
      config.kill_switch_mode != L"strict") {
    *error = L"The WFP policy contains an invalid kill-switch mode.";
    return false;
  }
  const bool kill_switch = config.kill_switch_mode != L"disabled";
  if (!config.connected && config.kill_switch_mode != L"strict") {
    if (config.dns_leak_protection) {
      *error = L"DNS egress protection requires a connected tunnel.";
      return false;
    }
    return true;
  }
  if (!config.connected && config.endpoint_prefixes.empty()) {
    *error = L"Strict pre-connect lockdown requires a resolved VPN endpoint.";
    return false;
  }
  if (config.connected &&
      (kill_switch || config.dns_leak_protection || !config.ipv4 ||
       !config.ipv6) &&
      config.tunnel_interface_luid == 0) {
    *error = L"Connected WFP protection requires a verified tunnel interface.";
    return false;
  }
  return true;
}

std::vector<WfpRule> WfpPolicyPlanner::Build(
    const WfpPolicyConfig& config) {
  std::vector<WfpRule> rules;
  std::wstring ignored;
  if (!Validate(config, &ignored)) return rules;

  const bool kill_switch = config.kill_switch_mode != L"disabled";
  for (const ADDRESS_FAMILY family :
       std::array<ADDRESS_FAMILY, 2>{static_cast<ADDRESS_FAMILY>(AF_INET),
                                     static_cast<ADDRESS_FAMILY>(AF_INET6)}) {
    const bool family_enabled =
        family == AF_INET ? config.ipv4 : config.ipv6;
    if (!family_enabled) {
      AddLoopback(&rules, family);
      rules.push_back({family, WfpAction::kBlock, WfpMatch::kAll, 0, {},
                       0, 0, kDefaultBlockWeight});
      continue;
    }

    if (!config.connected) {
      if (config.kill_switch_mode == L"strict") {
        AddLoopback(&rules, family);
        AddPrefixRules(&rules, WfpAction::kPermit, WfpMatch::kRemotePrefix,
                       config.endpoint_prefixes, family, kEndpointWeight);
        rules.push_back({family, WfpAction::kBlock, WfpMatch::kAll, 0, {},
                         0, 0, kDefaultBlockWeight});
      }
      continue;
    }

    if (kill_switch) {
      AddLoopback(&rules, family);
      AddPrefixRules(&rules, WfpAction::kPermit, WfpMatch::kRemotePrefix,
                     config.endpoint_prefixes, family, kEndpointWeight);
      AddTunnelPermit(&rules, family, config.tunnel_interface_luid);
      if (config.tunnel_mode == L"split") {
        AddPrefixRules(&rules, WfpAction::kBlock, WfpMatch::kRemotePrefix,
                       config.vpn_prefixes, family, kSelectiveBlockWeight);
      } else {
        AddPrefixRules(&rules, WfpAction::kPermit, WfpMatch::kRemotePrefix,
                       config.direct_prefixes, family, kEndpointWeight);
        rules.push_back({family, WfpAction::kBlock, WfpMatch::kAll, 0, {},
                         0, 0, kDefaultBlockWeight});
      }
    }
    if (config.dns_leak_protection) {
      AddDnsRules(&rules, family, config.tunnel_interface_luid);
    }
  }
  return rules;
}

WfpPolicy::WfpPolicy() : WfpPolicy(SystemWfpApi()) {}

WfpPolicy::WfpPolicy(WfpApi* api) : api_(api == nullptr ? SystemWfpApi() : api) {}

bool WfpPolicy::Recover(std::wstring* error, DWORD* error_code) {
  return Cleanup(error, error_code);
}

bool WfpPolicy::ResolveEndpoint(const std::wstring& server,
                                std::vector<ResolvedPrefix>* prefixes,
                                std::wstring* error,
                                DWORD* error_code) const {
  prefixes->clear();
  if (server.empty()) {
    *error_code = ERROR_INVALID_PARAMETER;
    *error = L"The VPN endpoint is empty.";
    return false;
  }
  ADDRINFOW hints{};
  hints.ai_family = AF_UNSPEC;
  hints.ai_socktype = SOCK_STREAM;
  hints.ai_flags = AI_ADDRCONFIG;
  ADDRINFOW* result = nullptr;
  const int status = GetAddrInfoW(server.c_str(), nullptr, &hints, &result);
  if (status != 0) {
    *error_code = static_cast<DWORD>(status);
    *error = L"The VPN endpoint could not be resolved before lockdown.";
    return false;
  }
  for (const ADDRINFOW* current = result; current != nullptr;
       current = current->ai_next) {
    ResolvedPrefix prefix;
    if (current->ai_family == AF_INET &&
        current->ai_addrlen >= sizeof(SOCKADDR_IN)) {
      prefix.address.family = AF_INET;
      const auto* address =
          reinterpret_cast<const SOCKADDR_IN*>(current->ai_addr);
      std::memcpy(prefix.address.bytes.data(), &address->sin_addr, 4);
      prefix.prefix_length = 32;
      AddUnique(prefixes, prefix);
    } else if (current->ai_family == AF_INET6 &&
               current->ai_addrlen >= sizeof(SOCKADDR_IN6)) {
      prefix.address.family = AF_INET6;
      const auto* address =
          reinterpret_cast<const SOCKADDR_IN6*>(current->ai_addr);
      std::memcpy(prefix.address.bytes.data(), &address->sin6_addr, 16);
      prefix.prefix_length = 128;
      AddUnique(prefixes, prefix);
    }
  }
  FreeAddrInfoW(result);
  if (prefixes->empty()) {
    *error_code = ERROR_NOT_FOUND;
    *error = L"The VPN endpoint resolved to no usable IPv4 or IPv6 address.";
    return false;
  }
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

bool WfpPolicy::Apply(const WfpPolicyConfig& config, std::wstring* error,
                      DWORD* error_code) {
  if (!WfpPolicyPlanner::Validate(config, error)) {
    *error_code = ERROR_INVALID_PARAMETER;
    return false;
  }
  const auto rules = WfpPolicyPlanner::Build(config);
  const DWORD result = api_->Replace(rules);
  if (result != ERROR_SUCCESS) {
    *error_code = result;
    *error = ErrorMessage(result);
    return false;
  }
  active_ = !rules.empty();
  rule_count_ = rules.size();
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

bool WfpPolicy::Cleanup(std::wstring* error, DWORD* error_code) {
  const DWORD result = api_->Remove();
  if (result != ERROR_SUCCESS) {
    *error_code = result;
    *error = ErrorMessage(result);
    return false;
  }
  active_ = false;
  rule_count_ = 0;
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

std::wstring WfpPolicy::ErrorMessage(DWORD code) {
  wchar_t* message = nullptr;
  const DWORD length = FormatMessageW(
      FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM |
          FORMAT_MESSAGE_IGNORE_INSERTS,
      nullptr, code, 0, reinterpret_cast<wchar_t*>(&message), 0, nullptr);
  if (length == 0 || message == nullptr) {
    return L"Windows Filtering Platform error " + std::to_wstring(code);
  }
  std::wstring result(message, length);
  LocalFree(message);
  while (!result.empty() &&
         (result.back() == L'\r' || result.back() == L'\n' ||
          result.back() == L' ')) {
    result.pop_back();
  }
  return result;
}

}  // namespace esmairo
