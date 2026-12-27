#include "route_policy.h"

#include <ws2ipdef.h>
#include <iphlpapi.h>
#include <raserror.h>
#include <winreg.h>
#include <ws2tcpip.h>

#include <algorithm>
#include <array>
#include <cstring>
#include <cwctype>
#include <limits>
#include <utility>

namespace esmairo {
namespace {

constexpr ULONG kOwnedRouteMetric = 7;
constexpr size_t kMaximumResolvedPrefixes = 512;
constexpr uint32_t kJournalMagic = 0x31525645;  // EVR1, little-endian.
constexpr uint32_t kJournalVersion = 1;
constexpr wchar_t kJournalKey[] = L"Software\\ESMAIRO-V\\RoutePolicy";
constexpr wchar_t kJournalValue[] = L"OwnedRoutesV1";

void AppendInteger(std::vector<unsigned char>* bytes, uint64_t value,
                   size_t width) {
  for (size_t index = 0; index < width; ++index) {
    bytes->push_back(static_cast<unsigned char>(value & 0xffu));
    value >>= 8u;
  }
}

bool ReadInteger(const std::vector<unsigned char>& bytes, size_t* offset,
                 size_t width, uint64_t* value) {
  if (width > bytes.size() || *offset > bytes.size() - width) return false;
  *value = 0;
  for (size_t index = 0; index < width; ++index) {
    *value |= static_cast<uint64_t>(bytes[*offset + index]) << (index * 8u);
  }
  *offset += width;
  return true;
}

bool ValidJournalAddress(const IpAddress& address) {
  return address.family == AF_INET || address.family == AF_INET6;
}

std::vector<unsigned char> SerializeRoutes(
    const std::vector<OwnedRoute>& routes) {
  std::vector<unsigned char> bytes;
  bytes.reserve(12 + routes.size() * 49);
  AppendInteger(&bytes, kJournalMagic, 4);
  AppendInteger(&bytes, kJournalVersion, 4);
  AppendInteger(&bytes, routes.size(), 4);
  for (const auto& route : routes) {
    AppendInteger(&bytes, route.destination.address.family, 2);
    AppendInteger(&bytes, route.destination.prefix_length, 1);
    bytes.insert(bytes.end(), route.destination.address.bytes.begin(),
                 route.destination.address.bytes.end());
    AppendInteger(&bytes, route.path.interface_luid, 8);
    AppendInteger(&bytes, route.path.next_hop.family, 2);
    bytes.insert(bytes.end(), route.path.next_hop.bytes.begin(),
                 route.path.next_hop.bytes.end());
    AppendInteger(&bytes, route.metric, 4);
  }
  return bytes;
}

bool DeserializeRoutes(const std::vector<unsigned char>& bytes,
                       std::vector<OwnedRoute>* routes) {
  routes->clear();
  size_t offset = 0;
  uint64_t magic = 0;
  uint64_t version = 0;
  uint64_t count = 0;
  if (!ReadInteger(bytes, &offset, 4, &magic) ||
      !ReadInteger(bytes, &offset, 4, &version) ||
      !ReadInteger(bytes, &offset, 4, &count) ||
      magic != kJournalMagic || version != kJournalVersion ||
      count > kMaximumResolvedPrefixes ||
      bytes.size() != 12 + static_cast<size_t>(count) * 49) {
    return false;
  }
  routes->reserve(static_cast<size_t>(count));
  for (size_t index = 0; index < count; ++index) {
    OwnedRoute route;
    uint64_t value = 0;
    if (!ReadInteger(bytes, &offset, 2, &value)) return false;
    route.destination.address.family = static_cast<ADDRESS_FAMILY>(value);
    if (!ReadInteger(bytes, &offset, 1, &value)) return false;
    route.destination.prefix_length = static_cast<uint8_t>(value);
    if (offset > bytes.size() - route.destination.address.bytes.size()) {
      return false;
    }
    std::copy_n(bytes.begin() + offset,
                route.destination.address.bytes.size(),
                route.destination.address.bytes.begin());
    offset += route.destination.address.bytes.size();
    if (!ReadInteger(bytes, &offset, 8, &route.path.interface_luid) ||
        !ReadInteger(bytes, &offset, 2, &value)) {
      return false;
    }
    route.path.next_hop.family = static_cast<ADDRESS_FAMILY>(value);
    if (offset > bytes.size() - route.path.next_hop.bytes.size()) return false;
    std::copy_n(bytes.begin() + offset, route.path.next_hop.bytes.size(),
                route.path.next_hop.bytes.begin());
    offset += route.path.next_hop.bytes.size();
    if (!ReadInteger(bytes, &offset, 4, &value)) return false;
    route.metric = static_cast<uint32_t>(value);
    const size_t maximum_prefix =
        route.destination.address.family == AF_INET ? 32u : 128u;
    if (!ValidJournalAddress(route.destination.address) ||
        route.destination.prefix_length > maximum_prefix ||
        route.path.interface_luid == 0 ||
        route.path.next_hop.family != route.destination.address.family ||
        route.metric != kOwnedRouteMetric) {
      routes->clear();
      return false;
    }
    routes->push_back(route);
  }
  return true;
}

class WindowsRouteJournal final : public RouteJournal {
 public:
  DWORD Load(std::vector<OwnedRoute>* routes) override {
    routes->clear();
    HKEY key = nullptr;
    LSTATUS status = RegOpenKeyExW(HKEY_CURRENT_USER, kJournalKey, 0,
                                   KEY_QUERY_VALUE, &key);
    if (status == ERROR_FILE_NOT_FOUND) return ERROR_SUCCESS;
    if (status != ERROR_SUCCESS) return static_cast<DWORD>(status);
    DWORD type = 0;
    DWORD size = 0;
    status = RegQueryValueExW(key, kJournalValue, nullptr, &type, nullptr,
                              &size);
    if (status == ERROR_FILE_NOT_FOUND) {
      RegCloseKey(key);
      return ERROR_SUCCESS;
    }
    if (status != ERROR_SUCCESS || type != REG_BINARY ||
        size > 12 + kMaximumResolvedPrefixes * 49) {
      RegCloseKey(key);
      return status == ERROR_SUCCESS ? ERROR_INVALID_DATA
                                     : static_cast<DWORD>(status);
    }
    std::vector<unsigned char> bytes(size);
    status = RegQueryValueExW(key, kJournalValue, nullptr, &type,
                              bytes.data(), &size);
    RegCloseKey(key);
    if (status != ERROR_SUCCESS) return static_cast<DWORD>(status);
    return DeserializeRoutes(bytes, routes) ? ERROR_SUCCESS
                                            : ERROR_INVALID_DATA;
  }

  DWORD Save(const std::vector<OwnedRoute>& routes) override {
    if (routes.size() > kMaximumResolvedPrefixes) return ERROR_BUFFER_OVERFLOW;
    HKEY key = nullptr;
    if (routes.empty()) {
      LSTATUS status = RegOpenKeyExW(HKEY_CURRENT_USER, kJournalKey, 0,
                                     KEY_SET_VALUE, &key);
      if (status == ERROR_FILE_NOT_FOUND) return ERROR_SUCCESS;
      if (status != ERROR_SUCCESS) return static_cast<DWORD>(status);
      status = RegDeleteValueW(key, kJournalValue);
      if (status == ERROR_FILE_NOT_FOUND) status = ERROR_SUCCESS;
      if (status == ERROR_SUCCESS) {
        const LSTATUS flush = RegFlushKey(key);
        if (flush != ERROR_SUCCESS) status = flush;
      }
      RegCloseKey(key);
      return static_cast<DWORD>(status);
    }

    DWORD disposition = 0;
    LSTATUS status = RegCreateKeyExW(
        HKEY_CURRENT_USER, kJournalKey, 0, nullptr, REG_OPTION_NON_VOLATILE,
        KEY_SET_VALUE, nullptr, &key, &disposition);
    if (status != ERROR_SUCCESS) return static_cast<DWORD>(status);
    const std::vector<unsigned char> bytes = SerializeRoutes(routes);
    status = RegSetValueExW(key, kJournalValue, 0, REG_BINARY, bytes.data(),
                            static_cast<DWORD>(bytes.size()));
    if (status == ERROR_SUCCESS) {
      const LSTATUS flush = RegFlushKey(key);
      if (flush != ERROR_SUCCESS) status = flush;
    }
    RegCloseKey(key);
    return static_cast<DWORD>(status);
  }
};

class NullRouteJournal final : public RouteJournal {
 public:
  DWORD Load(std::vector<OwnedRoute>* routes) override {
    routes->clear();
    return ERROR_SUCCESS;
  }
  DWORD Save(const std::vector<OwnedRoute>&) override { return ERROR_SUCCESS; }
};

RouteJournal* SystemRouteJournal() {
  static WindowsRouteJournal journal;
  return &journal;
}

RouteJournal* EmptyRouteJournal() {
  static NullRouteJournal journal;
  return &journal;
}

size_t AddressLength(ADDRESS_FAMILY family) {
  return family == AF_INET ? 4u : family == AF_INET6 ? 16u : 0u;
}

std::wstring Trim(const std::wstring& value) {
  const auto whitespace = [](wchar_t character) {
    return iswspace(character) != 0;
  };
  const auto first =
      std::find_if_not(value.begin(), value.end(), whitespace);
  const auto last =
      std::find_if_not(value.rbegin(), value.rend(), whitespace).base();
  return first < last ? std::wstring(first, last) : std::wstring();
}

bool ParseAddress(const std::wstring& value, IpAddress* address) {
  *address = {};
  if (InetPtonW(AF_INET, value.c_str(), address->bytes.data()) == 1) {
    address->family = AF_INET;
    return true;
  }
  *address = {};
  if (InetPtonW(AF_INET6, value.c_str(), address->bytes.data()) == 1) {
    address->family = AF_INET6;
    return true;
  }
  *address = {};
  return false;
}

int CompareAddress(const IpAddress& left, const IpAddress& right) {
  if (left.family != right.family) {
    return left.family < right.family ? -1 : 1;
  }
  return std::memcmp(left.bytes.data(), right.bytes.data(),
                     AddressLength(left.family));
}

void Normalize(ResolvedPrefix* prefix) {
  const size_t bits = AddressLength(prefix->address.family) * 8;
  for (size_t bit = prefix->prefix_length; bit < bits; ++bit) {
    prefix->address.bytes[bit / 8] &= static_cast<unsigned char>(
        ~(1u << static_cast<unsigned int>(7u - (bit % 8u))));
  }
}

bool PrefixContains(const ResolvedPrefix& outer,
                    const ResolvedPrefix& inner) {
  if (outer.address.family != inner.address.family ||
      outer.prefix_length > inner.prefix_length) {
    return false;
  }
  const size_t full_bytes = outer.prefix_length / 8;
  const size_t remainder = outer.prefix_length % 8;
  if (full_bytes != 0 &&
      std::memcmp(outer.address.bytes.data(), inner.address.bytes.data(),
                  full_bytes) != 0) {
    return false;
  }
  if (remainder == 0) return true;
  const unsigned char mask =
      static_cast<unsigned char>(0xffu << (8u - remainder));
  return (outer.address.bytes[full_bytes] & mask) ==
         (inner.address.bytes[full_bytes] & mask);
}

IpAddress BlockEnd(const IpAddress& start, unsigned char prefix) {
  IpAddress result = start;
  const size_t bits = AddressLength(result.family) * 8;
  for (size_t bit = prefix; bit < bits; ++bit) {
    result.bytes[bit / 8] |= static_cast<unsigned char>(
        1u << static_cast<unsigned int>(7u - (bit % 8u)));
  }
  return result;
}

size_t TrailingZeroBits(const IpAddress& address) {
  const size_t length = AddressLength(address.family);
  size_t result = 0;
  for (size_t index = length; index > 0; --index) {
    unsigned char value = address.bytes[index - 1];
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

bool IncrementAddress(const IpAddress& value, IpAddress* result) {
  *result = value;
  const size_t length = AddressLength(result->family);
  for (size_t index = length; index > 0; --index) {
    ++result->bytes[index - 1];
    if (result->bytes[index - 1] != 0) return true;
  }
  return false;
}

bool ExpandRange(const IpAddress& start, const IpAddress& end,
                 std::vector<ResolvedPrefix>* prefixes) {
  if (start.family != end.family || CompareAddress(start, end) > 0) {
    return false;
  }
  const size_t bits = AddressLength(start.family) * 8;
  IpAddress current = start;
  while (CompareAddress(current, end) <= 0) {
    size_t prefix_length = bits - TrailingZeroBits(current);
    IpAddress block_end =
        BlockEnd(current, static_cast<unsigned char>(prefix_length));
    while (CompareAddress(block_end, end) > 0 && prefix_length < bits) {
      ++prefix_length;
      block_end =
          BlockEnd(current, static_cast<unsigned char>(prefix_length));
    }
    ResolvedPrefix prefix;
    prefix.address = current;
    prefix.prefix_length = static_cast<uint8_t>(prefix_length);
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
    IpAddress start;
    IpAddress end;
    if (!ParseAddress(Trim(value.substr(0, dash)), &start) ||
        !ParseAddress(Trim(value.substr(dash + 1)), &end)) {
      return false;
    }
    return ExpandRange(start, end, prefixes);
  }

  const size_t slash = value.find(L'/');
  const std::wstring address_text = value.substr(0, slash);
  IpAddress address;
  if (!ParseAddress(address_text, &address)) return false;
  const size_t maximum = AddressLength(address.family) * 8;
  size_t prefix_length = maximum;
  if (slash != std::wstring::npos) {
    if (value.find(L'/', slash + 1) != std::wstring::npos) return false;
    const std::wstring prefix_text = value.substr(slash + 1);
    const auto digit = [](wchar_t character) {
      return iswdigit(character) != 0;
    };
    if (prefix_text.empty() ||
        !std::all_of(prefix_text.begin(), prefix_text.end(), digit)) {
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
  prefix.address = address;
  prefix.prefix_length = static_cast<uint8_t>(prefix_length);
  Normalize(&prefix);
  prefixes->push_back(prefix);
  return true;
}

SOCKADDR_INET NativeAddress(const IpAddress& address) {
  SOCKADDR_INET native{};
  native.si_family = address.family;
  if (address.family == AF_INET) {
    std::memcpy(&native.Ipv4.sin_addr, address.bytes.data(), 4);
  } else if (address.family == AF_INET6) {
    std::memcpy(&native.Ipv6.sin6_addr, address.bytes.data(), 16);
  }
  return native;
}

IpAddress PortableAddress(const SOCKADDR_INET& native) {
  IpAddress address;
  address.family = native.si_family;
  if (native.si_family == AF_INET) {
    std::memcpy(address.bytes.data(), &native.Ipv4.sin_addr, 4);
  } else if (native.si_family == AF_INET6) {
    std::memcpy(address.bytes.data(), &native.Ipv6.sin6_addr, 16);
  }
  return address;
}

IP_ADDRESS_PREFIX NativePrefix(const ResolvedPrefix& prefix) {
  IP_ADDRESS_PREFIX native{};
  native.Prefix = NativeAddress(prefix.address);
  native.PrefixLength = prefix.prefix_length;
  return native;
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
          item->ai_addrlen >= sizeof(SOCKADDR_IN)) {
        SOCKADDR_INET native{};
        native.Ipv4 = *reinterpret_cast<const SOCKADDR_IN*>(item->ai_addr);
        prefix.address = PortableAddress(native);
        prefix.prefix_length = 32;
      } else if (item->ai_family == AF_INET6 &&
                 item->ai_addrlen >= sizeof(SOCKADDR_IN6)) {
        SOCKADDR_INET native{};
        native.Ipv6 = *reinterpret_cast<const SOCKADDR_IN6*>(item->ai_addr);
        prefix.address = PortableAddress(native);
        prefix.prefix_length = 128;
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
    const SOCKADDR_INET native_destination = NativeAddress(destination.address);
    const DWORD result = GetBestRoute2(
        nullptr, 0, nullptr, &native_destination, 0, &row, &source);
    if (result != NO_ERROR) return result;
    path->interface_luid = row.InterfaceLuid.Value;
    path->next_hop = PortableAddress(row.NextHop);
    return ERROR_SUCCESS;
  }

  DWORD TunnelInterface(HRASCONN connection,
                        uint64_t* interface_luid) override {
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
        *interface_luid = row.InterfaceLuid.Value;
        match = ERROR_SUCCESS;
        break;
      }
    }
    FreeMibTable(table);
    return match;
  }

  DWORD AddRoute(const OwnedRoute& route) override {
    MIB_IPFORWARD_ROW2 row{};
    InitializeIpForwardEntry(&row);
    row.InterfaceLuid.Value = route.path.interface_luid;
    row.DestinationPrefix = NativePrefix(route.destination);
    row.NextHop = NativeAddress(route.path.next_hop);
    row.Metric = route.metric;
    row.Protocol = MIB_IPPROTO_NETMGMT;
    row.Origin = NlroManual;
    return CreateIpForwardEntry2(&row);
  }

  DWORD DeleteRoute(const OwnedRoute& route) override {
    MIB_IPFORWARD_ROW2 row{};
    InitializeIpForwardEntry(&row);
    row.InterfaceLuid.Value = route.path.interface_luid;
    row.DestinationPrefix = NativePrefix(route.destination);
    row.NextHop = NativeAddress(route.path.next_hop);
    row.Metric = route.metric;
    row.Protocol = MIB_IPPROTO_NETMGMT;
    row.Origin = NlroManual;
    return DeleteIpForwardEntry2(&row);
  }
};

RouteApi* SystemRouteApi() {
  static WindowsRouteApi api;
  return &api;
}

}  // namespace

bool IpAddress::operator==(const IpAddress& other) const {
  const size_t length = AddressLength(family);
  return family == other.family && length != 0 &&
         std::memcmp(bytes.data(), other.bytes.data(), length) == 0;
}

bool ResolvedPrefix::operator==(const ResolvedPrefix& other) const {
  return prefix_length == other.prefix_length && address == other.address;
}

RoutePolicy::RoutePolicy()
    : RoutePolicy(nullptr, SystemRouteJournal()) {}

RoutePolicy::RoutePolicy(RouteApi* api)
    : RoutePolicy(api, api == nullptr ? SystemRouteJournal()
                                          : EmptyRouteJournal()) {}

RoutePolicy::RoutePolicy(RouteApi* api, RouteJournal* journal)
    : api_(api == nullptr ? SystemRouteApi() : api),
      journal_(journal == nullptr ? EmptyRouteJournal() : journal) {}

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
  uint64_t tunnel_luid = 0;
  if (needs_tunnel) {
    if (!IdentifyTunnel(connection, error, error_code)) return false;
    tunnel_luid = tunnel_interface_luid_;
  }

  for (const auto& prepared : prepared_) {
    RoutePath path = prepared.direct_path;
    if (prepared.choice == RouteChoice::kVpn) {
      path = {};
      path.interface_luid = tunnel_luid;
      path.next_hop.family = prepared.destination.address.family;
    }
    OwnedRoute route;
    route.destination = prepared.destination;
    route.path = path;
    route.metric = kOwnedRouteMetric;

    // Journal intent before mutating the system route table. A crash between
    // these operations leaves a harmless exact-row deletion intent rather than
    // an unowned route.
    std::vector<OwnedRoute> journal_routes = owned_routes_;
    journal_routes.push_back(route);
    const DWORD journal_result = journal_->Save(journal_routes);
    const DWORD result = journal_result == ERROR_SUCCESS
                             ? api_->AddRoute(route)
                             : journal_result;
    if (result != ERROR_SUCCESS) {
      std::wstring rollback_error;
      DWORD rollback_code = ERROR_SUCCESS;
      Cleanup(&rollback_error, &rollback_code);
      *error_code = result;
      *error = journal_result != ERROR_SUCCESS
                   ? L"Could not persist route ownership: " +
                         ErrorMessage(result)
                   : L"Could not install an owned route: " +
                         ErrorMessage(result);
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

bool RoutePolicy::IdentifyTunnel(HRASCONN connection, std::wstring* error,
                                 DWORD* error_code) {
  uint64_t luid = 0;
  const DWORD result = api_->TunnelInterface(connection, &luid);
  if (result != ERROR_SUCCESS || luid == 0) {
    *error_code = result == ERROR_SUCCESS ? ERROR_NOT_FOUND : result;
    *error = L"Could not identify the RAS tunnel interface: " +
             ErrorMessage(*error_code);
    return false;
  }
  tunnel_interface_luid_ = luid;
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

std::vector<ResolvedPrefix> RoutePolicy::prepared_prefixes(
    RouteChoice choice) const {
  std::vector<ResolvedPrefix> prefixes;
  for (const auto& route : prepared_) {
    if (route.choice != choice) continue;
    if (std::find(prefixes.begin(), prefixes.end(), route.destination) ==
        prefixes.end()) {
      prefixes.push_back(route.destination);
    }
  }
  return prefixes;
}

bool RoutePolicy::has_prepared_family(ADDRESS_FAMILY family) const {
  return std::any_of(prepared_.begin(), prepared_.end(),
                     [family](const PreparedRoute& route) {
                       return route.destination.address.family == family;
                     });
}

bool RoutePolicy::Cleanup(std::wstring* error, DWORD* error_code) {
  const std::vector<OwnedRoute> original = owned_routes_;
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
  const DWORD journal_result = journal_->Save(failed);
  if (journal_result != ERROR_SUCCESS) {
    // Retain even already-removed rows in memory. Deleting those exact rows
    // again is safe and avoids losing ownership if the journal write failed.
    owned_routes_ = original;
    *error_code = first_error == ERROR_SUCCESS ? journal_result : first_error;
    *error = first_error == ERROR_SUCCESS
                 ? L"Could not persist route cleanup: " +
                       ErrorMessage(journal_result)
                 : L"Could not remove all owned routes: " +
                       ErrorMessage(first_error) +
                       L" The recovery journal also failed: " +
                       ErrorMessage(journal_result);
    return false;
  }
  owned_routes_.swap(failed);
  if (!owned_routes_.empty()) {
    *error_code = first_error;
    *error = L"Could not remove all owned routes: " +
             ErrorMessage(first_error);
    return false;
  }
  prepared_.clear();
  tunnel_interface_luid_ = 0;
  *error_code = ERROR_SUCCESS;
  error->clear();
  return true;
}

bool RoutePolicy::Recover(std::wstring* error, DWORD* error_code) {
  if (!owned_routes_.empty() && !Cleanup(error, error_code)) return false;
  std::vector<OwnedRoute> stale;
  const DWORD result = journal_->Load(&stale);
  if (result != ERROR_SUCCESS) {
    *error_code = result;
    *error = L"Could not read the route recovery journal: " +
             ErrorMessage(result);
    return false;
  }
  owned_routes_ = std::move(stale);
  if (!Cleanup(error, error_code)) {
    *error = L"Could not recover stale route ownership: " + *error;
    return false;
  }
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
