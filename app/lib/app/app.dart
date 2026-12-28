import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/app/startup.dart';
import 'package:esmairo_v/app/theme.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';
import 'package:esmairo_v/features/about/about_page.dart';
import 'package:esmairo_v/features/connections/connections_page.dart';
import 'package:esmairo_v/features/dashboard/dashboard_page.dart';
import 'package:esmairo_v/features/logs/logs_page.dart';
import 'package:esmairo_v/features/network_settings/network_settings_page.dart';
import 'package:esmairo_v/features/split_tunneling/split_tunneling_page.dart';
import 'package:esmairo_v/features/vpn_gate/vpn_gate_page.dart';

class EsmairoVApp extends StatelessWidget {
  final List<StartupIssue> startupIssues;
  final String startupDiagnosticPath;

  const EsmairoVApp({
    super.key,
    this.startupIssues = const [],
    this.startupDiagnosticPath = '',
  });

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();
    return MaterialApp(
      title: 'ESMAIRO V',
      debugShowCheckedModeBanner: false,
      themeMode: settings.themeMode,
      theme: AppThemes.light(),
      darkTheme: AppThemes.dark(),
      locale: settings.locale,
      supportedLocales: const [Locale('fa'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => Directionality(
        textDirection: settings.locale.languageCode == 'fa'
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: child ?? const SizedBox.shrink(),
      ),
      home: AppShell(
        startupIssues: startupIssues,
        startupDiagnosticPath: startupDiagnosticPath,
      ),
    );
  }
}

class AppShell extends StatefulWidget {
  final List<StartupIssue> startupIssues;
  final String startupDiagnosticPath;

  const AppShell({
    super.key,
    this.startupIssues = const [],
    this.startupDiagnosticPath = '',
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  bool _showStartupIssues = true;

  static const _items = <_NavItem>[
    _NavItem(Icons.home_rounded, 'خانه', 'Home', DashboardPage()),
    _NavItem(Icons.vpn_key_rounded, 'پروفایل‌ها', 'Profiles', ConnectionsPage()),
    _NavItem(Icons.public_rounded, 'VPN Gate', 'VPN Gate', VpnGatePage()),
    _NavItem(
      Icons.apps_rounded,
      'برنامه‌ها',
      'Applications',
      SplitTunnelingPage(initialIndex: 0, title: 'Application Routing'),
    ),
    _NavItem(
      Icons.language_rounded,
      'وب‌سایت‌ها',
      'Websites',
      SplitTunnelingPage(initialIndex: 1, title: 'Website Routing'),
    ),
    _NavItem(
      Icons.dns_rounded,
      'قوانین IP',
      'IP Rules',
      SplitTunnelingPage(initialIndex: 2, title: 'IP & CIDR Routing'),
    ),
    _NavItem(Icons.tune_rounded, 'DNS و پیشرفته', 'DNS & Advanced', NetworkSettingsPage()),
    _NavItem(Icons.article_rounded, 'گزارش اتصال', 'Logs', LogsPage()),
    _NavItem(Icons.info_rounded, 'درباره', 'About', AboutPage()),
  ];

  @override
  Widget build(BuildContext context) {
    final persian = Localizations.localeOf(context).languageCode == 'fa';
    final wide = MediaQuery.sizeOf(context).width >= 800;
    if (wide) {
      return Scaffold(
        body: Column(
          children: [
            _startupBanner(persian),
            Expanded(
              child: Row(
                children: [
                  SingleChildScrollView(
                    child: NavigationRail(
                      selectedIndex: _index,
                      onDestinationSelected: (value) =>
                          setState(() => _index = value),
                      labelType: NavigationRailLabelType.all,
                      leading: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Icon(Icons.shield_rounded, size: 32),
                      ),
                      destinations: _items
                          .map((item) => NavigationRailDestination(
                                icon: Icon(item.icon),
                                label: Text(persian ? item.fa : item.en),
                              ))
                          .toList(),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: _items[_index].page),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: Column(
        children: [
          _startupBanner(persian),
          Expanded(child: _items[_index].page),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index < 4 ? _index : 4,
        onDestinationSelected: (value) {
          if (value < 4) {
            setState(() => _index = value);
          } else {
            _showMore(context, persian);
          }
        },
        destinations: [
          ..._items.take(4).map((item) => NavigationDestination(
                icon: Icon(item.icon),
                label: persian ? item.fa : item.en,
              )),
          NavigationDestination(
            icon: const Icon(Icons.menu_rounded),
            label: persian ? 'بیشتر' : 'More',
          ),
        ],
      ),
    );
  }

  Widget _startupBanner(bool persian) {
    if (!_showStartupIssues || widget.startupIssues.isEmpty) {
      return const SizedBox.shrink();
    }
    final messages = widget.startupIssues
        .map((issue) => '• ${issue.messageFor(persian ? 'fa' : 'en')}')
        .join('\n');
    final diagnostics = widget.startupDiagnosticPath.isEmpty
        ? ''
        : '\n${persian ? 'گزارش فنی' : 'Diagnostic log'}: '
            '${widget.startupDiagnosticPath}';
    return MaterialBanner(
      leading: const Icon(Icons.warning_amber_rounded),
      content: Text('$messages$diagnostics'),
      actions: [
        TextButton(
          onPressed: () => setState(() => _showStartupIssues = false),
          child: Text(persian ? 'بستن' : 'Dismiss'),
        ),
      ],
    );
  }

  Future<void> _showMore(BuildContext context, bool persian) async {
    final selected = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (var index = 4; index < _items.length; index++)
              ListTile(
                leading: Icon(_items[index].icon),
                title: Text(persian ? _items[index].fa : _items[index].en),
                selected: _index == index,
                onTap: () => Navigator.pop(context, index),
              ),
          ],
        ),
      ),
    );
    if (selected != null) setState(() => _index = selected);
  }
}

class _NavItem {
  final IconData icon;
  final String fa;
  final String en;
  final Widget page;

  const _NavItem(this.icon, this.fa, this.en, this.page);
}
