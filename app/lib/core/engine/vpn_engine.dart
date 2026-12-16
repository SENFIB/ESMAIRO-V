import 'dart:io';

import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/network_settings.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';

/// Abstract contract for a platform VPN engine.
///
/// Concrete implementations live in the native layer (Android Kotlin / Windows C++)
/// and are reached through [NativeVpnBridge]. A protocol becomes selectable in the
/// UI only when an implementation is registered for it (brief requirement).
abstract class VpnEngine {
  /// Whether this engine can actually provide the given protocol on this platform.
  bool supports(VpnType type);

  Future<void> connect({
    required VpnProfile profile,
    required List<SplitRule> rules,
    required TunnelMode mode,
    required NetworkSettings settings,
  });

  Future<void> disconnect();

  /// Re-establish the last successful connection.
  Future<void> reconnectLast();

  Stream<ConnectionStateData> get stateStream;

  Stream<TransferStats> get statsStream;
}

/// Tracks which protocols have a real, implemented engine on the running platform.
class VpnEngineRegistry {
  VpnEngineRegistry._();

  // Windows' native RAS implementation is wired in the desktop runner; Android
  // currently exposes the bundled OpenVPN transport only.
  static bool isImplemented(VpnType type) {
    if (Platform.isAndroid) return type == VpnType.openvpn;
    if (Platform.isWindows) {
      return type == VpnType.openvpn || const {
        VpnType.windowsAutomatic,
        VpnType.windowsPptp,
        VpnType.windowsL2tp,
        VpnType.windowsSstp,
        VpnType.windowsIkev2,
      }.contains(type);
    }
    return false;
  }

  static List<VpnType> available() => VpnType.values.where(isImplemented).toList();
}
