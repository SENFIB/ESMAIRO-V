#pragma once

#include "route_policy.h"

#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

namespace esmairo {

enum class WfpAction { kPermit, kBlock };
enum class WfpMatch {
  kLoopback,
  kTunnelInterface,
  kRemotePrefix,
  kDnsOnTunnel,
  kDns,
  kAll,
};

struct WfpRule {
  ADDRESS_FAMILY family = AF_UNSPEC;
  WfpAction action = WfpAction::kBlock;
  WfpMatch match = WfpMatch::kAll;
  uint64_t interface_luid = 0;
  ResolvedPrefix prefix{};
  uint8_t protocol = 0;
  uint16_t remote_port = 0;
  uint8_t weight = 0;

  bool operator==(const WfpRule& other) const;
};

struct WfpPolicyConfig {
  std::wstring server;
  std::wstring tunnel_mode = L"full";
  std::wstring kill_switch_mode = L"disabled";
  bool dns_leak_protection = false;
  bool ipv4 = true;
  bool ipv6 = true;
  bool connected = false;
  uint64_t tunnel_interface_luid = 0;
  std::vector<ResolvedPrefix> endpoint_prefixes;
  std::vector<ResolvedPrefix> direct_prefixes;
  std::vector<ResolvedPrefix> vpn_prefixes;
};

// Pure planner. The resulting ordered rules are also the deterministic policy
// contract used by native tests. Higher weights are evaluated before lower
// weights in ESMAIRO V's dedicated WFP sublayer.
class WfpPolicyPlanner {
 public:
  static bool Validate(const WfpPolicyConfig& config, std::wstring* error);
  static std::vector<WfpRule> Build(const WfpPolicyConfig& config);
};

// Narrow seam for deterministic tests. Production delegates to the Windows
// Filtering Platform user-mode policy API (Fwpm*). No packet classification is
// mocked by the production implementation.
class WfpApi {
 public:
  virtual ~WfpApi() = default;
  virtual DWORD Replace(const std::vector<WfpRule>& rules) = 0;
  virtual DWORD Remove() = 0;
};

class WfpPolicy {
 public:
  WfpPolicy();
  explicit WfpPolicy(WfpApi* api);
  WfpPolicy(const WfpPolicy&) = delete;
  WfpPolicy& operator=(const WfpPolicy&) = delete;

  // Removes stale persistent ESMAIRO V filters left by a terminated process.
  bool Recover(std::wstring* error, DWORD* error_code);

  // Resolves the outer VPN endpoint before strict pre-connect lockdown. The
  // returned addresses are immutable snapshots for this connection attempt.
  bool ResolveEndpoint(const std::wstring& server,
                       std::vector<ResolvedPrefix>* prefixes,
                       std::wstring* error, DWORD* error_code) const;

  // Atomically replaces all owned persistent WFP filters.
  bool Apply(const WfpPolicyConfig& config, std::wstring* error,
             DWORD* error_code);

  // Removes all owned filters/provider state. Failures are explicit and can be
  // retried; this never reports cleanup success after a WFP error.
  bool Cleanup(std::wstring* error, DWORD* error_code);

  bool active() const { return active_; }
  size_t rule_count() const { return rule_count_; }

 private:
  static std::wstring ErrorMessage(DWORD code);

  WfpApi* api_;
  bool active_ = false;
  size_t rule_count_ = 0;
};

}  // namespace esmairo
