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
    // Dart's sort is not stable. Keep the input position as a tie-breaker so
    // equal-priority rules have exactly the same first-match behavior as the
    // Android and Windows native planners.
    final effective = rules.asMap().entries.where((e) => e.value.enabled).toList()
      ..sort((a, b) {
        final byPriority = b.value.priority.compareTo(a.value.priority);
        return byPriority != 0 ? byPriority : a.key.compareTo(b.key);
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
    var r = rule.toLowerCase().trim();
    final d = domain.toLowerCase().trim().replaceFirst(RegExp(r'\.$'), '');
    if (r.isEmpty || d.isEmpty) return false;
    if (r.startsWith('*.')) r = r.substring(2);
    r = r.replaceFirst(RegExp(r'\.$'), '');
    if (r.isEmpty || r.contains(RegExp(r'[\s/]'))) return false;
    return d == r || d.endsWith('.$r');
  }

  // ---- IP helpers (IPv4 + IPv6 + CIDR + range) ----

  static List<int>? _parseIp(String s) {
    final trimmed = s.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.contains(':')) return _parseV6(trimmed);
    return _parseV4(trimmed);
  }

  static List<int>? _parseV4(String s) {
    final parts = s.trim().split('.');
    if (parts.length != 4) return null;
    final out = <int>[];
    for (final p in parts) {
      if (!RegExp(r'^[0-9]{1,3}$').hasMatch(p)) return null;
      final v = int.tryParse(p);
      if (v == null || v > 255) return null;
      out.add(v);
    }
    return out;
  }

  static List<int>? _parseV6(String s) {
    var value = s.trim();
    if (value.isEmpty || value.contains('%')) return null;

    // Convert an embedded IPv4 tail into its two hexadecimal groups before
    // parsing. This handles ::ffff:192.0.2.1 and ::192.0.2.1 without the
    // byte-count errors of the previous parser.
    if (value.contains('.')) {
      final lastColon = value.lastIndexOf(':');
      if (lastColon < 0) return null;
      final v4 = _parseV4(value.substring(lastColon + 1));
      if (v4 == null) return null;
      final high = ((v4[0] << 8) | v4[1]).toRadixString(16);
      final low = ((v4[2] << 8) | v4[3]).toRadixString(16);
      value = '${value.substring(0, lastColon)}:$high:$low';
    }

    if (value.split('::').length > 2) return null;
    final hasCompression = value.contains('::');
    final sides = value.split('::');
    final left = sides[0].isEmpty ? <String>[] : sides[0].split(':');
    final right = sides.length == 2 && sides[1].isNotEmpty
        ? sides[1].split(':')
        : <String>[];
    if (left.any((p) => p.isEmpty) || right.any((p) => p.isEmpty)) return null;
    final missing = hasCompression ? 8 - (left.length + right.length) : 0;
    if (missing < (hasCompression ? 1 : 0)) return null;
    final parts = <String>[
      ...left,
      if (hasCompression) for (var i = 0; i < missing; i++) '0',
      ...right,
    ];
    if (parts.length != 8) return null;

    final bytes = <int>[];
    for (final p in parts) {
      if (!RegExp(r'^[0-9A-Fa-f]{1,4}$').hasMatch(p)) return null;
      final v = int.parse(p, radix: 16);
      bytes.add(v >> 8);
      bytes.add(v & 0xFF);
    }
    return bytes.length == 16 ? bytes : null;
  }

  static bool _cidrContains(String cidr, List<int> ip) {
    final slash = cidr.indexOf('/');
    if (slash == -1) {
      final net = _parseIp(cidr);
      return net != null && _listEqual(net, ip);
    }
    if (slash != cidr.lastIndexOf('/')) return false;
    final netStr = cidr.substring(0, slash);
    final prefixText = cidr.substring(slash + 1);
    if (!RegExp(r'^[0-9]+$').hasMatch(prefixText)) return false;
    final prefix = int.tryParse(prefixText);
    final net = _parseIp(netStr);
    if (net == null || prefix == null || net.length != ip.length ||
        prefix < 0 || prefix > net.length * 8) {
      return false;
    }
    return _prefixEqual(net, ip, prefix);
  }

  static bool _rangeContains(String range, List<int> ip) {
    final dash = range.indexOf('-');
    if (dash <= 0 || dash != range.lastIndexOf('-')) return false;
    final start = _parseIp(range.substring(0, dash));
    final end = _parseIp(range.substring(dash + 1));
    if (start == null || end == null || start.length != ip.length ||
        end.length != ip.length || _cmpBytes(start, end) > 0) {
      return false;
    }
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
