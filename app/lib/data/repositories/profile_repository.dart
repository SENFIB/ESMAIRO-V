import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/storage/secure_storage.dart';

/// Owns the list of saved VPN profiles and their secrets.
///
/// Profile metadata (no secrets) is persisted in SharedPreferences. Passwords and
/// WireGuard private keys live in [SecureStorage], referenced by stable keys.
class ProfileRepository extends ChangeNotifier {
  ProfileRepository({SecureStorage? secure}) : _secure = secure ?? SecureStorage();

  final SecureStorage _secure;
  final List<VpnProfile> _profiles = [];
  String? _lastConnectedId;
  String? _defaultId;

  List<VpnProfile> get profiles => List.unmodifiable(_profiles);
  String? get lastConnectedId => _lastConnectedId;
  VpnProfile? get defaultProfile =>
      _profiles.where((p) => p.id == _defaultId).firstOrNull ??
      (_profiles.isEmpty ? null : _profiles.first);

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList('profiles') ?? [];
    var needsMigration = false;
    for (final entry in raw) {
      VpnProfile profile;
      try {
        profile = VpnProfile.fromJson(jsonDecode(entry) as Map<String, dynamic>);
      } catch (_) {
        // Keep corrupt entries on disk; never overwrite them during migration.
        continue;
      }
      final legacy = _secrets(profile);
      if (legacy.isNotEmpty) {
        // Write secure storage first. On failure, leave original data untouched.
        await _secure.write(SecureStorage.protocolSecretsKey(profile.id), jsonEncode(legacy));
        needsMigration = true;
      }
      final stored = await _secure.read(SecureStorage.protocolSecretsKey(profile.id));
      if (stored != null) {
        profile = _withSecrets(profile, jsonDecode(stored) as Map<String, dynamic>);
      }
      _profiles.add(profile);
    }
    // Do not discard unparseable profiles when migrating.
    if (needsMigration && _profiles.length == raw.length) await _persist();
    _lastConnectedId = prefs.getString('lastConnectedId');
    _defaultId = prefs.getString('defaultProfileId');
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'profiles',
      _profiles.map((p) => jsonEncode(p.toJson())).toList(),
    );
    if (_lastConnectedId != null) {
      await prefs.setString('lastConnectedId', _lastConnectedId!);
    }
    if (_defaultId != null) await prefs.setString('defaultProfileId', _defaultId!);
  }

  Future<void> addOrUpdate(VpnProfile profile, {String? password, String? wgPrivateKey}) async {
    // Complete secret writes before publishing or persisting metadata.
    final secrets = _secrets(profile);
    if (wgPrivateKey != null) secrets['wireguardPrivateKey'] = wgPrivateKey;
    await _secure.write(SecureStorage.protocolSecretsKey(profile.id), jsonEncode(secrets));
    final idx = _profiles.indexWhere((p) => p.id == profile.id);
    if (idx >= 0) {
      _profiles[idx] = profile;
    } else {
      _profiles.add(profile);
    }
    if (password != null) {
      await _secure.write(SecureStorage.passwordKey(profile.id), password);
    }
    if (wgPrivateKey != null) {
      await _secure.write(SecureStorage.wgKeyKey(profile.id), wgPrivateKey);
    }
    await _persist();
    notifyListeners();
  }

  Future<void> remove(String id) async {
    _profiles.removeWhere((p) => p.id == id);
    await _secure.delete(SecureStorage.passwordKey(id));
    await _secure.delete(SecureStorage.wgKeyKey(id));
    await _secure.delete(SecureStorage.protocolSecretsKey(id));
    if (_defaultId == id) _defaultId = null;
    if (_lastConnectedId == id) _lastConnectedId = null;
    await _persist();
    notifyListeners();
  }

  Future<void> setDefault(String id) async {
    _defaultId = id;
    final idx = _profiles.indexWhere((p) => p.id == id);
    if (idx >= 0) {
      for (int i = 0; i < _profiles.length; i++) {
        _profiles[i] = _profiles[i].copyWith(isDefault: i == idx);
      }
    }
    await _persist();
    notifyListeners();
  }

  Future<void> markConnected(String id) async {
    _lastConnectedId = id;
    await _persist();
  }

  /// Reads the stored password for a profile (nullable).
  Future<String?> readPassword(String id) => _secure.read(SecureStorage.passwordKey(id));

  /// Reads the stored WireGuard private key for a profile (nullable).
  Future<String?> readWgKey(String id) => _secure.read(SecureStorage.wgKeyKey(id));

  /// Export profiles as JSON (secrets excluded;
  /// recipients must import on the same device to recover secrets, or re-enter them).
  String exportJson() => jsonEncode({
        'version': 1,
        'profiles': _profiles.map((p) => p.toJson()).toList(),
      });

  Future<void> importJson(String json, {bool keepSecrets = false}) async {
    final data = jsonDecode(json) as Map<String, dynamic>;
    final list = (data['profiles'] as List<dynamic>?) ?? [];
    for (final item in list) {
      final p = VpnProfile.fromJson(item as Map<String, dynamic>);
      if (!_profiles.any((e) => e.id == p.id)) {
        // Older exports may contain secrets; migrate before writing metadata.
        await addOrUpdate(p);
      }
    }
  }

  static Map<String, dynamic> _secrets(VpnProfile p) {
    final result = <String, dynamic>{};
    if (p.wireguard?.privateKey.isNotEmpty == true) {
      result['wireguardPrivateKey'] = p.wireguard!.privateKey;
    }
    final ovpn = p.openvpn;
    if (ovpn != null && [ovpn.configText, ovpn.caCert, ovpn.clientCert, ovpn.tlsKey].any((v) => v.isNotEmpty)) {
      result['openvpn'] = {
        'configText': ovpn.configText, 'caCert': ovpn.caCert,
        'clientCert': ovpn.clientCert, 'tlsKey': ovpn.tlsKey,
      };
    }
    if (p.ikev2?.psk.isNotEmpty == true) result['ikev2Psk'] = p.ikev2!.psk;
    return result;
  }

  static VpnProfile _withSecrets(VpnProfile p, Map<String, dynamic> secrets) {
    final wg = p.wireguard;
    final ovpn = p.openvpn;
    final ike = p.ikev2;
    final openvpnSecrets = secrets['openvpn'] as Map<String, dynamic>?;
    return p.copyWith(
      wireguard: wg == null ? null : WireGuardConfig(
        privateKey: secrets['wireguardPrivateKey'] as String? ?? '',
        addresses: wg.addresses, publicKey: wg.publicKey, endpoint: wg.endpoint, allowedIPs: wg.allowedIPs,
        dns: wg.dns, persistentKeepalive: wg.persistentKeepalive,
      ),
      openvpn: ovpn == null ? null : OpenVpnConfig(
        configText: openvpnSecrets?['configText'] as String? ?? '',
        caCert: openvpnSecrets?['caCert'] as String? ?? '',
        clientCert: openvpnSecrets?['clientCert'] as String? ?? '',
        tlsKey: openvpnSecrets?['tlsKey'] as String? ?? '',
        authUserPass: ovpn.authUserPass,
      ),
      ikev2: ike == null ? null : Ikev2Config(
        server: ike.server, authType: ike.authType, eapIdentity: ike.eapIdentity,
        psk: secrets['ikev2Psk'] as String? ?? '',
      ),
    );
  }
}
