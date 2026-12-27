import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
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
      appBar: AppBar(title: const Text('About & Compatibility')),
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
          const Center(child: Text('Cross-platform VPN client · v0.2.0-dev')),
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Appearance',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<ThemeMode>(
                    selected: {settings.themeMode},
                    onSelectionChanged: (selection) =>
                        settings.setThemeMode(selection.first),
                    segments: const [
                      ButtonSegment(value: ThemeMode.system, label: Text('System')),
                      ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                      ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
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
                    'Protocol registry · ${platform.name}',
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
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                '“Integrated” means source and build wiring exist; it is not a claim that a real-device connectivity test passed. See docs/PLATFORM_COMPATIBILITY.md and TEST_REPORT.md for executed evidence.',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
