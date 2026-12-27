import 'dart:io';

import 'package:esmairo_v/core/models/split_rule.dart';

class RuleValidationException implements Exception {
  final String code;
  final String message;
  const RuleValidationException(this.code, this.message);

  @override
  String toString() => '$code: $message';
}

class RuleValidator {
  RuleValidator._();

  static void validate(SplitRule rule) {
    final target = rule.target.trim();
    if (target.isEmpty) {
      throw const RuleValidationException('EMPTY_TARGET', 'A rule target is required.');
    }
    switch (rule.type) {
      case RuleType.app:
        if (target.contains('\u0000')) {
          throw const RuleValidationException('INVALID_APP', 'Invalid application identity.');
        }
      case RuleType.domain:
        final value = target.startsWith('*.') ? target.substring(2) : target;
        if (!_isDomain(value)) {
          throw const RuleValidationException('INVALID_DOMAIN', 'Enter a valid DNS domain without a URL path.');
        }
        if (value.toLowerCase() == 'localhost' ||
            value.toLowerCase().endsWith('.local')) {
          throw const RuleValidationException(
            'LOCAL_NETWORK_CONFLICT',
            'Local hostnames cannot be overridden without a dedicated local-network policy.',
          );
        }
      case RuleType.ipRange:
        if (!_isIpTarget(target)) {
          throw const RuleValidationException('INVALID_IP_RULE', 'Enter an IPv4/IPv6 address, CIDR, or same-family range.');
        }
        if (_isSystemCritical(target)) {
          throw const RuleValidationException(
            'SYSTEM_ROUTE_CONFLICT',
            'Default, loopback, multicast, and unspecified networks cannot be overridden by a user rule.',
          );
        }
    }
  }

  static bool _isDomain(String value) {
    if (value.length > 253 || value.contains(RegExp(r'[/\s:]'))) return false;
    final label = RegExp(r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$');
    return value.split('.').every(label.hasMatch);
  }

  static bool _isIpTarget(String value) {
    if (value.contains('-')) {
      final parts = value.split('-');
      if (parts.length != 2) return false;
      final first = InternetAddress.tryParse(parts[0].trim());
      final last = InternetAddress.tryParse(parts[1].trim());
      return first != null && last != null && first.type == last.type;
    }
    final slash = value.indexOf('/');
    if (slash < 0) return InternetAddress.tryParse(value) != null;
    final address = InternetAddress.tryParse(value.substring(0, slash));
    final prefix = int.tryParse(value.substring(slash + 1));
    if (address == null || prefix == null) return false;
    final max = address.type == InternetAddressType.IPv4 ? 32 : 128;
    return prefix >= 0 && prefix <= max;
  }

  static bool _isSystemCritical(String value) {
    final normalized = value.toLowerCase().replaceAll(' ', '');
    return normalized == '0.0.0.0/0' ||
        normalized == '::/0' ||
        normalized.startsWith('127.') ||
        normalized.startsWith('224.') ||
        normalized == '::1' ||
        normalized.startsWith('ff');
  }
}
