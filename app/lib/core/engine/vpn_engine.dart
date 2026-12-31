import 'package:esmairo_v/core/engine/protocol_capability.dart';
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

  /// Backwards-compatible registry query for callers which only need to know
  /// whether a protocol has an implementation on a supported target. Platform
  /// specific connection decisions must use [isImplementedOn].
  static bool isImplemented(VpnType type) =>
      VpnProtocolCapabilities.isImplemented(type.protocolId, VpnPlatform.android) ||
      VpnProtocolCapabilities.isImplemented(type.protocolId, VpnPlatform.windows);

  static bool isImplementedOn(VpnType type, VpnPlatform? platform) {
    if (platform == null) return false;
    return VpnProtocolCapabilities.isImplemented(type.protocolId, platform);
  }

  static List<VpnType> available() =>
      VpnType.values.where(isImplemented).toList();

  static List<VpnType> availableOn(VpnPlatform? platform) =>
      VpnType.values.where((type) => isImplementedOn(type, platform)).toList();
}
