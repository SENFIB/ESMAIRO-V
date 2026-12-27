import 'dart:io';

import 'package:esmairo_v/core/models/vpn_profile.dart';

class ValidationIssue {
  final String field;
  final String code;
  final String message;

  const ValidationIssue(this.field, this.code, this.message);
}

class ProfileValidator {
  ProfileValidator._();

  static List<ValidationIssue> validate(VpnProfile profile) {
    final issues = <ValidationIssue>[];
    if (profile.name.trim().isEmpty) {
      issues.add(const ValidationIssue('name', 'REQUIRED', 'Profile name is required.'));
    }
    if (profile.name.runes.length > 80) {
      issues.add(const ValidationIssue('name', 'TOO_LONG', 'Profile name must be 80 characters or fewer.'));
    }
    if (profile.server.trim().isEmpty || !_validHost(profile.server.trim())) {
      issues.add(const ValidationIssue('server', 'INVALID_HOST', 'Enter a valid hostname or IP address.'));
    }
    if (profile.port != null && (profile.port! < 1 || profile.port! > 65535)) {
      issues.add(const ValidationIssue('port', 'INVALID_PORT', 'Port must be between 1 and 65535.'));
    }
    if (profile.vpnType == VpnType.pptp) {
      issues.add(const ValidationIssue('vpnType', 'PPTP_DISABLED', 'PPTP is disabled because its security is obsolete.'));
    }
    if (profile.vpnType == VpnType.legacyUnknown) {
      issues.add(const ValidationIssue(
        'vpnType',
        'PROTOCOL_REQUIRED',
        'This legacy profile did not identify a protocol. Select one before saving or connecting.',
      ));
    }
    if (profile.vpnType == VpnType.wireguard) {
      final config = profile.wireguard;
      if (config == null || config.publicKey.trim().isEmpty || config.endpoint.trim().isEmpty) {
        issues.add(const ValidationIssue('wireguard', 'INVALID_WIREGUARD', 'WireGuard peer key and endpoint are required.'));
      }
    }
    if (profile.vpnType == VpnType.openvpn) {
      final text = profile.openvpn?.configText ?? '';
      if (text.trim().isEmpty) {
        issues.add(const ValidationIssue('openvpn', 'CONFIG_REQUIRED', 'An OpenVPN configuration is required.'));
      }
      final lower = text.toLowerCase();
      if (lower.contains('<key>') || lower.contains('pkcs12 ')) {
        issues.add(const ValidationIssue(
          'openvpn',
          'INLINE_PRIVATE_MATERIAL',
          'Inline client private keys are not persisted. Import credentials into secure storage.',
        ));
      }
    }
    return issues;
  }

  static bool _validHost(String value) {
    if (InternetAddress.tryParse(value) != null) return true;
    if (value.length > 253 || value.contains(RegExp(r'\s'))) return false;
    final labels = value.endsWith('.')
        ? value.substring(0, value.length - 1).split('.')
        : value.split('.');
    if (labels.isEmpty) return false;
    final label = RegExp(r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$');
    return labels.every(label.hasMatch);
  }
}
