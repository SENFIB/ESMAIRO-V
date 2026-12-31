import 'package:flutter/material.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/core/engine/vpn_engine.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';
import 'package:esmairo_v/shared/widgets/common.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();

    return Scaffold(
      appBar: AppBar(
        title: const AppText('About'),
        actions: const [LanguageSelector()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const CircleAvatar(radius: 36, child: Icon(Icons.shield_rounded, size: 36)),
          const SizedBox(height: 12),
          const Center(
            child: AppText('ESMAIRO-V', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          ),
          const Center(child: AppText('Professional VPN Client · v0.1.0')),
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppText('Appearance', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const AppText('System'),
                        selected: settings.themeMode == ThemeMode.system,
                        onSelected: (_) => settings.setThemeMode(ThemeMode.system),
                      ),
                      ChoiceChip(
                        label: const AppText('Light'),
                        selected: settings.themeMode == ThemeMode.light,
                        onSelected: (_) => settings.setThemeMode(ThemeMode.light),
                      ),
                      ChoiceChip(
                        label: const AppText('Dark'),
                        selected: settings.themeMode == ThemeMode.dark,
                        onSelected: (_) => settings.setThemeMode(ThemeMode.dark),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppText('Language', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const AppText('System'),
                        selected: settings.language == null,
                        onSelected: (_) {
                          settings.setLanguage(null);
                        },
                      ),
                      ChoiceChip(
                        label: const AppText('Persian'),
                        selected: settings.language == 'fa',
                        onSelected: (_) {
                          settings.setLanguage('fa');
                        },
                      ),
                      ChoiceChip(
                        label: const AppText('Arabic'),
                        selected: settings.language == 'ar',
                        onSelected: (_) {
                          settings.setLanguage('ar');
                        },
                      ),
                      ChoiceChip(
                        label: const AppText('English'),
                        selected: settings.language == 'en',
                        onSelected: (_) {
                          settings.setLanguage('en');
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppText('Implemented protocols (native engines)',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                  const SizedBox(height: 8),
                  ...VpnType.values.map((t) => ListTile(
                        dense: true,
                        leading: Icon(
                          VpnEngineRegistry.isImplemented(t)
                              ? Icons.check_circle_rounded
                              : Icons.cancel_rounded,
                          color: VpnEngineRegistry.isImplemented(t) ? Colors.green : Colors.grey,
                        ),
                        title: AppText(t.name.toUpperCase()),
                        subtitle: AppText(VpnEngineRegistry.isImplemented(t)
                            ? 'Available on Android and Windows (native engine)'
                            : 'Not implemented — connection is blocked'),
                      )),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: AppText(
                'Note: Native VPN transport (WireGuard / OpenVPN / IKEv2 packet path) '
                'requires the platform SDK, administrator/root privileges, a VPN server and a '
                'real device. The split-tunneling decision engine is pure Dart and fully '
                'unit-tested. See TEST_REPORT.md for the honest validation matrix.',
                style: TextStyle(fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
