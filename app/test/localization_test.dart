import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esmairo_v/app/app.dart';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';

Future<void> _pumpApp(WidgetTester tester, String language) async {
  SharedPreferences.setMockInitialValues(<String, Object>{'language': language});
  final settings = SettingsStore();
  await settings.init();
  final profiles = ProfileRepository();
  await profiles.init();
  final split = SplitTunnelStore();
  await split.init();
  // Keep native IPC out of this widget/localization test. In particular, an
  // unmocked EventChannel would produce MissingPluginException before any of
  // the assertions above can run.
  final NativeVpnBridge bridge = _FakeNativeVpnBridge();
  addTearDown(() => bridge.dispose());
  final connection = ConnectionController(
    bridge: bridge,
    profiles: profiles,
    split: split,
    settings: settings,
  );
  tester.view.physicalSize = const Size(1280, 720);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: profiles),
        ChangeNotifierProvider.value(value: split),
        Provider.value(value: bridge),
        ChangeNotifierProvider.value(value: connection),
      ],
      child: const EsmairoVApp(),
    ),
  );
  await tester.pump();
}

class _FakeNativeVpnBridge extends NativeVpnBridge {
  @override
  Stream<ConnectionStateData> get stateStream =>
      Stream<ConnectionStateData>.value(const ConnectionStateData());

  @override
  Stream<TransferStats> get statsStream =>
      Stream<TransferStats>.value(const TransferStats());

  @override
  Future<List<InstalledApp>> listApps() async => const <InstalledApp>[];
}

void main() {
  test('connecting is an active state so the UI can cancel it', () {
    expect(ConnectionStatus.connecting.isActive, isTrue);
    expect(ConnectionStatus.connected.isActive, isTrue);
    expect(ConnectionStatus.disconnected.isActive, isFalse);
    expect(ConnectionStatus.error.canDisconnect, isTrue);
    expect(ConnectionStatus.disconnected.canDisconnect, isFalse);
  });

  testWidgets('Persian selects RTL and translates navigation', (tester) async {
    await _pumpApp(tester, 'fa');
    expect(find.text('داشبورد'), findsWidgets);
    expect(find.text('Dashboard'), findsNothing);
    final directions = tester.widgetList<Directionality>(find.byType(Directionality));
    expect(directions.any((item) => item.textDirection == TextDirection.rtl), isTrue);
    final context = tester.element(find.byType(Scaffold).first);
    expect(Theme.of(context).textTheme.bodyMedium?.fontFamily, 'Shabnam');
  });

  testWidgets('English selects LTR and keeps English navigation', (tester) async {
    await _pumpApp(tester, 'en');
    expect(find.text('Dashboard'), findsWidgets);
    expect(find.text('داشبورد'), findsNothing);
    final directions = tester.widgetList<Directionality>(find.byType(Directionality));
    expect(directions.any((item) => item.textDirection == TextDirection.ltr), isTrue);
  });

  testWidgets('Shabnam font asset is bundled and readable', (tester) async {
    final data = await rootBundle.load('assets/fonts/Shabnam.ttf');
    expect(data.lengthInBytes, greaterThan(0));
  });
}
