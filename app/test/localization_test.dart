import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esmairo_v/app/app.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/log_entry.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/repositories/history_store.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';

Future<void> _pumpApp(
  WidgetTester tester,
  String language, {
  Size size = const Size(1280, 720),
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{'language': language});
  final settings = SettingsStore();
  await settings.init();
  final profiles = ProfileRepository();
  await profiles.init();
  final split = SplitTunnelStore();
  await split.init();
  final history = HistoryStore();
  await history.init();
  // Keep native IPC out of widget tests. An unmocked EventChannel would fail
  // before the localization assertions can run.
  final NativeVpnBridge bridge = _FakeNativeVpnBridge();
  addTearDown(() => bridge.dispose());
  final connection = ConnectionController(
    bridge: bridge,
    profiles: profiles,
    split: split,
    settings: settings,
    history: history,
  );
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: profiles),
        ChangeNotifierProvider.value(value: split),
        ChangeNotifierProvider.value(value: history),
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

void _expectDirection(WidgetTester tester, TextDirection expected) {
  final directions = tester.widgetList<Directionality>(find.byType(Directionality));
  expect(directions.any((item) => item.textDirection == expected), isTrue);
}

Future<void> _pumpFrame(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 320));
  await tester.pump();
}

const _navigationLabels = <String, List<String>>{
  'en': ['Dashboard', 'Connections', 'Split Tunnel', 'Rules', 'Network', 'History', 'Logs', 'About'],
  'fa': ['داشبورد', 'اتصالات', 'تونل تقسیم‌شده', 'قوانین', 'شبکه', 'تاریخچه', 'لاگ‌ها', 'درباره'],
  'ar': ['لوحة التحكم', 'الاتصالات', 'النفق المجزأ', 'القواعد', 'الشبكة', 'السجل', 'السجلات', 'حول'],
};

Future<void> _tapNavigationLabel(
  WidgetTester tester,
  Type navigationType,
  String label,
) async {
  await tester.tap(
    find.descendant(
      of: find.byType(navigationType),
      matching: find.text(label),
    ),
  );
  await _pumpFrame(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('connecting is an active state so the UI can cancel it', () {
    expect(ConnectionStatus.connecting.isActive, isTrue);
    expect(ConnectionStatus.connected.isActive, isTrue);
    expect(ConnectionStatus.disconnected.isActive, isFalse);
    expect(ConnectionStatus.error.canDisconnect, isTrue);
    expect(ConnectionStatus.disconnected.canDisconnect, isFalse);
  });

  test('catalog has three complete translations and consistent placeholders', () {
    expect(AppLocalizations.catalog, isNotEmpty);
    final placeholder = RegExp(r'\{([A-Za-z][A-Za-z0-9_]*)\}');
    for (final entry in AppLocalizations.catalog.entries) {
      expect(entry.value, hasLength(3), reason: entry.key);
      for (final value in entry.value) {
        expect(value.trim(), isNotEmpty, reason: entry.key);
      }
      final expected = placeholder.allMatches(entry.value.first).map((m) => m.group(1)).toList()
        ..sort();
      for (final value in entry.value.skip(1)) {
        final actual = placeholder.allMatches(value).map((m) => m.group(1)).toList()
          ..sort();
        expect(actual, expected, reason: entry.key);
      }
    }
  });

  test('English, Persian and Arabic translate labels and templates', () {
    final english = AppLocalizations(const Locale('en'));
    final persian = AppLocalizations(const Locale('fa'));
    final arabic = AppLocalizations(const Locale('ar'));
    expect(english.translate('dashboard'), 'Dashboard');
    expect(persian.translate('dashboard'), 'داشبورد');
    expect(arabic.translate('dashboard'), 'لوحة التحكم');
    expect(english.textDirection, TextDirection.ltr);
    expect(persian.textDirection, TextDirection.rtl);
    expect(arabic.textDirection, TextDirection.rtl);
    expect(
      arabic.translate('remove "{name}" permanently?', {'name': 'Alice'}),
      contains('Alice'),
    );
    expect(
      persian.translate('DNS status: ok (1.1.1.1)'),
      contains('وضعیت DNS'),
    );
    expect(
      arabic.translate('DNS status: ok (1.1.1.1)'),
      contains('حالة DNS'),
    );
    expect(
      arabic.translateError('unrecognized native SDK failure'),
      contains('unrecognized native SDK failure'),
    );
    expect(
      arabic.translateError('unrecognized native SDK failure'),
      contains('تفاصيل'),
    );
    final nativeError = persian.translateError(
      'Could not start the native VPN engine: MissingPluginException',
    );
    expect(nativeError, contains('راه‌اندازی'));
    expect(nativeError, isNot(contains('MissingPluginException')));
  });

  test('native error wrappers and dynamic details remain localizable', () {
    final persian = AppLocalizations(const Locale('fa'));
    final arabic = AppLocalizations(const Locale('ar'));
    expect(
      persian.translateError('VpnEngineException: Missing native connection request'),
      persian.translate('missing native connection request'),
    );
    final wrapped = persian.translateError(
      'route inspection failed: {error}',
      {'error': 'VpnEngineException: Missing native connection request'},
    );
    expect(wrapped, contains(persian.translate('missing native connection request')));
    expect(
      arabic.translateError('Official WireGuard engine failed to start (code 42)'),
      contains('الرمز 42'),
    );
    expect(
      arabic.translate('The builtIn engine is not implemented on this platform.'),
      contains('مدمج'),
    );
    expect(
      arabic.translate(
        'the {protocol} engine is not implemented on this platform.',
        {'protocol': 'builtIn'},
      ),
      contains('مدمج'),
    );
    expect(
      persian.translate('Connected to Alice (builtIn)'),
      contains('پیش‌فرض'),
    );
    expect(
      arabic.translateError('unrecognized native SDK failure'),
      contains('unrecognized native SDK failure'),
    );
    expect(
      persian.translateError('strongSwan: no proposal chosen'),
      contains('strongSwan: no proposal chosen'),
    );
    expect(
      persian.translateError('strongSwan: no proposal chosen'),
      contains('جزئیات'),
    );
    final masked = persian.translateError('native psk=do-not-display');
    expect(masked, isNot(contains('do-not-display')));
    expect(masked, contains('••••'));
  });

  test('language preference defaults to English and persists Arabic', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final settings = SettingsStore();
    await settings.init();
    expect(settings.language, 'en');
    await settings.setLanguage('ar');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('language'), 'ar');
    final restored = SettingsStore();
    await restored.init();
    expect(restored.language, 'ar');
    expect(restored.locale.languageCode, 'ar');
    await restored.setLanguage('not-a-language');
    expect(restored.language, 'ar');
  });

  test('log lines localize without changing canonical messages', () {
    final entry = LogEntry(
      level: LogLevel.success,
      category: LogCategory.connection,
      message: 'Connected to "Alice" (wireguard)',
      time: DateTime(2026, 1, 2, 3, 4, 5),
    );
    final persian = AppLocalizations(const Locale('fa'));
    final arabic = AppLocalizations(const Locale('ar'));
    final faLine = entry.localizedLine((value) => persian.translate(value));
    final arLine = entry.localizedLine((value) => arabic.translate(value));
    expect(faLine, contains('اتصال به'));
    expect(arLine, contains('الاتصال'));
    expect(faLine, contains('Alice'));
    expect(arLine, contains('Alice'));
    expect(entry.message, 'Connected to "Alice" (wireguard)');
  });

  testWidgets('Persian selects RTL and translates navigation', (tester) async {
    await _pumpApp(tester, 'fa');
    expect(find.text('داشبورد'), findsWidgets);
    expect(find.text('Dashboard'), findsNothing);
    _expectDirection(tester, TextDirection.rtl);
    final context = tester.element(find.byType(Scaffold).first);
    expect(Theme.of(context).textTheme.bodyMedium?.fontFamily, 'Shabnam');
  });

  testWidgets('English selects LTR and keeps English navigation', (tester) async {
    await _pumpApp(tester, 'en');
    expect(find.text('Dashboard'), findsWidgets);
    expect(find.text('داشبورد'), findsNothing);
    _expectDirection(tester, TextDirection.ltr);
  });

  testWidgets('Arabic selects RTL and the header selector switches live', (tester) async {
    await _pumpApp(tester, 'ar');
    expect(find.text('لوحة التحكم'), findsWidgets);
    expect(find.text('Dashboard'), findsNothing);
    _expectDirection(tester, TextDirection.rtl);
    expect(find.byKey(const ValueKey('language-selector')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('language-selector')));
    await _pumpFrame(tester);
    expect(find.text('الإنجليزية'), findsOneWidget);
    // Invoke the same callback as the popup item. This avoids depending on
    // overlay hit testing in the widget-test environment.
    final selector = tester.widget<PopupMenuButton<String>>(
      find.byKey(const ValueKey('language-selector')),
    );
    selector.onSelected!('en');
    await _pumpFrame(tester);
    expect(find.text('Dashboard'), findsWidgets);
    _expectDirection(tester, TextDirection.ltr);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('language'), 'en');
  });

  testWidgets('all destinations render in every language without overflow', (tester) async {
    for (final language in ['en', 'fa', 'ar']) {
      await _pumpApp(tester, language);
      expect(find.byType(NavigationRail), findsOneWidget);
      for (var index = 0; index < _navigationLabels[language]!.length; index++) {
        await _tapNavigationLabel(
          tester,
          NavigationRail,
          _navigationLabels[language]![index],
        );
        expect(tester.takeException(), isNull, reason: '$language destination $index');
        _expectDirection(
          tester,
          language == 'en' ? TextDirection.ltr : TextDirection.rtl,
        );
      }
    }
  });

  testWidgets('Android-sized navigation and More page support Arabic', (tester) async {
    await _pumpApp(tester, 'ar', size: const Size(390, 844));
    expect(find.byType(NavigationBar), findsOneWidget);
    for (var index = 0; index < 5; index++) {
      await _tapNavigationLabel(
        tester,
        NavigationBar,
        _navigationLabels['ar']![index],
      );
      expect(tester.takeException(), isNull, reason: 'Android destination $index');
      _expectDirection(tester, TextDirection.rtl);
    }
    await _tapNavigationLabel(tester, NavigationBar, 'المزيد');
    expect(find.text('السجل'), findsWidgets);
    expect(find.text('السجلات'), findsWidgets);
    expect(find.text('حول'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Shabnam font asset is bundled and readable', (tester) async {
    final data = await rootBundle.load('assets/fonts/Shabnam.ttf');
    expect(data.lengthInBytes, greaterThan(0));
  });
}
