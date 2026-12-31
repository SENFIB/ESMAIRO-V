import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:esmairo_v/core/models/connection_history.dart';
import 'package:esmairo_v/data/repositories/history_store.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';
import 'package:esmairo_v/features/history/history_page.dart';

Future<HistoryStore> _pumpHistory(WidgetTester tester, {String language = 'en'}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{'language': language});
  final settings = SettingsStore();
  await settings.init();
  final history = HistoryStore();
  await history.init();
  history.recordEvent(
    profileId: 'p1',
    profileName: 'Alice',
    protocol: 'wireguard',
    platform: 'android',
    result: ConnectionHistoryResult.connected,
    startedAt: DateTime.utc(2026, 1, 1, 10),
    endedAt: DateTime.utc(2026, 1, 1, 10, 1),
  );
  history.recordEvent(
    profileId: 'p2',
    profileName: 'Bob',
    protocol: 'openvpn',
    platform: 'windows',
    result: ConnectionHistoryResult.failed,
    startedAt: DateTime.utc(2026, 1, 2, 10),
    endedAt: DateTime.utc(2026, 1, 2, 10),
    failureReason: 'handshake failed',
  );
  await history.idle;
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: history),
      ],
      child: MaterialApp(
        locale: Locale(language),
        supportedLocales: const [Locale('en'), Locale('fa'), Locale('ar')],
        localizationsDelegates: const [
          AppLocalizationsDelegate(),
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => Directionality(
          textDirection: language == 'en' ? TextDirection.ltr : TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        ),
        home: const HistoryPage(),
      ),
    ),
  );
  await tester.pump();
  return history;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('History labels and technical blockers have Persian and Arabic translations', () {
    final fa = AppLocalizations(const Locale('fa'));
    final ar = AppLocalizations(const Locale('ar'));
    expect(fa.translate('History'), 'تاریخچه');
    expect(ar.translate('History'), 'السجل');
    expect(fa.translate('failed'), 'ناموفق');
    expect(ar.translate('failed'), 'فشل');
    expect(
      fa.translate('OpenVPN is not integrated: ESMAIRO-V does not bundle OpenVPN 3 Core or a native Android tunnel adapter.'),
      contains('OpenVPN 3 Core'),
    );
    expect(
      ar.translate('OpenVPN is not integrated: ESMAIRO-V does not bundle OpenVPN 3 Core or a native Android tunnel adapter.'),
      contains('OpenVPN 3 Core'),
    );
  });

  testWidgets('History search and result filter work on a phone', (tester) async {
    await _pumpHistory(tester);
    Finder historyText(String value) => find.descendant(
          of: find.byType(ListView),
          matching: find.text(value),
        );
    expect(historyText('Alice'), findsOneWidget);
    expect(historyText('Bob'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('history-search')),
      'Alice',
    );
    await tester.pump();
    expect(historyText('Alice'), findsOneWidget);
    expect(historyText('Bob'), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('history-search')),
      '',
    );
    final filter = tester.widget<DropdownButtonFormField<String>>(
      find.byKey(const ValueKey('history-result-filter')),
    );
    filter.onChanged!('failed');
    await tester.pump();
    expect(historyText('Alice'), findsNothing);
    expect(historyText('Bob'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('clearing History requires confirmation', (tester) async {
    final history = await _pumpHistory(tester);
    await tester.tap(find.byKey(const ValueKey('history-clear')));
    await tester.pumpAndSettle();
    expect(find.text('Clear history?'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(history.entries, hasLength(2));

    await tester.tap(find.byKey(const ValueKey('history-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Clear'));
    await tester.pumpAndSettle();
    expect(history.entries, isEmpty);
    expect(find.text('No history yet. Real connection events will appear here.'), findsOneWidget);
  });

  testWidgets('Persian History uses RTL without overflow', (tester) async {
    await _pumpHistory(tester, language: 'fa');
    expect(find.text('تاریخچه'), findsWidgets);
    final directions = tester.widgetList<Directionality>(find.byType(Directionality));
    expect(directions.any((item) => item.textDirection == TextDirection.rtl), isTrue);
    expect(tester.takeException(), isNull);
  });
}
