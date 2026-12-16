import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/core/engine/vpn_engine.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';
import 'package:esmairo_v/l10n/app_strings.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const _languageNames = <String, String>{
    'fa': 'فارسی',
    'en': 'English',
    'ar': 'العربية',
  };

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();
    final strings = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(strings.text('about'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: LinearGradient(colors: [scheme.primaryContainer.withOpacity(0.72), Theme.of(context).cardColor]),
                  border: Border.all(color: scheme.outlineVariant.withOpacity(0.5)),
                ),
                child: Row(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Image.asset('assets/esmairo_icon.png', width: 72, height: 72, fit: BoxFit.cover),
                  ),
                  const SizedBox(width: 18),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(strings.text('appName'), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 5),
                    Text(strings.text('productSubtitle'), style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                  ])),
                ]),
              ),
              const SizedBox(height: 18),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(strings.text('preferences'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      value: settings.localeCode,
                      decoration: InputDecoration(labelText: strings.text('language'), border: const OutlineInputBorder()),
                      items: _languageNames.entries.map((entry) => DropdownMenuItem(value: entry.key, child: Text(entry.value))).toList(),
                      onChanged: (value) { if (value != null) settings.setLocale(value); },
                    ),
                    const SizedBox(height: 14),
                    Text(strings.text('appearance'), style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(height: 8),
                    SegmentedButton<ThemeMode>(
                      selected: {settings.themeMode == ThemeMode.light ? ThemeMode.light : ThemeMode.dark},
                      onSelectionChanged: (selection) => settings.setThemeMode(selection.first),
                      segments: [
                        ButtonSegment(value: ThemeMode.light, icon: const Icon(Icons.light_mode_rounded), label: Text(strings.text('light'))),
                        ButtonSegment(value: ThemeMode.dark, icon: const Icon(Icons.dark_mode_rounded), label: Text(strings.text('dark'))),
                      ],
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(strings.text('protocolsTitle'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    ...VpnType.values.map((type) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.remove_circle_outline_rounded, color: scheme.outline),
                      title: Text(type.name.toUpperCase()),
                      subtitle: Text(strings.text(VpnEngineRegistry.isImplemented(type) ? 'engineAvailable' : 'notImplemented')),
                    )),
                  ]),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: scheme.errorContainer.withOpacity(0.5), borderRadius: BorderRadius.circular(18)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.shield_outlined, color: scheme.onErrorContainer),
                  const SizedBox(width: 12),
                  Expanded(child: Text(strings.text('safeBuildNote'), style: TextStyle(color: scheme.onErrorContainer, height: 1.45))),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
