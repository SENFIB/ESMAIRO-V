import 'dart:io';

import 'package:esmairo_v/core/engine/openvpn_profile.dart';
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
    if (profile.vpnType == VpnType.ikev2) {
      final config = profile.ikev2;
      if (config == null) {
        issues.add(const ValidationIssue(
          'ikev2',
          'CONFIG_REQUIRED',
          'IKEv2 authentication settings are required.',
        ));
      } else if (!const {'eap-mschapv2', 'psk', 'certificate'}
          .contains(config.authType)) {
        issues.add(const ValidationIssue(
          'ikev2',
          'INVALID_AUTH_TYPE',
          'Select a supported IKEv2 authentication method.',
        ));
      }
      if (config?.authType == 'eap-mschapv2' &&
          (profile.username == null || profile.username!.trim().isEmpty)) {
        issues.add(const ValidationIssue(
          'username',
          'USERNAME_REQUIRED',
          'A username is required for IKEv2 EAP authentication.',
        ));
      }
    }
    if (profile.vpnType == VpnType.l2tpIpsec && profile.l2tp == null) {
      issues.add(const ValidationIssue(
        'l2tp',
        'CONFIG_REQUIRED',
        'L2TP/IPsec authentication settings are required.',
      ));
    }
    if (profile.vpnType == VpnType.wireguard) {
      final config = profile.wireguard;
      if (config == null ||
          config.addresses.trim().isEmpty ||
          config.publicKey.trim().isEmpty ||
          config.endpoint.trim().isEmpty ||
          config.allowedIPs.trim().isEmpty) {
        issues.add(const ValidationIssue(
          'wireguard',
          'INVALID_WIREGUARD',
          'WireGuard interface addresses, peer key, endpoint, and allowed IPs are required.',
        ));
      } else {
        if (!_validNetworkList(config.addresses) ||
            !_validNetworkList(config.allowedIPs)) {
          issues.add(const ValidationIssue(
            'wireguard',
            'INVALID_WIREGUARD_NETWORK',
            'WireGuard addresses and allowed IPs must be valid CIDR networks.',
          ));
        }
        if (config.endpoint.contains(RegExp(r'[\r\n]')) ||
            config.publicKey.contains(RegExp(r'[\r\n]'))) {
          issues.add(const ValidationIssue(
            'wireguard',
            'INVALID_WIREGUARD_VALUE',
            'WireGuard keys and endpoints cannot contain line breaks.',
          ));
        }
        if (config.dns.trim().isNotEmpty &&
            !_validAddressList(config.dns)) {
          issues.add(const ValidationIssue(
            'wireguard',
            'INVALID_WIREGUARD_DNS',
            'WireGuard DNS values must be valid IP addresses.',
          ));
        }
        if (config.persistentKeepalive < 0 ||
            config.persistentKeepalive > 65535) {
          issues.add(const ValidationIssue(
            'wireguard',
            'INVALID_KEEPALIVE',
            'WireGuard persistent keepalive must be between 0 and 65535 seconds.',
          ));
        }
      }
    }
    if (profile.vpnType == VpnType.openvpn) {
      final config = profile.openvpn;
      if (config == null) {
        issues.add(const ValidationIssue(
          'openvpn',
          'CONFIG_REQUIRED',
          'An OpenVPN configuration is required.',
        ));
      } else {
        issues.addAll(OpenVpnProfileInspector.validate(
          config.configText,
          hasPrivateKey: config.hasPrivateKey,
          hasTlsAuthKey: config.hasTlsAuthKey,
          hasTlsCryptKey: config.hasTlsCryptKey,
          hasPkcs12: config.hasPkcs12,
        ).map((issue) => ValidationIssue(
              'openvpn',
              issue.code,
              issue.message,
            )));
        if (config.authUserPass &&
            (profile.username == null || profile.username!.trim().isEmpty)) {
          issues.add(const ValidationIssue(
            'username',
            'USERNAME_REQUIRED',
            'A username is required by this OpenVPN profile.',
          ));
        }
      }
    }
    return issues;
  }

  static bool _validNetworkList(String value) {
    final items = value
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
    return items.isNotEmpty && items.every((item) {
      final parts = item.split('/');
      if (parts.length != 2) return false;
      final address = InternetAddress.tryParse(parts[0]);
      final prefix = int.tryParse(parts[1]);
      if (address == null || prefix == null) return false;
      final maximum = address.type == InternetAddressType.IPv4 ? 32 : 128;
      return prefix >= 0 && prefix <= maximum;
    });
  }

  static bool _validAddressList(String value) {
    final items = value
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
    return items.isNotEmpty &&
        items.every((item) => InternetAddress.tryParse(item) != null);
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
