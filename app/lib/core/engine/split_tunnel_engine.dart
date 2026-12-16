import 'package:esmairo_v/core/models/split_rule.dart';

/// Pure, deterministic Split-Tunneling decision engine.
///
/// This is the *heart* of the project and contains **no native dependencies**, so
/// it is fully unit-testable and was executed (see TEST_REPORT.md). The native
/// transport layers call into this to decide, per flow, whether traffic goes
/// through the tunnel or directly to the internet.
///
/// Resolution algorithm:
///   1. Take only enabled rules, sort by [SplitRule.priority] descending.
///   2. Walk rules; the **first matching rule wins** (predictable, documented).
///   3. If nothing matches, fall back by [TunnelMode]:
///        full   -> vpn
///        split  -> direct
///        bypass -> vpn
class SplitTunnelEngine {
  SplitTunnelEngine._();

  /// Decide the route for a single flow.
  ///
  /// Provide whichever context is available: [appId] (package name / exe path),
  /// [domain] (host), [ip] (IPv4 or IPv6 literal).
  static RouteChoice resolve(
    TunnelMode mode,
    List<SplitRule> rules, {
    String? appId,
    String? domain,
    String? ip,
  }) {
    final effective = rules.where((r) => r.enabled).toList()
      ..sort((a, b) => b.priority.compareTo(a.priority));

    for (final rule in effective) {
      if (_ruleMatches(rule, appId: appId, domain: domain, ip: ip)) {
        return rule.route;
      }
    }

    switch (mode) {
      case TunnelMode.full:
        return RouteChoice.vpn;
      case TunnelMode.split:
        return RouteChoice.direct;
      case TunnelMode.bypass:
        return RouteChoice.vpn;
    }
  }

  static bool _ruleMatches(
    SplitRule rule, {
    String? appId,
    String? domain,
    String? ip,
  }) {
    switch (rule.type) {
      case RuleType.app:
        return appId != null && _appMatches(rule.target, appId);
      case RuleType.domain:
        return domain != null && _domainMatches(rule.target, domain);
      case RuleType.ipRange:
        if (ip == null) return false;
        final parsed = _parseIp(ip);
        if (parsed == null) return false;
        if (rule.target.contains('/')) return _cidrContains(rule.target, parsed);
        if (rule.target.contains('-')) return _rangeContains(rule.target, parsed);
        final net = _parseIp(rule.target);
        return net != null && _listEqual(net, parsed);
    }
  }

  static bool _appMatches(String target, String appId) {
    final t = target.toLowerCase().trim();
    final a = appId.toLowerCase().trim();
    if (t == a) return true;
    final base = a.contains(RegExp(r'[/\\]')) ? a.split(RegExp(r'[/\\]')).last : a;
    return t == base;
  }

  static bool _domainMatches(String rule, String domain) {
    final r = rule.toLowerCase().trim();
    final d = domain.toLowerCase().trim();
    if (r == d) return true;
    if (d.endsWith('.$r')) return true;
    if (r.startsWith('*.')) {
      final base = r.substring(2);
      return d == base || d.endsWith('.$base');
    }
    return false;
  }

  // ---- IP helpers (IPv4 + IPv6 + CIDR + range) ----

  static List<int>? _parseIp(String s) {
    final trimmed = s.trim();
    if (trimmed.contains(':')) return _parseV6(trimmed);
    return _parseV4(trimmed);
  }

  static List<int>? _parseV4(String s) {
    final parts = s.split('.');
    if (parts.length != 4) return null;
    final out = <int>[];
    for (final p in parts) {
      final v = int.tryParse(p);
      if (v == null || v < 0 || v > 255) return null;
      out.add(v);
    }
    return out;
  }

  static List<int>? _parseV6(String s) {
    String str = s;
    List<int>? tailBytes;
    if (str.contains('.')) {
      final lastColon = str.lastIndexOf(':');
      final v4 = _parseV4(str.substring(lastColon + 1));
      if (v4 == null) return null;
      tailBytes = v4;
      str = str.substring(0, lastColon);
    }

    final hasDouble = str.contains('::');
    if (hasDouble && str.indexOf('::') != str.lastIndexOf('::')) return null;
    late List<String> parts;
    if (hasDouble) {
      final sides = str.split('::');
      final left = sides[0].isEmpty ? <String>[] : sides[0].split(':');
      final right = sides[1].isEmpty ? <String>[] : sides[1].split(':');
      // `::` must compress at least one group; otherwise a full uncompressed
      // address with an extra compression marker is invalid.
      final missing = 8 - (left.length + right.length);
      if (missing < 1) return null;
      parts = [...left, for (int i = 0; i < missing; i++) '0', ...right];
    } else {
      parts = str.split(':');
      if (parts.length != 8) return null;
    }
    if (parts.length != 8) return null;

    final groups = <int>[];
    for (final p in parts) {
      if (p.isEmpty) return null;
      final v = int.tryParse(p, radix: 16);
      if (v == null || v < 0 || v > 0xFFFF) return null;
      groups.add(v >> 8);
      groups.add(v & 0xFF);
    }
    if (tailBytes != null) {
      for (int i = 0; i < 4; i++) groups.removeLast();
      groups.addAll(tailBytes);
    }
    if (groups.length != 16) return null;
    return groups;
  }

  static bool _cidrContains(String cidr, List<int> ip) {
    final slash = cidr.indexOf('/');
    if (slash == -1) {
      final net = _parseIp(cidr);
      return net != null && _listEqual(net, ip);
    }
    final netStr = cidr.substring(0, slash);
    final prefix = int.tryParse(cidr.substring(slash + 1));
    final net = _parseIp(netStr);
    // Reject malformed prefixes instead of indexing beyond the address bytes.
    // IPv4 has 32 prefix bits; IPv6 has 128.
    if (net == null || prefix == null || net.length != ip.length) return false;
    if (prefix < 0 || prefix > net.length * 8) return false;
    return _prefixEqual(net, ip, prefix);
  }

  static bool _rangeContains(String range, List<int> ip) {
    final dash = range.indexOf('-');
    if (dash == -1) return false;
    final start = _parseIp(range.substring(0, dash));
    final end = _parseIp(range.substring(dash + 1));
    if (start == null || end == null ||
        start.length != ip.length || end.length != ip.length) return false;
    if (_cmpBytes(start, end) > 0) return false;
    return _cmpBytes(start, ip) <= 0 && _cmpBytes(ip, end) <= 0;
  }

  static bool _prefixEqual(List<int> a, List<int> b, int prefix) {
    for (int i = 0; i < prefix; i++) {
      final byteIndex = i ~/ 8;
      final bitIndex = 7 - (i % 8);
      final mask = 1 << bitIndex;
      final ab = (a[byteIndex] & mask) != 0;
      final bb = (b[byteIndex] & mask) != 0;
      if (ab != bb) return false;
    }
    return true;
  }

  static int _cmpBytes(List<int> a, List<int> b) {
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
    }
    return 0;
  }

  static bool _listEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
