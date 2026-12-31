import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:esmairo_v/app/localization.dart';
import 'package:esmairo_v/core/engine/protocol_capability.dart';
import 'package:esmairo_v/core/engine/vpn_engine.dart';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/network_settings.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/repositories/history_store.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/data/storage/secure_storage.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';
import 'package:esmairo_v/features/connections/connections_page.dart';
import 'package:esmairo_v/features/dashboard/dashboard_page.dart';

class _MemorySecureStorage extends SecureStorage {
  final values = <String, String>{};

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }

  @override
  Future<void> deleteAll() async => values.clear();
}

const _settingFieldKeys = <VpnType, String>{
  VpnType.openvpn: 'configText',
  VpnType.ikev2: 'eapIdentity',
  VpnType.l2tpIpsec: 'ipsecGateway',
  VpnType.sstp: 'certificateThumbprint',
  VpnType.softether: 'hubName',
  VpnType.v2ray: 'transport',
  VpnType.builtIn: 'tunnelType',
};

const _settingValues = <VpnType, String>{
  VpnType.openvpn: 'openvpn-config-test',
  VpnType.ikev2: 'identity-test',
  VpnType.l2tpIpsec: 'ipsec-gateway-test',
  VpnType.sstp: 'thumbprint-test',
  VpnType.softether: 'hub-test',
  VpnType.v2ray: 'websocket',
  VpnType.builtIn: 'ikev2',
};

Widget _editorHost(ProfileRepository repo, {VpnProfile? profile}) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizationsDelegate(),
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('en'), Locale('fa'), Locale('ar')],
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          key: const ValueKey('open-editor'),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => ProfileEditorDialog(
              repo: repo,
              profile: profile,
            ),
          ),
          child: const Text('Open editor'),
        ),
      ),
    ),
  );
}

void _useLargeView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _openEditor(
  WidgetTester tester,
  ProfileRepository repo, {
  VpnProfile? profile,
  TargetPlatform platform = TargetPlatform.android,
}) async {
  debugDefaultTargetPlatformOverride = platform;
  await tester.pumpWidget(_editorHost(repo, profile: profile));
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('open-editor')));
  await tester.pumpAndSettle();
  expect(find.byType(ProfileEditorDialog), findsOneWidget);
}

Future<void> _closeEditor(WidgetTester tester) async {
  await tester.tap(find.text('Cancel').last);
  await tester.pumpAndSettle();
  expect(find.byType(ProfileEditorDialog), findsNothing);
}

Future<void> _selectProtocol(WidgetTester tester, VpnType type) async {
  final selector = find.byKey(const ValueKey('protocol-selector'));
  await tester.ensureVisible(selector);
  final button = find.descendant(
    of: selector,
    matching: find.byType(DropdownButton<VpnType>),
  );
  await tester.tap(button);
  await tester.pumpAndSettle();
  if (find.byType(DropdownMenuItem<VpnType>).evaluate().isEmpty) {
    throw StateError('Protocol dropdown did not open for ${type.protocolId}');
  }
  var option = find.byKey(ValueKey('protocol-option-${type.protocolId}'));
  if (option.evaluate().isEmpty) {
    option = find.text(type.displayName);
  }
  if (option.evaluate().isEmpty) {
    throw StateError('Missing selectable ${type.protocolId}');
  }
  await tester.ensureVisible(option.last);
  // The selected item and the overlay item can share a key. The last one is the
  // menu item in the overlay, which is the actual user interaction under test.
  await tester.tap(option.last);
  await tester.pumpAndSettle();
  expect(
    find.byKey(ValueKey('protocol-form-${type.protocolId}')),
    findsOneWidget,
  );
  final dropdown = tester.widget<DropdownButtonFormField<VpnType>>(
    find.byKey(const ValueKey('protocol-selector')),
  );
  expect(dropdown.initialValue, type);
}

Future<void> _enterText(WidgetTester tester, Key key, String value) async {
  final field = find.byKey(key);
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
}

Future<void> _saveProfile(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('save-profile')));
  await tester.pumpAndSettle();
  final remainingText = tester
      .widgetList<AppText>(find.byType(AppText))
      .map((widget) => widget.data)
      .join(' | ');
  if (find.byType(ProfileEditorDialog).evaluate().isNotEmpty) {
    throw StateError('Editor remained open. Form text: $remainingText');
  }
}

Future<ProfileRepository> _makeRepository(_MemorySecureStorage secure) async {
  final repo = ProfileRepository(secure: secure);
  await repo.init();
  return repo;
}

class _FakeNativeBridge extends NativeVpnBridge {
  final states = StreamController<ConnectionStateData>.broadcast();
  final stats = StreamController<TransferStats>.broadcast();
  int connectCalls = 0;

  @override
  String get platform => defaultTargetPlatform == TargetPlatform.windows
      ? 'windows'
      : 'android';

  @override
  Stream<ConnectionStateData> get stateStream => states.stream;

  @override
  Stream<TransferStats> get statsStream => stats.stream;

  @override
  Future<void> connect({
    required VpnProfile profile,
    required List<SplitRule> rules,
    required TunnelMode mode,
    required NetworkSettings settings,
    Map<String, String> secrets = const {},
  }) async {
    connectCalls++;
  }

  @override
  Future<void> disconnect() async {}

  @override
  void dispose() {
    states.close();
    stats.close();
    super.dispose();
  }
}

Future<ConnectionController> _pumpConnectionsPage(
  WidgetTester tester,
  ProfileRepository repo, {
  Widget? home,
}) async {
  final settings = SettingsStore();
  await settings.init();
  final split = SplitTunnelStore();
  await split.init();
  final history = HistoryStore();
  await history.init();
  final bridge = _FakeNativeBridge();
  final controller = ConnectionController(
    bridge: bridge,
    profiles: repo,
    split: split,
    settings: settings,
    history: history,
  );
  addTearDown(() {
    controller.dispose();
    bridge.dispose();
  });
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: repo),
        ChangeNotifierProvider.value(value: split),
        ChangeNotifierProvider.value(value: history),
        Provider.value(value: bridge),
        ChangeNotifierProvider.value(value: controller),
      ],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizationsDelegate(),
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('fa'), Locale('ar')],
        home: home ?? const ConnectionsPage(),
      ),
    ),
  );
  await tester.pump();
  return controller;
}

Future<void> _openPageMenuAction(WidgetTester tester, String action) async {
  await tester.tap(find.byKey(const ValueKey('connection-actions')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(action).last);
  await tester.pumpAndSettle();
}

Future<void> _fillRequiredFields(WidgetTester tester, VpnType type) async {
  if (type != VpnType.wireguard) {
    final fieldKey = _settingFieldKeys[type]!;
    await _enterText(
      tester,
      ValueKey('setting-${type.protocolId}-$fieldKey'),
      _settingValues[type]!,
    );
    return;
  }
  const values = <String, String>{
    'privateKey': 'private-test-key',
    'publicKey': 'public-test-key',
    'address': '10.0.0.2/24',
    'endpoint': 'vpn.example.com:51820',
    'allowedIPs': '0.0.0.0/0, ::/0',
  };
  for (final entry in values.entries) {
    await _enterText(
      tester,
      ValueKey('setting-wireguard-${entry.key}'),
      entry.value,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    debugDefaultTargetPlatformOverride = null;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  for (final type in VpnType.values) {
    testWidgets('${type.protocolId} can be selected, saved and reopened', (tester) async {
      _useLargeView(tester);
      final secure = _MemorySecureStorage();
      final repo = await _makeRepository(secure);
      final name = 'Profile ${type.name}';

      await _openEditor(tester, repo);
      await _enterText(tester, const ValueKey('profile-name'), name);
      await _enterText(
        tester,
        const ValueKey('profile-server'),
        'vpn.example.com',
      );
      await _selectProtocol(tester, type);
      await _fillRequiredFields(tester, type);
      await _saveProfile(tester);

      final saved = repo.profiles.singleWhere((profile) => profile.name == name);
      expect(saved.vpnType, type);
      if (type == VpnType.wireguard) {
        expect(saved.wireguard, isNotNull);
      } else {
        expect(saved.wireguard, isNull);
      }

      // Recreate the repository to prove that this is persisted state, not just
      // an in-memory widget value.
      final restoredRepo = await _makeRepository(secure);
      final restored = restoredRepo.profiles.singleWhere(
        (profile) => profile.id == saved.id,
      );
      expect(restored.vpnType, type);
      if (type != VpnType.wireguard) {
        final fieldKey = _settingFieldKeys[type]!;
        expect(
          restored.effectiveProtocolSettings[fieldKey],
          _settingValues[type],
        );
      }

      await _openEditor(tester, restoredRepo, profile: restored);
      expect(
        find.byKey(ValueKey('protocol-form-${type.protocolId}')),
        findsOneWidget,
      );
      if (type != VpnType.wireguard) {
        final fieldKey = _settingFieldKeys[type]!;
        final field = tester.widget<TextField>(
          find.byKey(ValueKey('setting-${type.protocolId}-$fieldKey')),
        );
        expect(field.controller!.text, _settingValues[type]);
      }
      await _closeEditor(tester);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('switching protocols keeps the selection and each form value', (tester) async {
    _useLargeView(tester);
    final repo = await _makeRepository(_MemorySecureStorage());
    await _openEditor(tester, repo);

    await _selectProtocol(tester, VpnType.openvpn);
    await _enterText(
      tester,
      const ValueKey('setting-openvpn-configText'),
      'keep-openvpn-value',
    );
    await _selectProtocol(tester, VpnType.ikev2);
    await _enterText(
      tester,
      const ValueKey('setting-ikev2-eapIdentity'),
      'keep-ikev2-value',
    );
    await _selectProtocol(tester, VpnType.openvpn);
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('setting-openvpn-configText')),
          )
          .controller!
          .text,
      'keep-openvpn-value',
    );

    await _selectProtocol(tester, VpnType.v2ray);
    expect(find.byKey(const ValueKey('protocol-form-v2ray')), findsOneWidget);
    await _selectProtocol(tester, VpnType.wireguard);
    expect(
      find.byKey(const ValueKey('protocol-form-wireguard')),
      findsOneWidget,
    );
    await _selectProtocol(tester, VpnType.softether);
    expect(
      find.byKey(const ValueKey('protocol-form-softether')),
      findsOneWidget,
    );
    await _closeEditor(tester);
    expect(repo.profiles, isEmpty);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('connections page creates, edits, reopens and deletes a protocol profile', (tester) async {
    _useLargeView(tester);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final repo = await _makeRepository(_MemorySecureStorage());
    await _pumpConnectionsPage(tester, repo);

    await tester.tap(find.byKey(const ValueKey('new-connection')));
    await tester.pumpAndSettle();
    await _enterText(tester, const ValueKey('profile-name'), 'CRUD profile');
    await _enterText(
      tester,
      const ValueKey('profile-server'),
      'vpn.example.com',
    );
    await _selectProtocol(tester, VpnType.l2tpIpsec);
    await _enterText(
      tester,
      const ValueKey('setting-l2tp-ipsec-ipsecGateway'),
      'gateway-one',
    );
    await _saveProfile(tester);
    final created = repo.profiles.single;
    expect(created.vpnType, VpnType.l2tpIpsec);

    await _openPageMenuAction(tester, 'Edit');
    expect(
      tester.widget<DropdownButtonFormField<VpnType>>(
        find.byKey(const ValueKey('protocol-selector')),
      ).initialValue,
      VpnType.l2tpIpsec,
    );
    await _selectProtocol(tester, VpnType.softether);
    await _enterText(
      tester,
      const ValueKey('setting-softether-hubName'),
      'hub-two',
    );
    await _saveProfile(tester);
    final edited = repo.profiles.single;
    expect(edited.id, created.id);
    expect(edited.vpnType, VpnType.softether);
    expect(edited.effectiveProtocolSettings['hubName'], 'hub-two');

    await _openPageMenuAction(tester, 'Edit');
    expect(
      find.byKey(const ValueKey('protocol-form-softether')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('setting-softether-hubName')),
          )
          .controller!
          .text,
      'hub-two',
    );
    await _closeEditor(tester);

    await _openPageMenuAction(tester, 'Delete');
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(repo.profiles, isEmpty);
    expect(find.text('No connections. Tap + to create one.'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('dashboard keeps unsupported configuration but disables Connect', (tester) async {
    _useLargeView(tester);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final repo = await _makeRepository(_MemorySecureStorage());
    final profile = VpnProfile.create(
      provider: VpnProvider.openvpn,
      name: 'Saved OpenVPN configuration',
      server: 'vpn.example.com',
      vpnType: VpnType.openvpn,
      protocolSettings: const {'configText': 'saved-config'},
    );
    await repo.addOrUpdate(profile);
    final controller = await _pumpConnectionsPage(
      tester,
      repo,
      home: const DashboardPage(),
    );
    final bridge = controller.bridge as _FakeNativeBridge;
    final connectButton = find.byWidgetPredicate(
      (widget) => widget is ElevatedButton,
    );
    expect(connectButton, findsOneWidget);
    expect(tester.widget<ElevatedButton>(connectButton).onPressed, isNull);

    // A real tap on the disabled dashboard action must not manufacture a
    // native attempt, Connected state, or History row.
    await tester.tap(connectButton);
    // Dashboard's disconnected status ring has an indeterminate animation;
    // settle would never finish, so advance one frame instead.
    await tester.pump();
    expect(bridge.connectCalls, 0);
    expect(controller.history!.entries, isEmpty);
    expect(controller.state.status, isNot(ConnectionStatus.connected));
    expect(repo.profiles.single.vpnType, VpnType.openvpn);
    expect(
      repo.profiles.single.effectiveProtocolSettings['configText'],
      'saved-config',
    );
    debugDefaultTargetPlatformOverride = null;
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets('${platform.name} keeps configuration independent of engine support', (tester) async {
      _useLargeView(tester);
      final repo = await _makeRepository(_MemorySecureStorage());
      await _openEditor(tester, repo, platform: platform);
      await _selectProtocol(tester, VpnType.openvpn);

      // _selectProtocol above taps the OpenVPN menu item successfully; a
      // disabled DropdownMenuItem cannot perform that interaction.
      final vpnPlatform = platform == TargetPlatform.android
          ? VpnPlatform.android
          : VpnPlatform.windows;
      expect(VpnEngineRegistry.isImplementedOn(VpnType.openvpn, vpnPlatform), isFalse);
      expect(VpnEngineRegistry.isImplementedOn(VpnType.wireguard, vpnPlatform), isTrue);
      final capability = VpnProtocolCapabilities.find('openvpn', vpnPlatform)!;
      expect(
        capability.blocker,
        contains(platform == TargetPlatform.android ? 'Android' : 'Windows'),
      );

      await _enterText(tester, const ValueKey('profile-name'), 'OpenVPN ${platform.name}');
      await _enterText(
        tester,
        const ValueKey('profile-server'),
        'vpn.example.com',
      );
      await _enterText(
        tester,
        const ValueKey('setting-openvpn-configText'),
        'config-test',
      );
      await _saveProfile(tester);
      expect(repo.profiles.single.vpnType, VpnType.openvpn);
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
