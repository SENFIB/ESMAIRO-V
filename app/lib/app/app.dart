import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/app/theme.dart';
import 'package:esmairo_v/l10n/app_strings.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';
import 'package:esmairo_v/features/dashboard/dashboard_page.dart';
import 'package:esmairo_v/features/connections/connections_page.dart';
import 'package:esmairo_v/features/split_tunneling/split_tunneling_page.dart';
import 'package:esmairo_v/features/rules/rule_manager_page.dart';
import 'package:esmairo_v/features/network_settings/network_settings_page.dart';
import 'package:esmairo_v/features/logs/logs_page.dart';
import 'package:esmairo_v/features/about/about_page.dart';

class EsmairoVApp extends StatelessWidget {
  const EsmairoVApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();

    return MaterialApp(
      title: 'ESMAIRO-V',
      debugShowCheckedModeBanner: false,
      themeMode: settings.themeMode,
      locale: Locale(settings.localeCode),
      supportedLocales: AppStrings.supportedLocales,
      localizationsDelegates: const [
        AppStringsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppThemes.light(),
      darkTheme: AppThemes.dark(),
      builder: (context, child) {
        final isRtl = settings.localeCode == 'fa' || settings.localeCode == 'ar';
        return Directionality(
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          child: child ?? const SizedBox.shrink(),
        );
      },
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



  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 720;
    final strings = AppStrings.of(context);
    final items = <_NavItem>[
      _NavItem(icon: Icons.dashboard_rounded, label: strings.text('dashboard'), page: const DashboardPage()),
      _NavItem(icon: Icons.vpn_key_rounded, label: strings.text('connections'), page: const ConnectionsPage()),
      _NavItem(icon: Icons.call_split_rounded, label: strings.text('split'), page: const SplitTunnelingPage()),
      _NavItem(icon: Icons.rule_folder_rounded, label: strings.text('rules'), page: const RuleManagerPage()),
      _NavItem(icon: Icons.settings_ethernet_rounded, label: strings.text('network'), page: const NetworkSettingsPage()),
      _NavItem(icon: Icons.article_rounded, label: strings.text('logs'), page: const LogsPage()),
      _NavItem(icon: Icons.info_rounded, label: strings.text('about'), page: const AboutPage()),
    ];

    if (isWide) {
      return Scaffold(
        body: Row(
          textDirection: Directionality.of(context),
          children: [
            NavigationRail(
              selectedIndex: _index,
              onDestinationSelected: (i) => setState(() => _index = i),
              labelType: NavigationRailLabelType.all,
              destinations: items
                  .map((e) => NavigationRailDestination(icon: Icon(e.icon), label: Text(e.label)))
                  .toList(),
            ),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(child: items[_index].page),
          ],
        ),
      );
    }

    return Scaffold(
      body: items[_index].page,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: items
            .map((e) => NavigationDestination(icon: Icon(e.icon), label: e.label))
            .toList(),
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
