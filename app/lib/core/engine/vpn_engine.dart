import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/network_settings.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';

abstract class VpnEngine {
  Future<void> connect({
    required VpnProfile profile,
    required Map<String, String> credentials,
    required List<SplitRule> rules,
    required TunnelMode mode,
    required NetworkSettings settings,
  });

  Future<void> disconnect();
  Stream<ConnectionStateData> get stateStream;
  Stream<TransferStats> get statsStream;
}
