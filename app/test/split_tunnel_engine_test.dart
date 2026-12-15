import 'package:flutter_test/flutter_test.dart';
import 'package:esmairo_v/core/engine/split_tunnel_engine.dart';
import 'package:esmairo_v/core/models/split_rule.dart';

void main() {
  group('SplitTunnelEngine.resolve', () {
    test('full tunnel routes everything to vpn', () {
      expect(
        SplitTunnelEngine.resolve(TunnelMode.full, [], ip: '1.2.3.4'),
        RouteChoice.vpn,
      );
    });

    test('split: allowed app -> vpn, unknown -> direct', () {
      final rules = [
        SplitRule.create(type: RuleType.app, target: 'com.netflix.app', route: RouteChoice.vpn),
      ];
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, rules, appId: 'com.netflix.app'),
        RouteChoice.vpn,
      );
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, rules, appId: 'com.other.app'),
        RouteChoice.direct,
      );
    });

    test('bypass: blocked app -> direct, others -> vpn', () {
      final rules = [
        SplitRule.create(type: RuleType.app, target: 'com.bank.app', route: RouteChoice.direct),
      ];
      expect(
        SplitTunnelEngine.resolve(TunnelMode.bypass, rules, appId: 'com.bank.app'),
        RouteChoice.direct,
      );
      expect(
        SplitTunnelEngine.resolve(TunnelMode.bypass, rules, appId: 'com.other.app'),
        RouteChoice.vpn,
      );
    });

    test('domain subdomain matching', () {
      final rules = [
        SplitRule.create(type: RuleType.domain, target: 'google.com', route: RouteChoice.vpn),
      ];
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, rules, domain: 'video.google.com'),
        RouteChoice.vpn,
      );
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, rules, domain: 'google.co.uk'),
        RouteChoice.direct,
      );
    });

    test('IPv4 CIDR containment', () {
      final rules = [
        SplitRule.create(type: RuleType.ipRange, target: '10.0.0.0/24', route: RouteChoice.vpn),
      ];
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, rules, ip: '10.0.0.5'),
        RouteChoice.vpn,
      );
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, rules, ip: '10.0.1.5'),
        RouteChoice.direct,
      );
    });

    test('IPv6 CIDR containment', () {
      final rules = [
        SplitRule.create(type: RuleType.ipRange, target: '2001:db8::/32', route: RouteChoice.vpn),
      ];
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, rules, ip: '2001:db8:abcd::1'),
        RouteChoice.vpn,
      );
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, rules, ip: '2001:db9::1'),
        RouteChoice.direct,
      );
    });

    test('IP range containment', () {
      final rules = [
        SplitRule.create(
          type: RuleType.ipRange,
          target: '10.0.0.1-10.0.0.20',
          route: RouteChoice.direct,
        ),
      ];
      expect(
        SplitTunnelEngine.resolve(TunnelMode.full, rules, ip: '10.0.0.10'),
        RouteChoice.direct,
      );
    });

    test('invalid CIDR prefixes fail closed without throwing', () {
      final rules = [
        SplitRule.create(type: RuleType.ipRange, target: '10.0.0.0/33', route: RouteChoice.vpn),
      ];
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, rules, ip: '10.0.0.5'),
        RouteChoice.direct,
      );
      final negative = [
        SplitRule.create(type: RuleType.ipRange, target: '::/-1', route: RouteChoice.vpn),
      ];
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, negative, ip: '::1'),
        RouteChoice.direct,
      );
      final oversizedV6 = [
        SplitRule.create(type: RuleType.ipRange, target: '::/129', route: RouteChoice.vpn),
      ];
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, oversizedV6, ip: '::1'),
        RouteChoice.direct,
      );
    });

    test('malformed IPv6 and reversed mixed-family ranges fail closed', () {
      final malformed = [
        SplitRule.create(type: RuleType.ipRange, target: '2001::db8::/32', route: RouteChoice.vpn),
      ];
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, malformed, ip: '2001:db8::1'),
        RouteChoice.direct,
      );
      final range = [
        SplitRule.create(type: RuleType.ipRange, target: '10.0.0.1-2001:db8::1', route: RouteChoice.vpn),
      ];
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, range, ip: '10.0.0.2'),
        RouteChoice.direct,
      );
    });

    test('higher priority rule wins on conflict', () {
      final rules = [
        SplitRule.create(
          type: RuleType.domain,
          target: 'example.com',
          route: RouteChoice.direct,
          priority: 50,
        ),
        SplitRule.create(
          type: RuleType.domain,
          target: 'example.com',
          route: RouteChoice.vpn,
          priority: 200,
        ),
      ];
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, rules, domain: 'example.com'),
        RouteChoice.vpn,
      );
    });

    test('disabled rules are ignored', () {
      final rules = [
        SplitRule.create(
          type: RuleType.app,
          target: 'com.x.app',
          route: RouteChoice.vpn,
        ).copyWith(enabled: false),
      ];
      expect(
        SplitTunnelEngine.resolve(TunnelMode.split, rules, appId: 'com.x.app'),
        RouteChoice.direct,
      );
    });
  });
}
