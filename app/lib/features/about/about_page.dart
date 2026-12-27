import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:esmairo_v/core/engine/protocol_registry.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();
    final platform = defaultTargetPlatform == TargetPlatform.windows
        ? VpnPlatform.windows
        : VpnPlatform.android;
    return Scaffold(
      appBar: AppBar(title: Text(context.t('About & Compatibility'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const CircleAvatar(
            radius: 36,
            child: Icon(Icons.shield_rounded, size: 36),
          ),
          const SizedBox(height: 12),
          const Center(
            child: Text(
              'ESMAIRO V',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
          ),
          Center(
            child: Text(
              context.t('Cross-platform VPN client · v0.2.0-dev'),
            ),
          ),
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.t('Appearance'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<ThemeMode>(
                    selected: {settings.themeMode},
                    onSelectionChanged: (selection) =>
                        settings.setThemeMode(selection.first),
                    segments: [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text(context.t('System')),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text(context.t('Light')),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text(context.t('Dark')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    selected: {settings.locale.languageCode},
                    onSelectionChanged: (selection) =>
                        settings.setLocale(Locale(selection.first)),
                    segments: const [
                      ButtonSegment(value: 'fa', label: Text('فارسی')),
                      ButtonSegment(value: 'en', label: Text('English')),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.isPersian
                        ? 'فهرست پروتکل‌ها · ${platform.name}'
                        : 'Protocol registry · ${platform.name}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  ...VpnEngineRegistry.descriptors.map((descriptor) {
                    final support = descriptor.on(platform)!;
                    final integrated = support.buildStatus ==
                        EngineBuildStatus.integrated;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        integrated
                            ? Icons.check_circle_outline_rounded
                            : Icons.remove_circle_outline_rounded,
                        color: integrated ? Colors.green : Colors.orange,
                      ),
                      title: Text(descriptor.type.label),
                      subtitle: Text(
                        '${support.backend}\n${support.minimumOs}'
                        '${support.limitation.isEmpty ? '' : ' · ${support.limitation}'}',
                      ),
                      isThreeLine: true,
                    );
                  }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(context.isPersian
                  ? '«یکپارچه‌شده» یعنی کد منبع و سیم‌بندی ساخت وجود دارد؛ این عبارت به معنی موفقیت آزمون اتصال روی دستگاه واقعی نیست. شواهد اجراشده را در docs/PLATFORM_COMPATIBILITY.md و TEST_REPORT.md ببینید.'
                  : '“Integrated” means source and build wiring exist; it is not a claim that a real-device connectivity test passed. See docs/PLATFORM_COMPATIBILITY.md and TEST_REPORT.md for executed evidence.'),
            ),
          ),
        ],
      ),
    );
  }
}
