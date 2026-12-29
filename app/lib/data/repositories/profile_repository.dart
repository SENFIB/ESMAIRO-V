import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/storage/secure_storage.dart';

/// Owns saved VPN profiles. Profile metadata is persisted without key material;
/// WireGuard secrets are kept in the OS-backed secure store and referenced by
/// the profile id.
class ProfileRepository extends ChangeNotifier {
  ProfileRepository({SecureStorage? secure}) : _secure = secure ?? SecureStorage();

  final SecureStorage _secure;
  final List<VpnProfile> _profiles = [];
  String? _lastConnectedId;
  String? _defaultId;

  List<VpnProfile> get profiles => List.unmodifiable(_profiles);
  String? get lastConnectedId => _lastConnectedId;
  VpnProfile? get defaultProfile {
    for (final p in _profiles) {
      if (p.id == _defaultId) return p;
    }
    return _profiles.isEmpty ? null : _profiles.first;
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList('profiles') ?? [];
    for (final s in raw) {
      try {
        final decoded = jsonDecode(s) as Map<String, dynamic>;
        var profile = VpnProfile.fromJson(decoded);
        profile = await _restoreWireGuardSecrets(profile);
        _profiles.add(profile);
      } catch (_) {
        // Skip a corrupt entry instead of preventing the whole app from starting.
      }
    }
    _lastConnectedId = prefs.getString('lastConnectedId');
    _defaultId = prefs.getString('defaultProfileId');
    notifyListeners();
  }

  Future<VpnProfile> _restoreWireGuardSecrets(VpnProfile profile) async {
    final wg = profile.wireguard;
    if (wg == null) return profile;
    try {
      final privateKey = await _secure.read(SecureStorage.wgKeyKey(profile.id));
      final psk = await _secure.read(SecureStorage.wgPskKey(profile.id));
      if ((privateKey != null && privateKey.isNotEmpty) ||
          (psk != null && psk.isNotEmpty)) {
        return profile.copyWith(
          wireguard: wg.copyWith(
            privateKey: privateKey ?? wg.privateKey,
            presharedKey: psk ?? wg.presharedKey,
          ),
        );
      }
    } catch (_) {
      // The profile remains usable for editing; connecting will report a missing
      // secret rather than silently using plaintext preferences.
    }
    return profile;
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

  Future<void> addOrUpdate(
    VpnProfile profile, {
    String? password,
    String? wgPrivateKey,
    String? wgPsk,
  }) async {
    final wg = profile.wireguard;
    if (wg != null) {
      final privateKey = wgPrivateKey ?? wg.privateKey;
      final presharedKey = wgPsk ?? wg.presharedKey;
      if (privateKey.isNotEmpty) {
        await _secure.write(SecureStorage.wgKeyKey(profile.id), privateKey);
      }
      if (presharedKey.isNotEmpty) {
        await _secure.write(SecureStorage.wgPskKey(profile.id), presharedKey);
      }
    }
    if (password != null && password.isNotEmpty) {
      await _secure.write(SecureStorage.passwordKey(profile.id), password);
    }

    final idx = _profiles.indexWhere((p) => p.id == profile.id);
    if (idx >= 0) {
      _profiles[idx] = profile;
    } else {
      _profiles.add(profile);
    }
    await _persist();
    notifyListeners();
  }

  Future<void> remove(String id) async {
    _profiles.removeWhere((p) => p.id == id);
    await _secure.delete(SecureStorage.passwordKey(id));
    await _secure.delete(SecureStorage.wgKeyKey(id));
    await _secure.delete(SecureStorage.wgPskKey(id));
    if (_defaultId == id) _defaultId = null;
    if (_lastConnectedId == id) _lastConnectedId = null;
    await _persist();
    notifyListeners();
  }

  Future<void> setDefault(String id) async {
    final defaultIndex = _profiles.indexWhere((p) => p.id == id);
    if (defaultIndex < 0) return;
    _defaultId = id;
    for (var i = 0; i < _profiles.length; i++) {
      _profiles[i] = _profiles[i].copyWith(isDefault: i == defaultIndex);
    }
    await _persist();
    notifyListeners();
  }

  Future<void> markConnected(String id) async {
    _lastConnectedId = id;
    await _persist();
  }

  Future<String?> readPassword(String id) =>
      _secure.read(SecureStorage.passwordKey(id));

  Future<String?> readWgKey(String id) => _secure.read(SecureStorage.wgKeyKey(id));

  Future<String?> readWgPsk(String id) => _secure.read(SecureStorage.wgPskKey(id));

  /// Export metadata only. Secrets remain in the device secure store and must
  /// be entered again on another device.
  String exportJson() => jsonEncode({
        'version': 1,
        'profiles': _profiles.map((p) => p.toJson()).toList(),
      });

  Future<void> importJson(String json) async {
    final data = jsonDecode(json) as Map<String, dynamic>;
    final list = (data['profiles'] as List<dynamic>?) ?? [];
    for (final item in list) {
      final imported = VpnProfile.fromJson(item as Map<String, dynamic>);
      if (_profiles.any((p) => p.id == imported.id)) continue;
      final wg = imported.wireguard;
      if (wg != null) {
        // Imported JSON may contain secrets from an older version. Move them to
        // secure storage immediately and do not persist them as metadata.
        if (wg.privateKey.isNotEmpty) {
          await _secure.write(SecureStorage.wgKeyKey(imported.id), wg.privateKey);
        }
        if (wg.presharedKey.isNotEmpty) {
          await _secure.write(SecureStorage.wgPskKey(imported.id), wg.presharedKey);
        }
      }
      _profiles.add(await _restoreWireGuardSecrets(imported));
    }
    await _persist();
    notifyListeners();
  }
}
