import 'dart:io';

import 'package:esmairo_v/core/models/split_rule.dart';

/// Pure, deterministic Split-Tunneling decision engine.
///
/// This is the *heart* of the project and contains **no native dependencies**, so
/// it can be unit-tested. It is not integrated into a native packet transport.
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
    // Preserve input order for ties; List.sort is not guaranteed to be stable.
    final effective = rules.asMap().entries.where((e) => e.value.enabled).toList()
      ..sort((a, b) {
        final priority = b.value.priority.compareTo(a.value.priority);
        return priority != 0 ? priority : a.key.compareTo(b.key);
      });

    for (final entry in effective) {
      final rule = entry.value;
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
    final value = s.trim();
    // Scoped addresses do not represent portable routing rules.
    if (value.contains('%')) return null;
    return InternetAddress.tryParse(value)?.rawAddress;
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
    if (net == null || prefix == null || net.length != ip.length ||
        prefix < 0 || prefix > net.length * 8) return false;
    return _prefixEqual(net, ip, prefix);
  }

  static bool _rangeContains(String range, List<int> ip) {
    final dash = range.indexOf('-');
    if (dash == -1) return false;
    final start = _parseIp(range.substring(0, dash));
    final end = _parseIp(range.substring(dash + 1));
    if (start == null || end == null || start.length != ip.length || end.length != ip.length) return false;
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
