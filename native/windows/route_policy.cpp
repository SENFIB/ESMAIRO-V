#include "route_policy.h"

#include <iphlpapi.h>
#include <raserror.h>
#include <ws2tcpip.h>

#include <algorithm>
#include <array>
#include <cstring>
#include <cwctype>
#include <limits>

namespace esmairo {
namespace {

constexpr ULONG kOwnedRouteMetric = 7;
constexpr size_t kMaximumResolvedPrefixes = 512;

size_t AddressLength(ADDRESS_FAMILY family) {
  return family == AF_INET ? 4u : family == AF_INET6 ? 16u : 0u;
}

const unsigned char* AddressBytes(const SOCKADDR_INET& address) {
  if (address.si_family == AF_INET) {
    return reinterpret_cast<const unsigned char*>(&address.Ipv4.sin_addr);
  }
  if (address.si_family == AF_INET6) {
    return reinterpret_cast<const unsigned char*>(&address.Ipv6.sin6_addr);
  }
  return nullptr;
}

unsigned char* AddressBytes(SOCKADDR_INET* address) {
  if (address->si_family == AF_INET) {
    return reinterpret_cast<unsigned char*>(&address->Ipv4.sin_addr);
  }
  if (address->si_family == AF_INET6) {
    return reinterpret_cast<unsigned char*>(&address->Ipv6.sin6_addr);
  }
  return nullptr;
}

std::wstring Trim(const std::wstring& value) {
  const auto first = std::find_if_not(value.begin(), value.end(), iswspace);
  const auto last = std::find_if_not(value.rbegin(), value.rend(), iswspace)
                        .base();
  return first < last ? std::wstring(first, last) : std::wstring();
}

bool ParseAddress(const std::wstring& value, SOCKADDR_INET* address) {
  *address = {};
  address->Ipv4.sin_family = AF_INET;
  if (InetPtonW(AF_INET, value.c_str(), &address->Ipv4.sin_addr) == 1) {
    return true;
  }
  *address = {};
  address->Ipv6.sin6_family = AF_INET6;
  if (InetPtonW(AF_INET6, value.c_str(), &address->Ipv6.sin6_addr) == 1) {
    return true;
  }
  *address = {};
  return false;
}

int CompareAddress(const SOCKADDR_INET& left, const SOCKADDR_INET& right) {
  if (left.si_family != right.si_family) {
    return left.si_family < right.si_family ? -1 : 1;
  }
  const size_t length = AddressLength(left.si_family);
  return std::memcmp(AddressBytes(left), AddressBytes(right), length);
}

void Normalize(ResolvedPrefix* prefix) {
  unsigned char* bytes = AddressBytes(&prefix->destination.Prefix);
  const size_t length = AddressLength(prefix->destination.Prefix.si_family);
  const size_t bits = length * 8;
  for (size_t bit = prefix->destination.PrefixLength; bit < bits; ++bit) {
    bytes[bit / 8] &= static_cast<unsigned char>(
        ~(1u << static_cast<unsigned int>(7u - (bit % 8u))));
  }
}

bool PrefixContains(const ResolvedPrefix& outer,
                    const ResolvedPrefix& inner) {
  if (outer.destination.Prefix.si_family !=
          inner.destination.Prefix.si_family ||
      outer.destination.PrefixLength > inner.destination.PrefixLength) {
    return false;
  }
  const unsigned char* left = AddressBytes(outer.destination.Prefix);
  const unsigned char* right = AddressBytes(inner.destination.Prefix);
  const size_t full_bytes = outer.destination.PrefixLength / 8;
  const size_t remainder = outer.destination.PrefixLength % 8;
  if (full_bytes != 0 && std::memcmp(left, right, full_bytes) != 0) {
    return false;
  }
  if (remainder == 0) return true;
  const unsigned char mask =
      static_cast<unsigned char>(0xffu << (8u - remainder));
  return (left[full_bytes] & mask) == (right[full_bytes] & mask);
}

SOCKADDR_INET BlockEnd(const SOCKADDR_INET& start, unsigned char prefix) {
  SOCKADDR_INET result = start;
  unsigned char* bytes = AddressBytes(&result);
  const size_t bits = AddressLength(result.si_family) * 8;
  for (size_t bit = prefix; bit < bits; ++bit) {
    bytes[bit / 8] |= static_cast<unsigned char>(
        1u << static_cast<unsigned int>(7u - (bit % 8u)));
  }
  return result;
}

size_t TrailingZeroBits(const SOCKADDR_INET& address) {
  const unsigned char* bytes = AddressBytes(address);
  const size_t length = AddressLength(address.si_family);
  size_t result = 0;
  for (size_t index = length; index > 0; --index) {
    unsigned char value = bytes[index - 1];
    if (value == 0) {
      result += 8;
      continue;
    }
    while ((value & 1u) == 0) {
      ++result;
      value = static_cast<unsigned char>(value >> 1u);
    }
    break;
  }
  return result;
}

bool IncrementAddress(const SOCKADDR_INET& value, SOCKADDR_INET* result) {
  *result = value;
  unsigned char* bytes = AddressBytes(result);
  const size_t length = AddressLength(result->si_family);
  for (size_t index = length; index > 0; --index) {
    ++bytes[index - 1];
    if (bytes[index - 1] != 0) return true;
  }
  return false;
}

bool ExpandRange(const SOCKADDR_INET& start, const SOCKADDR_INET& end,
                 std::vector<ResolvedPrefix>* prefixes) {
  if (start.si_family != end.si_family || CompareAddress(start, end) > 0) {
    return false;
  }
  const size_t bits = AddressLength(start.si_family) * 8;
  SOCKADDR_INET current = start;
  while (CompareAddress(current, end) <= 0) {
    size_t prefix_length = bits - TrailingZeroBits(current);
    SOCKADDR_INET block_end = BlockEnd(
        current, static_cast<unsigned char>(prefix_length));
    while (CompareAddress(block_end, end) > 0 && prefix_length < bits) {
      ++prefix_length;
      block_end =
          BlockEnd(current, static_cast<unsigned char>(prefix_length));
    }
    ResolvedPrefix prefix;
    prefix.destination.Prefix = current;
    prefix.destination.PrefixLength =
        static_cast<unsigned char>(prefix_length);
    Normalize(&prefix);
    prefixes->push_back(prefix);
    if (prefixes->size() > kMaximumResolvedPrefixes ||
        CompareAddress(block_end, end) >= 0) {
      return prefixes->size() <= kMaximumResolvedPrefixes;
    }
    if (!IncrementAddress(block_end, &current)) break;
  }
  return true;
}

bool ParseIpTarget(const std::wstring& raw,
                   std::vector<ResolvedPrefix>* prefixes) {
  const std::wstring value = Trim(raw);
  if (value.empty() || value.find_first_of(L"\r\n") != std::wstring::npos) {
    return false;
  }
  const size_t dash = value.find(L'-');
  if (dash != std::wstring::npos) {
    SOCKADDR_INET start{};
    SOCKADDR_INET end{};
    if (!ParseAddress(Trim(value.substr(0, dash)), &start) ||
        !ParseAddress(Trim(value.substr(dash + 1)), &end)) {
      return false;
    }
    return ExpandRange(start, end, prefixes);
  }

  const size_t slash = value.find(L'/');
  const std::wstring address_text = value.substr(0, slash);
  SOCKADDR_INET address{};
  if (!ParseAddress(address_text, &address)) return false;
  const size_t maximum = AddressLength(address.si_family) * 8;
  size_t prefix_length = maximum;
  if (slash != std::wstring::npos) {
    if (value.find(L'/', slash + 1) != std::wstring::npos) return false;
    const std::wstring prefix_text = value.substr(slash + 1);
    if (prefix_text.empty() ||
        !std::all_of(prefix_text.begin(), prefix_text.end(), iswdigit)) {
      return false;
    }
    try {
      prefix_length = std::stoul(prefix_text);
    } catch (...) {
      return false;
    }
    if (prefix_length > maximum) return false;
  }
  ResolvedPrefix prefix;
  prefix.destination.Prefix = address;
  prefix.destination.PrefixLength =
      static_cast<unsigned char>(prefix_length);
  Normalize(&prefix);
  prefixes->push_back(prefix);
  return true;
}

class WindowsRouteApi final : public RouteApi {
 public:
  DWORD ResolveDomain(const std::wstring& domain,
                      std::vector<ResolvedPrefix>* prefixes) override {
    prefixes->clear();
    ADDRINFOW hints{};
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    ADDRINFOW* result = nullptr;
    const int status = GetAddrInfoW(domain.c_str(), nullptr, &hints, &result);
    if (status != 0) return static_cast<DWORD>(status);
    for (const ADDRINFOW* item = result; item != nullptr;
         item = item->ai_next) {
      ResolvedPrefix prefix;
      if (item->ai_family == AF_INET &&
          item->ai_addrlen >= static_cast<int>(sizeof(SOCKADDR_IN))) {
        prefix.destination.Prefix.Ipv4 =
            *reinterpret_cast<const SOCKADDR_IN*>(item->ai_addr);
        prefix.destination.PrefixLength = 32;
      } else if (item->ai_family == AF_INET6 &&
                 item->ai_addrlen >=
                     static_cast<int>(sizeof(SOCKADDR_IN6))) {
        prefix.destination.Prefix.Ipv6 =
            *reinterpret_cast<const SOCKADDR_IN6*>(item->ai_addr);
        prefix.destination.PrefixLength = 128;
      } else {
        continue;
      }
      const auto duplicate =
          std::find(prefixes->begin(), prefixes->end(), prefix);
      if (duplicate == prefixes->end()) prefixes->push_back(prefix);
      if (prefixes->size() > kMaximumResolvedPrefixes) {
        FreeAddrInfoW(result);
        return ERROR_BUFFER_OVERFLOW;
      }
    }
    FreeAddrInfoW(result);
    return prefixes->empty() ? ERROR_NOT_FOUND : ERROR_SUCCESS;
  }

  DWORD BestDirectPath(const ResolvedPrefix& destination,
                       RoutePath* path) override {
    MIB_IPFORWARD_ROW2 row{};
    SOCKADDR_INET source{};
    const DWORD result = GetBestRoute2(
        nullptr, 0, nullptr, &destination.destination.Prefix, 0, &row, &source);
    if (result != NO_ERROR) return result;
    path->interface_luid = row.InterfaceLuid;
    path->next_hop = row.NextHop;
    return ERROR_SUCCESS;
  }

  DWORD TunnelInterface(HRASCONN connection,
                        NET_LUID* interface_luid) override {
    RASPPPIPW projection{};
    projection.dwSize = sizeof(projection);
    DWORD size = sizeof(projection);
    DWORD result = RasGetProjectionInfoW(connection, RASP_PppIp, &projection,
                                         &size);
    if (result != ERROR_SUCCESS) return result;
    IN_ADDR projected{};
    if (InetPtonW(AF_INET, projection.szIpAddress, &projected) != 1) {
      return ERROR_INVALID_DATA;
    }
    PMIB_UNICASTIPADDRESS_TABLE table = nullptr;
    result = GetUnicastIpAddressTable(AF_INET, &table);
    if (result != NO_ERROR) return result;
    DWORD match = ERROR_NOT_FOUND;
    for (ULONG index = 0; index < table->NumEntries; ++index) {
      const auto& row = table->Table[index];
      if (row.Address.si_family == AF_INET &&
          row.Address.Ipv4.sin_addr.S_un.S_addr == projected.S_un.S_addr) {
        *interface_luid = row.InterfaceLuid;
        match = ERROR_SUCCESS;
        break;
      }
    }
    FreeMibTable(table);
    return match;
  }

  DWORD AddRoute(const ResolvedPrefix& destination, const RoutePath& path,
                 OwnedRoute* route) override {
    InitializeIpForwardEntry(&route->row);
    route->row.InterfaceLuid = path.interface_luid;
    route->row.DestinationPrefix = destination.destination;
    route->row.NextHop = path.next_hop;
    route->row.Metric = kOwnedRouteMetric;
    route->row.Protocol = MIB_IPPROTO_NETMGMT;
    route->row.Origin = NlroManual;
    return CreateIpForwardEntry2(&route->row);
  }

  DWORD DeleteRoute(const OwnedRoute& route) override {
    MIB_IPFORWARD_ROW2 row = route.row;
    return DeleteIpForwardEntry2(&row);
  }
};

RouteApi* SystemRouteApi() {
  static WindowsRouteApi api;
  return &api;
}

}  // namespace

bool ResolvedPrefix::operator==(const ResolvedPrefix& other) const {
  if (destination.Prefix.si_family != other.destination.Prefix.si_family ||
      destination.PrefixLength != other.destination.PrefixLength) {
    return false;
  }
  const size_t length = AddressLength(destination.Prefix.si_family);
  return length != 0 &&
         std::memcmp(AddressBytes(destination.Prefix),
                     AddressBytes(other.destination.Prefix), length) == 0;
}

RoutePolicy::RoutePolicy() : RoutePolicy(SystemRouteApi()) {}

RoutePolicy::RoutePolicy(RouteApi* api)
    : api_(api == nullptr ? SystemRouteApi() : api) {}

bool RoutePolicy::Prepare(const std::vector<NativeRouteRule>& rules,
                          std::wstring* error, DWORD* error_code) {
  if (!owned_routes_.empty()) {
    *error_code = ERROR_BUSY;
    *error = L"Owned routes must be removed before preparing a new policy.";
    return false;
  }
  prepared_.clear();
  std::vector<NativeRouteRule> ordered = rules;
  std::stable_sort(ordered.begin(), ordered.end(),
                   [](const NativeRouteRule& left,
                      const NativeRouteRule& right) {
                     return left.priority > right.priority;
                   });
  for (const auto& rule : ordered) {
    std::vector<ResolvedPrefix> prefixes;
    if (!ResolveRule(rule, &prefixes, error, error_code)) {
      prepared_.clear();
      return false;
    }
    for (const auto& prefix : prefixes) {
      const auto duplicate = std::find_if(
          prepared_.begin(), prepared_.end(),
          [&prefix, &rule](const PreparedRoute& item) {
            return item.destination == prefix && item.choice == rule.route;
          });
      if (duplicate != prepared_.end()) continue;
      PreparedRoute prepared;
      prepared.destination = prefix;
      prepared.choice = rule.route;
      if (rule.route == RouteChoice::kDirect) {
        const DWORD result = api_->BestDirectPath(prefix, &prepared.direct_path);
        if (result != ERROR_SUCCESS) {
          *error_code = result;
          *error = L"Could not snapshot the direct route: " +
                   ErrorMessage(result);
          prepared_.clear();
          return false;
        }
      }
      prepared_.push_back(prepared);
      if (prepared_.size() > kMaximumResolvedPrefixes) {
        *error_code = ERROR_BUFFER_OVERFLOW;
        *error = L"The routing policy resolves to too many network prefixes.";
        prepared_.clear();
        return false;
      }
    }
  }
  if (!RejectConflicts(error, error_code)) {
    prepared_.clear();
    return false;
  }
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

bool RoutePolicy::ResolveRule(const NativeRouteRule& rule,
                              std::vector<ResolvedPrefix>* prefixes,
                              std::wstring* error, DWORD* error_code) {
  DWORD result = ERROR_SUCCESS;
  if (rule.type == RouteRuleType::kDomain) {
    const std::wstring domain = Trim(rule.target);
    if (domain.empty() || domain.find_first_of(L"/\\\r\n") !=
                              std::wstring::npos) {
      result = ERROR_INVALID_PARAMETER;
    } else {
      result = api_->ResolveDomain(domain, prefixes);
    }
  } else if (!ParseIpTarget(rule.target, prefixes)) {
    result = ERROR_INVALID_PARAMETER;
  }
  if (result == ERROR_SUCCESS && !prefixes->empty()) return true;
  if (result == ERROR_SUCCESS) result = ERROR_NOT_FOUND;
  *error_code = result;
  *error = L"Could not resolve routing target '" + rule.target + L"': " +
           ErrorMessage(result);
  return false;
}

bool RoutePolicy::RejectConflicts(std::wstring* error,
                                  DWORD* error_code) const {
  for (size_t left = 0; left < prepared_.size(); ++left) {
    for (size_t right = left + 1; right < prepared_.size(); ++right) {
      if (prepared_[left].choice == prepared_[right].choice) continue;
      if (PrefixContains(prepared_[left].destination,
                         prepared_[right].destination) ||
          PrefixContains(prepared_[right].destination,
                         prepared_[left].destination)) {
        *error_code = ERROR_INVALID_DATA;
        *error = L"Overlapping VPN and direct routes cannot preserve rule "
                 L"priority with the Windows route table.";
        return false;
      }
    }
  }
  return true;
}

bool RoutePolicy::Apply(HRASCONN connection, std::wstring* error,
                        DWORD* error_code) {
  if (!owned_routes_.empty()) {
    *error_code = ERROR_ALREADY_EXISTS;
    *error = L"Routing policy is already active.";
    return false;
  }
  const bool needs_tunnel = std::any_of(
      prepared_.begin(), prepared_.end(), [](const PreparedRoute& route) {
        return route.choice == RouteChoice::kVpn;
      });
  NET_LUID tunnel_luid{};
  if (needs_tunnel) {
    const DWORD result = api_->TunnelInterface(connection, &tunnel_luid);
    if (result != ERROR_SUCCESS) {
      *error_code = result;
      *error = L"Could not identify the RAS tunnel interface: " +
               ErrorMessage(result);
      return false;
    }
  }

  for (const auto& prepared : prepared_) {
    RoutePath path = prepared.direct_path;
    if (prepared.choice == RouteChoice::kVpn) {
      path = {};
      path.interface_luid = tunnel_luid;
      path.next_hop.si_family =
          prepared.destination.destination.Prefix.si_family;
    }
    OwnedRoute route;
    const DWORD result = api_->AddRoute(prepared.destination, path, &route);
    if (result != ERROR_SUCCESS) {
      std::wstring rollback_error;
      DWORD rollback_code = ERROR_SUCCESS;
      Cleanup(&rollback_error, &rollback_code);
      *error_code = result;
      *error = L"Could not install an owned route: " + ErrorMessage(result);
      if (!rollback_error.empty()) {
        *error += L" Rollback also failed: " + rollback_error;
      }
      return false;
    }
    owned_routes_.push_back(route);
  }
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

bool RoutePolicy::Cleanup(std::wstring* error, DWORD* error_code) {
  std::vector<OwnedRoute> failed;
  DWORD first_error = ERROR_SUCCESS;
  for (auto iterator = owned_routes_.rbegin();
       iterator != owned_routes_.rend(); ++iterator) {
    const DWORD result = api_->DeleteRoute(*iterator);
    if (result == ERROR_SUCCESS || result == ERROR_NOT_FOUND ||
        result == ERROR_FILE_NOT_FOUND) {
      continue;
    }
    if (first_error == ERROR_SUCCESS) first_error = result;
    failed.push_back(*iterator);
  }
  std::reverse(failed.begin(), failed.end());
  owned_routes_.swap(failed);
  if (!owned_routes_.empty()) {
    *error_code = first_error;
    *error = L"Could not remove all owned routes: " +
             ErrorMessage(first_error);
    return false;
  }
  prepared_.clear();
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

std::wstring RoutePolicy::ErrorMessage(DWORD code) {
  wchar_t* native = nullptr;
  const DWORD length = FormatMessageW(
      FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM |
          FORMAT_MESSAGE_IGNORE_INSERTS,
      nullptr, code, 0, reinterpret_cast<wchar_t*>(&native), 0, nullptr);
  std::wstring message =
      length == 0 || native == nullptr ? L"Windows error " +
                                             std::to_wstring(code)
                                       : std::wstring(native, length);
  if (native != nullptr) LocalFree(native);
  while (!message.empty() && iswspace(message.back())) message.pop_back();
  return message;
}

}  // namespace esmairo
