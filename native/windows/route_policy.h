#pragma once

#include <winsock2.h>
#include <ws2ipdef.h>
#include <windows.h>
#include <ras.h>

#include <array>
#include <cstdint>
#include <string>
#include <vector>

namespace esmairo {

enum class RouteChoice { kVpn, kDirect };

enum class RouteRuleType { kDomain, kIp };

struct NativeRouteRule {
  RouteRuleType type = RouteRuleType::kIp;
  std::wstring target;
  RouteChoice route = RouteChoice::kVpn;
  int priority = 100;
};

struct IpAddress {
  ADDRESS_FAMILY family = AF_UNSPEC;
  std::array<unsigned char, 16> bytes{};

  bool operator==(const IpAddress& other) const;
};

struct ResolvedPrefix {
  IpAddress address;
  uint8_t prefix_length = 0;

  bool operator==(const ResolvedPrefix& other) const;
};

struct RoutePath {
  uint64_t interface_luid = 0;
  IpAddress next_hop;
};

struct OwnedRoute {
  ResolvedPrefix destination;
  RoutePath path;
  uint32_t metric = 0;
};

// Narrow IP Helper/DNS seam. Production uses GetBestRoute2,
// CreateIpForwardEntry2/DeleteIpForwardEntry2, RAS projection information, and
// GetAddrInfoW. Tests inject a deterministic implementation.
class RouteApi {
 public:
  virtual ~RouteApi() = default;

  virtual DWORD ResolveDomain(const std::wstring& domain,
                              std::vector<ResolvedPrefix>* prefixes) = 0;
  virtual DWORD BestDirectPath(const ResolvedPrefix& destination,
                               RoutePath* path) = 0;
  virtual DWORD TunnelInterface(HRASCONN connection,
                                uint64_t* interface_luid) = 0;
  virtual DWORD AddRoute(const ResolvedPrefix& destination,
                         const RoutePath& path, OwnedRoute* route) = 0;
  virtual DWORD DeleteRoute(const OwnedRoute& route) = 0;
};

class RoutePolicy {
 public:
  RoutePolicy();
  explicit RoutePolicy(RouteApi* api);
  RoutePolicy(const RoutePolicy&) = delete;
  RoutePolicy& operator=(const RoutePolicy&) = delete;

  // Resolves/validates policy before dialing and snapshots the non-ESMAIRO
  // path for every direct exception while it is still unambiguous.
  bool Prepare(const std::vector<NativeRouteRule>& rules,
               std::wstring* error, DWORD* error_code);

  // Installs all routes transactionally after RAS is connected. Any partial
  // installation is rolled back before an error is returned.
  bool Apply(HRASCONN connection, std::wstring* error, DWORD* error_code);

  // Removes only routes created by this policy instance. Cleanup is retryable;
  // rows that fail deletion remain owned for the next call.
  bool Cleanup(std::wstring* error, DWORD* error_code);

  bool active() const { return !owned_routes_.empty(); }
  size_t prepared_route_count() const { return prepared_.size(); }

 private:
  struct PreparedRoute {
    ResolvedPrefix destination;
    RouteChoice choice = RouteChoice::kVpn;
    RoutePath direct_path{};
  };

  bool ResolveRule(const NativeRouteRule& rule,
                   std::vector<ResolvedPrefix>* prefixes,
                   std::wstring* error, DWORD* error_code);
  bool RejectConflicts(std::wstring* error, DWORD* error_code) const;
  static std::wstring ErrorMessage(DWORD code);

  RouteApi* api_;
  std::vector<PreparedRoute> prepared_;
  std::vector<OwnedRoute> owned_routes_;
};

}  // namespace esmairo
