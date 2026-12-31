import 'package:flutter/material.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/core/engine/protocol_capability.dart';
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
                  const AppText(
                    'protocol capability audit',
                    style: TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  ...VpnProtocolCapabilities.protocolIds.map((protocol) =>
                      ExpansionTile(
                        key: ValueKey('capability-$protocol'),
                        title: AppText(protocol),
                        subtitle: const AppText('native engine audit'),
                        children: [
                          for (final capability
                              in VpnProtocolCapabilities.forProtocol(protocol))
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: AppText(
                                          capability.platform.name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Pill(
                                        label: capability.statusKey,
                                        color: capability.engineImplemented
                                            ? Colors.green
                                            : Colors.grey,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  AppText(capability.backend),
                                  const SizedBox(height: 4),
                                  AppText(
                                    capability.blocker,
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                        ],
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
                'native transport status note',
                style: TextStyle(fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
