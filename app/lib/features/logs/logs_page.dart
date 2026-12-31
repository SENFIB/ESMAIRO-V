import 'package:flutter/material.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/core/models/log_entry.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';
import 'package:esmairo_v/shared/widgets/common.dart';

class LogsPage extends StatelessWidget {
  const LogsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SettingsStore>();
    final logs = store.logs.reversed.toList();
    final localizations = AppLocalizations.of(context);

    final Color Function(LogLevel) colorOf = (l) => switch (l) {
          LogLevel.info => Colors.blueGrey,
          LogLevel.success => Colors.green,
          LogLevel.warning => Colors.orange,
          LogLevel.error => Colors.red,
        };

    return Scaffold(
      appBar: AppBar(
        title: const AppText('Logs'),
        actions: [
          const LanguageSelector(),
          IconButton(
            icon: const Icon(Icons.download_rounded),
            tooltip: localizations.translate('export'),
            onPressed: () => _export(context, store),
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep_rounded),
            tooltip: localizations.translate('clear'),
            onPressed: () => store.clearLogs(),
          ),
        ],
      ),
      body: logs.isEmpty
          ? const EmptyHint('No logs yet. Connection events will appear here.')
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: logs.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final e = logs[i];
                return ListTile(
                  leading: Icon(Icons.circle, size: 10, color: colorOf(e.level)),
                  title: AppText(
                    e.localizedLine(
                      (value) => localizations.translate(value),
                      (value) => localizations.translateError(value),
                    ),
                    translateText: false,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                );
              },
            ),
    );
  }

  void _export(BuildContext context, SettingsStore store) {
    final json = store.logs.map((e) => e.toJson()).toList();
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const AppText('Exported logs (JSON)'),
        content: SingleChildScrollView(
          child: SelectableText(json.toString(), style: const TextStyle(fontSize: 12)),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const AppText('Close'))],
      ),
    );
  }
}
