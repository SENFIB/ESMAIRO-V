import 'dart:convert';
import 'package:flutter/foundation.dart';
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
    for (final s in raw) {
      try {
        _profiles.add(VpnProfile.fromJson(jsonDecode(s) as Map<String, dynamic>));
      } catch (_) {
        // skip corrupt
      }
    }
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

  Future<void> addOrUpdate(VpnProfile profile, {String? password, String? wgPrivateKey, String? windowsPsk}) async {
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
    if (windowsPsk != null && windowsPsk.isNotEmpty) {
      await _secure.write(SecureStorage.windowsPskKey(profile.id), windowsPsk);
    }
    await _persist();
    notifyListeners();
  }

  Future<void> remove(String id) async {
    _profiles.removeWhere((p) => p.id == id);
    await _secure.delete(SecureStorage.passwordKey(id));
    await _secure.delete(SecureStorage.wgKeyKey(id));
    await _secure.delete(SecureStorage.windowsPskKey(id));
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

  Future<String?> readWindowsPsk(String id) => _secure.read(SecureStorage.windowsPskKey(id));

  /// Export all profiles as an encrypted-ish JSON string (secrets excluded;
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
      if (!_profiles.any((e) => e.id == p.id)) _profiles.add(p);
    }
    await _persist();
    notifyListeners();
  }
}
