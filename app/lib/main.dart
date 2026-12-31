import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/app/app.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/repositories/history_store.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final settingsStore = SettingsStore();
  await settingsStore.init();

  final profileRepo = ProfileRepository();
  await profileRepo.init();

  final splitStore = SplitTunnelStore();
  await splitStore.init();

  final historyStore = HistoryStore();
  await historyStore.init();

  final vpnBridge = NativeVpnBridge();
  final connection = ConnectionController(
    bridge: vpnBridge,
    profiles: profileRepo,
    split: splitStore,
    settings: settingsStore,
    history: historyStore,
  );

  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!settingsStore.network.autoConnectOnLaunch) return;
    final profile = profileRepo.defaultProfile;
    if (profile != null) connection.connect(profile);
  });

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settingsStore),
        ChangeNotifierProvider.value(value: profileRepo),
        ChangeNotifierProvider.value(value: splitStore),
        ChangeNotifierProvider.value(value: historyStore),
        Provider.value(value: vpnBridge),
        ChangeNotifierProvider.value(value: connection),
      ],
      child: const EsmairoVApp(),
    ),
  );
}
