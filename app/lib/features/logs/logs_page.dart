import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:esmairo_v/core/models/log_entry.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';
import 'package:esmairo_v/shared/widgets/common.dart';

class LogsPage extends StatelessWidget {
  const LogsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SettingsStore>();
    final logs = store.logs.reversed.toList();

    Color colorOf(LogLevel level) => switch (level) {
          LogLevel.info => Colors.blueGrey,
          LogLevel.success => Colors.green,
          LogLevel.warning => Colors.orange,
          LogLevel.error => Colors.red,
        };

    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('Logs')),
        actions: [
          IconButton(
            icon: const Icon(Icons.download_rounded),
            tooltip: context.t('Export'),
            onPressed: () => _export(context, store),
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep_rounded),
            tooltip: context.t('Clear'),
            onPressed: () => store.clearLogs(),
          ),
        ],
      ),
      body: logs.isEmpty
          ? EmptyHint(
              context.t(
                'No logs yet. Connection events will appear here.',
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: logs.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final e = logs[i];
                return ListTile(
                  leading: Icon(Icons.circle, size: 10, color: colorOf(e.level)),
                  title: Text(e.line, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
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
        title: Text(context.t('Exported logs (JSON)')),
        content: SingleChildScrollView(
          child: SelectableText(jsonEncode(json), style: const TextStyle(fontSize: 12)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.t('Close')),
          ),
        ],
      ),
    );
  }
}
