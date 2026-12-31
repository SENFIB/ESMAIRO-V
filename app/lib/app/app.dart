import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/app/theme.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';
import 'package:esmairo_v/features/dashboard/dashboard_page.dart';
import 'package:esmairo_v/features/connections/connections_page.dart';
import 'package:esmairo_v/features/split_tunneling/split_tunneling_page.dart';
import 'package:esmairo_v/features/rules/rule_manager_page.dart';
import 'package:esmairo_v/features/network_settings/network_settings_page.dart';
import 'package:esmairo_v/features/logs/logs_page.dart';
import 'package:esmairo_v/features/history/history_page.dart';
import 'package:esmairo_v/features/about/about_page.dart';
import 'package:esmairo_v/shared/widgets/common.dart';

class EsmairoVApp extends StatelessWidget {
  const EsmairoVApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();

    return MaterialApp(
      title: 'ESMAIRO-V',
      debugShowCheckedModeBanner: false,
      locale: settings.locale,
      supportedLocales: const [Locale('en'), Locale('fa'), Locale('ar')],
      localizationsDelegates: [
        const AppLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        final language = Localizations.localeOf(context).languageCode;
        final isRtl = language == 'fa' || language == 'ar';
        return Directionality(
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          child: child ?? const SizedBox.shrink(),
        );
      },
      themeMode: settings.themeMode,
      theme: AppThemes.light(),
      darkTheme: AppThemes.dark(),
      home: const AppShell(),
    );
  }
}

/// Responsive shell: side panel on desktop (Windows), bottom nav on mobile (Android).
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  bool _moreOpen = false;

  final List<_NavItem> _items = const [
    _NavItem(icon: Icons.dashboard_rounded, label: 'Dashboard', page: DashboardPage()),
    _NavItem(icon: Icons.vpn_key_rounded, label: 'Connections', page: ConnectionsPage()),
    _NavItem(icon: Icons.call_split_rounded, label: 'Split Tunnel', page: SplitTunnelingPage()),
    _NavItem(icon: Icons.rule_folder_rounded, label: 'Rules', page: RuleManagerPage()),
    _NavItem(icon: Icons.settings_ethernet_rounded, label: 'Network', page: NetworkSettingsPage()),
    _NavItem(icon: Icons.history_rounded, label: 'History', page: HistoryPage()),
    _NavItem(icon: Icons.article_rounded, label: 'Logs', page: LogsPage()),
    _NavItem(icon: Icons.info_rounded, label: 'About', page: AboutPage()),
  ];

  void _selectDestination(int index) {
    setState(() {
      _index = index;
      _moreOpen = false;
    });
  }

  void _selectBottomDestination(int index) {
    if (index == 5) {
      setState(() => _moreOpen = true);
    } else {
      _selectDestination(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 720;

    if (isWide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _index,
              onDestinationSelected: _selectDestination,
              labelType: NavigationRailLabelType.all,
              destinations: _items
                  .map((e) => NavigationRailDestination(icon: Icon(e.icon), label: AppText(e.label)))
                  .toList(),
            ),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(child: _items[_index].page),
          ],
        ),
      );
    }

    // Seven destinations do not fit in a Material bottom navigation bar on a
    // phone. Keep the five primary sections there and put Logs/About (and the
    // other secondary destinations) in a real More page instead of overflowing.
    final bottomIndex = _moreOpen || _index >= 5 ? 5 : _index;
    return Scaffold(
      body: _moreOpen
          ? _MorePage(items: _items, onSelected: _selectDestination)
          : _items[_index].page,
      bottomNavigationBar: NavigationBar(
        selectedIndex: bottomIndex,
        onDestinationSelected: _selectBottomDestination,
        destinations: [
          for (var i = 0; i < 5; i++)
            NavigationDestination(
              icon: Icon(_items[i].icon),
              label: AppLocalizations.of(context).translate(_items[i].label),
            ),
          NavigationDestination(
            icon: Icon(Icons.more_horiz_rounded),
            label: AppLocalizations.of(context).translate('More'),
          ),
        ],
      ),
    );
  }
}

class _MorePage extends StatelessWidget {
  const _MorePage({required this.items, required this.onSelected});

  final List<_NavItem> items;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const AppText('More'),
        actions: const [LanguageSelector()],
      ),
      body: ListView(
        children: [
          for (var i = 5; i < items.length; i++)
            ListTile(
              leading: Icon(items[i].icon),
              title: AppText(items[i].label),
              onTap: () => onSelected(i),
            ),
        ],
      ),
    );
  }
}

class _NavItem {
  final IconData icon;
  final String label;
  final Widget page;
  const _NavItem({required this.icon, required this.label, required this.page});
}
