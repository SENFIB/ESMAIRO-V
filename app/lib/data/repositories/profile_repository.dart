import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esmairo_v/core/engine/openvpn_profile.dart';
import 'package:esmairo_v/core/engine/profile_validator.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/storage/secure_storage.dart';

class ProfileRepositoryException implements Exception {
  final String code;
  final String message;
  const ProfileRepositoryException(this.code, this.message);

  @override
  String toString() => '$code: $message';
}

/// Owns profile metadata and serializes every mutation. The in-process queue
/// plus cross-process file lock makes automatic profile-name allocation
/// deterministic across concurrent UI, import, and synchronization operations.
class ProfileRepository extends ChangeNotifier {
  ProfileRepository({SecretStore? secure}) : _secure = secure ?? SecureStorage();

  static const _profilesKey = 'profiles.v2';
  static const _legacyProfilesKey = 'profiles';

  final SecretStore _secure;
  final List<VpnProfile> _profiles = [];
  Future<void> _mutationQueue = Future<void>.value();
  String? _lastConnectedId;
  String? _defaultId;

  List<VpnProfile> get profiles => List.unmodifiable(_profiles);
  List<VpnProfile> get vpnGateProfiles => List.unmodifiable(
        _profiles.where((profile) => profile.kind == ProfileKind.vpnGate),
      );
  String? get lastConnectedId => _lastConnectedId;
  VpnProfile? get defaultProfile {
    for (final profile in _profiles) {
      if (profile.id == _defaultId) return profile;
    }
    return _profiles.isEmpty ? null : _profiles.first;
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_profilesKey) ??
        prefs.getStringList(_legacyProfilesKey) ??
        const [];
    var migratedSecrets = false;
    for (final encoded in raw) {
      try {
        final json = Map<String, dynamic>.from(
          jsonDecode(encoded) as Map<dynamic, dynamic>,
        );
        final id = json['id'] as String;
        final wireguard = json['wireguard'];
        if (wireguard is Map && wireguard['privateKey'] is String) {
          final value = wireguard['privateKey'] as String;
          if (value.isNotEmpty) {
            await _secure.write(SecureStorage.privateKeyKey(id), value);
            migratedSecrets = true;
          }
        }
        final ikev2 = json['ikev2'];
        if (ikev2 is Map && ikev2['psk'] is String) {
          final value = ikev2['psk'] as String;
          if (value.isNotEmpty) {
            await _secure.write(SecureStorage.preSharedKey(id), value);
            migratedSecrets = true;
          }
        }
        _profiles.add(VpnProfile.fromJson(json));
      } catch (_) {
        // A malformed item is isolated; valid profiles still load.
      }
    }
    _lastConnectedId = prefs.getString('lastConnectedId');
    _defaultId = prefs.getString('defaultProfileId');
    if (migratedSecrets || prefs.containsKey(_legacyProfilesKey)) {
      await _persist();
      await prefs.remove(_legacyProfilesKey);
    }
    notifyListeners();
  }

  Future<T> _serialized<T>(Future<T> Function() operation) {
    final result = Completer<T>();
    _mutationQueue = _mutationQueue.catchError((_) {}).then((_) async {
      RandomAccessFile? lock;
      try {
        final lockFile = File(
          '${Directory.systemTemp.path}${Platform.pathSeparator}esmairo-v-profiles.lock',
        );
        lock = await lockFile.open(mode: FileMode.append);
        await lock.lock(FileLock.exclusive);
        await _reloadMetadataFromDisk();
        result.complete(await operation());
      } catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      } finally {
        if (lock != null) {
          await lock.unlock();
          await lock.close();
        }
      }
    });
    return result.future;
  }

  Future<void> _reloadMetadataFromDisk() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getStringList(_profilesKey);
    if (raw == null) return;
    final latest = <VpnProfile>[];
    for (final encoded in raw) {
      try {
        latest.add(VpnProfile.fromJson(
          Map<String, dynamic>.from(jsonDecode(encoded) as Map),
        ));
      } catch (_) {
        // Preserve other valid profiles if one external write is malformed.
      }
    }
    _profiles
      ..clear()
      ..addAll(latest);
    _lastConnectedId = prefs.getString('lastConnectedId');
    _defaultId = prefs.getString('defaultProfileId');
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    final profilesSaved = await prefs.setStringList(
      _profilesKey,
      _profiles.map((profile) => jsonEncode(profile.toJson())).toList(),
    );
    if (!profilesSaved) {
      throw const ProfileRepositoryException(
        'PERSISTENCE_FAILED',
        'Profile metadata could not be persisted.',
      );
    }
    final lastSaved = _lastConnectedId == null
        ? await prefs.remove('lastConnectedId')
        : await prefs.setString('lastConnectedId', _lastConnectedId!);
    final defaultSaved = _defaultId == null
        ? await prefs.remove('defaultProfileId')
        : await prefs.setString('defaultProfileId', _defaultId!);
    if (!lastSaved || !defaultSaved) {
      throw const ProfileRepositoryException(
        'PERSISTENCE_FAILED',
        'Profile selection metadata could not be persisted.',
      );
    }
  }

  Future<void> addOrUpdate(
    VpnProfile profile, {
    String? password,
    String? wgPrivateKey,
    String? preSharedKey,
  }) =>
      _serialized(() async {
        final index = _profiles.indexWhere((item) => item.id == profile.id);
        var savedProfile = index < 0 && profile.name.trim().isEmpty
            ? profile.copyWith(name: _nextAutomaticName())
            : profile;
        var effectivePassword = password;
        var openVpnSecrets = const <String, String>{};
        if (savedProfile.vpnType == VpnType.openvpn &&
            savedProfile.openvpn != null) {
          final prepared = OpenVpnProfileInspector.prepareForSecureStorage(
            savedProfile.openvpn!.configText,
          );
          final existingConfig = index >= 0 &&
                  _profiles[index].vpnType == VpnType.openvpn
              ? _profiles[index].openvpn
              : null;
          openVpnSecrets = prepared.secretBlocks;
          savedProfile = savedProfile.copyWith(
            // An ordinary auth-user-pass directive has no inline username.
            // Preserve the username entered in the profile form; only an
            // extracted inline credential may replace it.
            username: prepared.embeddedUsername ?? savedProfile.username,
            openvpn: OpenVpnConfig(
              configText: prepared.configText,
              authUserPass: prepared.authUserPass,
              hasPrivateKey: prepared.hasPrivateKey ||
                  (existingConfig?.hasPrivateKey ?? false),
              hasTlsAuthKey: prepared.hasTlsAuthKey ||
                  (existingConfig?.hasTlsAuthKey ?? false),
              hasTlsCryptKey: prepared.hasTlsCryptKey ||
                  (existingConfig?.hasTlsCryptKey ?? false),
              hasPkcs12:
                  prepared.hasPkcs12 || (existingConfig?.hasPkcs12 ?? false),
            ),
          );
          effectivePassword ??= prepared.embeddedPassword;
        }
        _validate(savedProfile);
        _ensureUniqueName(savedProfile.name, exceptId: savedProfile.id);
        final previousProfile = index >= 0 ? _profiles[index] : null;
        final previousSecrets = await _secretSnapshot(savedProfile.id);
        if (index >= 0) {
          _profiles[index] = savedProfile;
        } else {
          _profiles.add(savedProfile);
        }
        try {
          await _writeCompatibleSecrets(
            savedProfile,
            password: effectivePassword,
            wgPrivateKey: wgPrivateKey,
            preSharedKey: preSharedKey,
            openVpnSecrets: openVpnSecrets,
          );
          await _persist();
        } catch (error) {
          if (previousProfile == null) {
            _profiles.removeWhere((item) => item.id == savedProfile.id);
          } else {
            _profiles[index] = previousProfile;
          }
          await _restoreSecretSnapshot(savedProfile.id, previousSecrets);
          await _persist();
          rethrow;
        }
        notifyListeners();
      });

  /// Creates a dedicated VPN Gate profile. Empty names are allocated as the
  /// lowest unused positive "VPN n" while this repository's mutation lock is
  /// held. Custom names are preserved byte-for-byte after validation.
  Future<VpnProfile> createVpnGateProfile({
    required String requestedName,
    required String server,
    required VpnType protocol,
    required VpnGateMetadata metadata,
    OpenVpnConfig? openvpn,
  }) =>
      _serialized(() async {
        final name = requestedName.trim().isEmpty
            ? _nextAutomaticName()
            : requestedName;
        OpenVpnPreparedProfile? preparedOpenVpn;
        if (protocol == VpnType.openvpn && openvpn != null) {
          preparedOpenVpn = OpenVpnProfileInspector.prepareForSecureStorage(
            openvpn.configText,
          );
        }
        final openVpnRequiresPassword =
            preparedOpenVpn?.authUserPass ?? false;
        final usesDocumentedCredentials =
            protocol == VpnType.l2tpIpsec ||
            protocol == VpnType.softEther ||
            openVpnRequiresPassword;
        final profile = VpnProfile.create(
          kind: ProfileKind.vpnGate,
          name: name,
          server: server,
          vpnType: protocol,
          username: preparedOpenVpn?.embeddedUsername ??
              (usesDocumentedCredentials ? 'vpn' : null),
          l2tp: protocol == VpnType.l2tpIpsec
              ? const L2tpConfig(vpnGateDefaults: true)
              : null,
          openvpn: preparedOpenVpn == null
              ? null
              : OpenVpnConfig(
                  configText: preparedOpenVpn.configText,
                  authUserPass: preparedOpenVpn.authUserPass,
                  hasPrivateKey: preparedOpenVpn.hasPrivateKey,
                  hasTlsAuthKey: preparedOpenVpn.hasTlsAuthKey,
                  hasTlsCryptKey: preparedOpenVpn.hasTlsCryptKey,
                  hasPkcs12: preparedOpenVpn.hasPkcs12,
                ),
          vpnGate: metadata,
        );
        _validate(profile);
        _ensureUniqueName(profile.name);
        _profiles.add(profile);
        try {
          // VPN Gate documents username/password "vpn" for its compatible
          // L2TP/IPsec and SoftEther services. OpenVPN receives the same pair
          // only when the published configuration explicitly requests
          // auth-user-pass. WireGuard and unrelated protocols never enter this
          // branch; unsupported transports remain fail-closed at capability
          // preflight rather than being silently substituted.
          if (usesDocumentedCredentials) {
            await _secure.write(
              SecureStorage.passwordKey(profile.id),
              preparedOpenVpn?.embeddedPassword ?? 'vpn',
            );
          }
          if (protocol == VpnType.l2tpIpsec) {
            await _secure.write(SecureStorage.preSharedKey(profile.id), 'vpn');
          }
          if (preparedOpenVpn != null) {
            await _writeOpenVpnSecrets(
              profile.id,
              preparedOpenVpn.secretBlocks,
            );
          }
          await _persist();
        } catch (_) {
          _profiles.removeWhere((item) => item.id == profile.id);
          await _secure.delete(SecureStorage.passwordKey(profile.id));
          await _secure.delete(SecureStorage.preSharedKey(profile.id));
          await _deleteOpenVpnSecrets(profile.id);
          rethrow;
        }
        notifyListeners();
        return profile;
      });

  String _nextAutomaticName() {
    final used = _profiles.map((profile) => _canonicalName(profile.name)).toSet();
    var number = 1;
    while (used.contains(_canonicalName('VPN $number'))) {
      number++;
    }
    return 'VPN $number';
  }

  Future<VpnProfile> duplicate(String id) => _serialized(() async {
        final source = _require(id);
        final copy = VpnProfile.create(
          kind: source.kind,
          name: _nextAutomaticName(),
          server: source.server,
          port: source.port,
          vpnType: source.vpnType,
          username: source.username,
          wireguard: source.wireguard,
          openvpn: source.openvpn,
          ikev2: source.ikev2,
          l2tp: source.l2tp,
          vpnGate: source.vpnGate,
        );
        final secrets = await connectionSecrets(source);
        _profiles.add(copy);
        try {
          await _copySecret(
            secrets,
            'password',
            SecureStorage.passwordKey(copy.id),
          );
          await _copySecret(
            secrets,
            'wireguardPrivateKey',
            SecureStorage.privateKeyKey(copy.id),
          );
          await _copySecret(
            secrets,
            'preSharedKey',
            SecureStorage.preSharedKey(copy.id),
          );
          await _copySecret(
            secrets,
            'openvpnPrivateKey',
            SecureStorage.openVpnPrivateKey(copy.id),
          );
          await _copySecret(
            secrets,
            'openvpnTlsAuthKey',
            SecureStorage.openVpnTlsAuthKey(copy.id),
          );
          await _copySecret(
            secrets,
            'openvpnTlsCryptKey',
            SecureStorage.openVpnTlsCryptKey(copy.id),
          );
          await _copySecret(
            secrets,
            'openvpnPkcs12',
            SecureStorage.openVpnPkcs12(copy.id),
          );
          await _persist();
        } catch (_) {
          _profiles.removeWhere((item) => item.id == copy.id);
          await _secure.delete(SecureStorage.passwordKey(copy.id));
          await _secure.delete(SecureStorage.privateKeyKey(copy.id));
          await _secure.delete(SecureStorage.preSharedKey(copy.id));
          await _deleteOpenVpnSecrets(copy.id);
          rethrow;
        }
        notifyListeners();
        return copy;
      });

  Future<Map<String, String?>> _secretSnapshot(String profileId) async => {
        'password': await _secure.read(SecureStorage.passwordKey(profileId)),
        'wireguardPrivateKey':
            await _secure.read(SecureStorage.privateKeyKey(profileId)),
        'preSharedKey': await _secure.read(SecureStorage.preSharedKey(profileId)),
        'openvpnPrivateKey':
            await _secure.read(SecureStorage.openVpnPrivateKey(profileId)),
        'openvpnTlsAuthKey':
            await _secure.read(SecureStorage.openVpnTlsAuthKey(profileId)),
        'openvpnTlsCryptKey':
            await _secure.read(SecureStorage.openVpnTlsCryptKey(profileId)),
        'openvpnPkcs12':
            await _secure.read(SecureStorage.openVpnPkcs12(profileId)),
      };

  Future<void> _restoreSecretSnapshot(
    String profileId,
    Map<String, String?> snapshot,
  ) async {
    final entries = <String, String?>{
      SecureStorage.passwordKey(profileId): snapshot['password'],
      SecureStorage.privateKeyKey(profileId): snapshot['wireguardPrivateKey'],
      SecureStorage.preSharedKey(profileId): snapshot['preSharedKey'],
      SecureStorage.openVpnPrivateKey(profileId): snapshot['openvpnPrivateKey'],
      SecureStorage.openVpnTlsAuthKey(profileId): snapshot['openvpnTlsAuthKey'],
      SecureStorage.openVpnTlsCryptKey(profileId): snapshot['openvpnTlsCryptKey'],
      SecureStorage.openVpnPkcs12(profileId): snapshot['openvpnPkcs12'],
    };
    for (final entry in entries.entries) {
      if (entry.value == null) {
        await _secure.delete(entry.key);
      } else {
        await _secure.write(entry.key, entry.value!);
      }
    }
  }

  Future<void> _copySecret(
    Map<String, String> source,
    String name,
    String destination,
  ) async {
    final value = source[name];
    if (value != null) await _secure.write(destination, value);
  }

  Future<void> _writeSecret(String key, String? value) async {
    if (value != null && value.isNotEmpty) await _secure.write(key, value);
  }

  Future<void> _writeCompatibleSecrets(
    VpnProfile profile, {
    String? password,
    String? wgPrivateKey,
    String? preSharedKey,
    Map<String, String> openVpnSecrets = const {},
  }) async {
    final passwordKey = SecureStorage.passwordKey(profile.id);
    final privateKey = SecureStorage.privateKeyKey(profile.id);
    final pskKey = SecureStorage.preSharedKey(profile.id);
    if (_usesPassword(profile)) {
      await _writeSecret(passwordKey, password);
    } else {
      await _secure.delete(passwordKey);
    }
    if (profile.vpnType == VpnType.wireguard) {
      await _writeSecret(privateKey, wgPrivateKey);
    } else {
      await _secure.delete(privateKey);
    }
    if (_usesPreSharedKey(profile)) {
      await _writeSecret(pskKey, preSharedKey);
    } else {
      await _secure.delete(pskKey);
    }
    if (profile.vpnType == VpnType.openvpn) {
      await _writeOpenVpnSecrets(profile.id, openVpnSecrets);
    } else {
      await _deleteOpenVpnSecrets(profile.id);
    }
  }

  Future<void> _writeOpenVpnSecrets(
    String profileId,
    Map<String, String> values,
  ) async {
    final keys = <String, String>{
      'key': SecureStorage.openVpnPrivateKey(profileId),
      'tls-auth': SecureStorage.openVpnTlsAuthKey(profileId),
      'tls-crypt': SecureStorage.openVpnTlsCryptKey(profileId),
      'pkcs12': SecureStorage.openVpnPkcs12(profileId),
    };
    for (final entry in keys.entries) {
      await _writeSecret(entry.value, values[entry.key]);
    }
  }

  Future<void> _deleteOpenVpnSecrets(String profileId) => Future.wait([
        _secure.delete(SecureStorage.openVpnPrivateKey(profileId)),
        _secure.delete(SecureStorage.openVpnTlsAuthKey(profileId)),
        _secure.delete(SecureStorage.openVpnTlsCryptKey(profileId)),
        _secure.delete(SecureStorage.openVpnPkcs12(profileId)),
      ]);

  bool _usesPassword(VpnProfile profile) {
    if (profile.vpnType == VpnType.ikev2) {
      return profile.ikev2?.authType == 'eap-mschapv2';
    }
    if (profile.vpnType == VpnType.openvpn) {
      return profile.openvpn?.authUserPass ?? false;
    }
    return const {
      VpnType.l2tpIpsec,
      VpnType.sstp,
      VpnType.softEther,
      VpnType.pptp,
    }.contains(profile.vpnType);
  }

  bool _usesPreSharedKey(VpnProfile profile) =>
      profile.vpnType == VpnType.l2tpIpsec ||
      (profile.vpnType == VpnType.ikev2 &&
          profile.ikev2?.authType == 'psk');

  Future<void> remove(String id) => _serialized(() async {
        _profiles.removeWhere((profile) => profile.id == id);
        await Future.wait([
          _secure.delete(SecureStorage.passwordKey(id)),
          _secure.delete(SecureStorage.privateKeyKey(id)),
          _secure.delete(SecureStorage.preSharedKey(id)),
          _deleteOpenVpnSecrets(id),
        ]);
        if (_defaultId == id) _defaultId = null;
        if (_lastConnectedId == id) _lastConnectedId = null;
        await _persist();
        notifyListeners();
      });

  Future<void> setDefault(String id) => _serialized(() async {
        _require(id);
        _defaultId = id;
        for (var index = 0; index < _profiles.length; index++) {
          _profiles[index] = _profiles[index].copyWith(
            isDefault: _profiles[index].id == id,
          );
        }
        await _persist();
        notifyListeners();
      });

  Future<void> markConnected(String id) => _serialized(() async {
        final index = _profiles.indexWhere((profile) => profile.id == id);
        if (index < 0) return;
        _lastConnectedId = id;
        final profile = _profiles[index];
        if (profile.vpnGate != null) {
          _profiles[index] = profile.copyWith(
            vpnGate: profile.vpnGate!.copyWith(
              lastSuccessfulConnection: DateTime.now().toUtc(),
            ),
          );
        }
        await _persist();
        notifyListeners();
      });

  Future<Map<String, String>> connectionSecrets(VpnProfile profile) async {
    final password = _usesPassword(profile)
        ? await _secure.read(SecureStorage.passwordKey(profile.id))
        : null;
    final privateKey = profile.vpnType == VpnType.wireguard
        ? await _secure.read(SecureStorage.privateKeyKey(profile.id))
        : null;
    final preSharedKey = _usesPreSharedKey(profile)
        ? await _secure.read(SecureStorage.preSharedKey(profile.id))
        : null;
    final openVpnPrivateKey = profile.vpnType == VpnType.openvpn
        ? await _secure.read(SecureStorage.openVpnPrivateKey(profile.id))
        : null;
    final openVpnTlsAuthKey = profile.vpnType == VpnType.openvpn
        ? await _secure.read(SecureStorage.openVpnTlsAuthKey(profile.id))
        : null;
    final openVpnTlsCryptKey = profile.vpnType == VpnType.openvpn
        ? await _secure.read(SecureStorage.openVpnTlsCryptKey(profile.id))
        : null;
    final openVpnPkcs12 = profile.vpnType == VpnType.openvpn
        ? await _secure.read(SecureStorage.openVpnPkcs12(profile.id))
        : null;
    return {
      if (password != null) 'password': password,
      if (privateKey != null) 'wireguardPrivateKey': privateKey,
      if (preSharedKey != null) 'preSharedKey': preSharedKey,
      if (openVpnPrivateKey != null) 'openvpnPrivateKey': openVpnPrivateKey,
      if (openVpnTlsAuthKey != null) 'openvpnTlsAuthKey': openVpnTlsAuthKey,
      if (openVpnTlsCryptKey != null) 'openvpnTlsCryptKey': openVpnTlsCryptKey,
      if (openVpnPkcs12 != null) 'openvpnPkcs12': openVpnPkcs12,
    };
  }

  String exportJson() => jsonEncode({
        'schemaVersion': 2,
        'profiles': _profiles.map((profile) => profile.toJson()).toList(),
      });

  Future<void> importJson(String encoded) => _serialized(() async {
        final data = Map<String, dynamic>.from(
          jsonDecode(encoded) as Map<dynamic, dynamic>,
        );
        final version = (data['schemaVersion'] as num? ?? data['version'] as num? ?? 1).toInt();
        if (version > 2) {
          throw const ProfileRepositoryException(
            'UNSUPPORTED_SCHEMA',
            'This profile export was created by a newer ESMAIRO V version.',
          );
        }
        final incoming = (data['profiles'] as List<dynamic>? ?? const [])
            .map((item) => VpnProfile.fromJson(
                  Map<String, dynamic>.from(item as Map),
                ))
            .where((profile) => !_profiles.any((item) => item.id == profile.id))
            .toList();
        final reservedNames = _profiles
            .map((profile) => _canonicalName(profile.name))
            .toSet();
        for (final profile in incoming) {
          _validate(profile);
          if (!reservedNames.add(_canonicalName(profile.name))) {
            throw ProfileRepositoryException(
              'DUPLICATE_NAME',
              'A profile named "${profile.name}" already exists.',
            );
          }
        }
        _profiles.addAll(incoming);
        await _persist();
        notifyListeners();
      });

  void _validate(VpnProfile profile) {
    final issues = ProfileValidator.validate(profile);
    if (issues.isNotEmpty) {
      throw ProfileRepositoryException(
        issues.first.code,
        issues.first.message,
      );
    }
  }

  void _ensureUniqueName(String name, {String? exceptId}) {
    if (_profiles.any((profile) =>
        profile.id != exceptId &&
        _canonicalName(profile.name) == _canonicalName(name))) {
      throw ProfileRepositoryException(
        'DUPLICATE_NAME',
        'A profile named "$name" already exists.',
      );
    }
  }

  String _canonicalName(String name) => name.trim().toLowerCase();

  VpnProfile _require(String id) {
    for (final profile in _profiles) {
      if (profile.id == id) return profile;
    }
    throw const ProfileRepositoryException('NOT_FOUND', 'Profile not found.');
  }
}
