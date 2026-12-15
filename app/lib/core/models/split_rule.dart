import 'package:uuid/uuid.dart';

/// Tunnel behaviour for the whole connection.
enum TunnelMode { full, split, bypass }

extension TunnelModeX on TunnelMode {
  String get label {
    switch (this) {
      case TunnelMode.full:
        return 'Full Tunnel';
      case TunnelMode.split:
        return 'Split Tunnel';
      case TunnelMode.bypass:
        return 'Bypass (VPN except selected)';
    }
  }
}

enum RuleType { app, domain, ipRange }

extension RuleTypeX on RuleType {
  String get label {
    switch (this) {
      case RuleType.app:
        return 'Application';
      case RuleType.domain:
        return 'Domain';
      case RuleType.ipRange:
        return 'IP / CIDR';
    }
  }
}

/// Where a matching flow should go.
enum RouteChoice { vpn, direct }

extension RouteChoiceX on RouteChoice {
  String get label => this == RouteChoice.vpn ? 'VPN' : 'Direct';
}

/// A single split-tunneling rule.
/// Higher [priority] is evaluated first; the first matching enabled rule wins.
class SplitRule {
  final String id;
  final RuleType type;
  final String target; // package/exe name | domain | CIDR/range
  final RouteChoice route; // vpn = through tunnel, direct = bypass tunnel
  final int priority;
  final bool enabled;

  const SplitRule({
    required this.id,
    required this.type,
    required this.target,
    required this.route,
    this.priority = 100,
    this.enabled = true,
  });

  SplitRule copyWith({
    RuleType? type,
    String? target,
    RouteChoice? route,
    int? priority,
    bool? enabled,
  }) =>
      SplitRule(
        id: id,
        type: type ?? this.type,
        target: target ?? this.target,
        route: route ?? this.route,
        priority: priority ?? this.priority,
        enabled: enabled ?? this.enabled,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'target': target,
        'route': route.name,
        'priority': priority,
        'enabled': enabled,
      };

  factory SplitRule.fromJson(Map<String, dynamic> j) => SplitRule(
        id: j['id'] as String,
        type: RuleType.values.firstWhere((e) => e.name == j['type']),
        target: j['target'] as String,
        route: RouteChoice.values.firstWhere((e) => e.name == j['route']),
        priority: (j['priority'] as num? ?? 100).toInt(),
        enabled: j['enabled'] as bool? ?? true,
      );

  static SplitRule create({
    required RuleType type,
    required String target,
    required RouteChoice route,
    int priority = 100,
  }) =>
      SplitRule(
        id: const Uuid().v4(),
        type: type,
        target: target,
        route: route,
        priority: priority,
      );
}
