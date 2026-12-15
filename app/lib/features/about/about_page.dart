import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/core/engine/vpn_engine.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();

    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Image.asset(
                'assets/esmairo_icon.png',
                width: 88,
                height: 88,
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Center(
            child: Text('ESMAIRO-V', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          ),
          const Center(child: Text('Professional VPN Client · v0.1.0')),
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Appearance', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                  const SizedBox(height: 8),
                  SegmentedButton<ThemeMode>(
                    selected: {settings.themeMode == ThemeMode.light
                        ? ThemeMode.light
                        : ThemeMode.dark},
                    onSelectionChanged: (s) => settings.setThemeMode(s.first),
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.light,
                        icon: Icon(Icons.light_mode_rounded),
                        label: Text('روشن'),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        icon: Icon(Icons.dark_mode_rounded),
                        label: Text('تیره'),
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
                  const Text('Implemented protocols (native engines)',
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
                        title: Text(t.name.toUpperCase()),
                        subtitle: Text(VpnEngineRegistry.isImplemented(t)
                            ? 'Implemented'
                            : 'Not implemented in this build — do not use for traffic'),
                      )),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'This build has no working VPN packet transport. Android connection attempts fail closed; '
                'the Windows plugin is not integrated. The pure-Dart split-rule evaluator is '
                'not a packet router, and its Dart tests have not run in this environment. '
                'Do not rely on this app to protect traffic. See TEST_REPORT.md.',
                style: TextStyle(fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
