import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:esmairo_v/core/models/connection_history.dart';
import 'package:esmairo_v/data/repositories/history_store.dart';
import 'package:esmairo_v/shared/widgets/common.dart';

/// Persistent history of real native connection attempts and sessions.
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  final TextEditingController _searchController = TextEditingController();
  ConnectionHistoryResult? _resultFilter;
  String? _protocolFilter;
  String? _platformFilter;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<HistoryStore>();
    final l10n = AppLocalizations.of(context);
    final entries = store.entries.where(_matches).toList()
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));

    return Scaffold(
      key: const ValueKey('history-page'),
      appBar: AppBar(
        title: const AppText('History'),
        actions: [
          const LanguageSelector(),
          IconButton(
            key: const ValueKey('history-clear'),
            icon: const Icon(Icons.delete_sweep_rounded),
            tooltip: l10n.translate('clear history'),
            onPressed: entries.isEmpty ? null : _confirmClear,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              key: const ValueKey('history-search'),
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: l10n.translate('search history'),
                hintText: l10n.translate('search history hint'),
                prefixIcon: const Icon(Icons.search_rounded),
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SizedBox(
                  width: 190,
                  child: DropdownButtonFormField<String>(
                    key: const ValueKey('history-result-filter'),
                    initialValue: _resultFilter?.name ?? 'all',
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: l10n.translate('result'),
                      border: const OutlineInputBorder(),
                    ),
                    items: <String>[
                      'all',
                      for (final result in ConnectionHistoryResult.values) result.name,
                    ].map((value) => DropdownMenuItem<String>(
                          value: value,
                          child: AppText(value == 'all' ? 'all results' : value),
                        )).toList(),
                    onChanged: (value) => setState(() {
                      _resultFilter = value == null || value == 'all'
                          ? null
                          : ConnectionHistoryResult.values.firstWhere(
                              (result) => result.name == value,
                            );
                    }),
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: DropdownButtonFormField<String>(
                    key: const ValueKey('history-protocol-filter'),
                    initialValue: _protocolFilter ?? 'all',
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: l10n.translate('protocol'),
                      border: const OutlineInputBorder(),
                    ),
                    items: <String>['all', 'wireguard', 'openvpn', 'ikev2', 'l2tp-ipsec', 'sstp', 'softether', 'v2ray', 'built-in']
                        .map((value) => DropdownMenuItem<String>(
                              value: value,
                              child: AppText(value == 'all' ? 'all protocols' : value),
                            ))
                        .toList(),
                    onChanged: (value) => setState(() {
                      _protocolFilter = value == 'all' ? null : value;
                    }),
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: DropdownButtonFormField<String>(
                    key: const ValueKey('history-platform-filter'),
                    initialValue: _platformFilter ?? 'all',
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: l10n.translate('platform'),
                      border: const OutlineInputBorder(),
                    ),
                    items: <String>['all', 'android', 'windows', 'unknown']
                        .map((value) => DropdownMenuItem<String>(
                              value: value,
                              child: AppText(value == 'all' ? 'all platforms' : value),
                            ))
                        .toList(),
                    onChanged: (value) => setState(() {
                      _platformFilter = value == 'all' ? null : value;
                    }),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: entries.isEmpty
                ? const EmptyHint('no history yet. real connection events will appear here.')
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    itemCount: entries.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, index) => _HistoryCard(
                      entry: entries[index],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  bool _matches(ConnectionHistoryEntry entry) {
    final l10n = AppLocalizations.of(context);
    if (_resultFilter != null && entry.result != _resultFilter) return false;
    if (_protocolFilter != null && entry.protocol != _protocolFilter) return false;
    if (_platformFilter != null && entry.platform != _platformFilter) return false;
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return true;
    final searchable = <String>[
      entry.profileName,
      entry.protocol,
      l10n.translate(entry.protocol),
      entry.platform,
      l10n.translate(entry.platform),
      entry.result.name,
      l10n.translate(entry.result.name),
      entry.failureReason ?? '',
      l10n.translate(entry.failureReason ?? ''),
      _formatDate(entry.startedAt),
      if (entry.endedAt != null) _formatDate(entry.endedAt!),
    ];
    return searchable.any((value) => value.toLowerCase().contains(query));
  }

  Future<void> _confirmClear() async {
    final store = context.read<HistoryStore>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const AppText('clear history?'),
        content: AppText(
          'this permanently removes {count} history entries.',
          args: {'count': '${store.entries.length}'},
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const AppText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const AppText('Clear'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await store.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: AppText('history cleared')),
        );
      }
    }
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.entry});

  final ConnectionHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final active = entry.endedAt == null;
    final duration = _formatDuration(entry.duration(DateTime.now()), l10n);
    final end = entry.endedAt == null
        ? l10n.translate('not ended')
        : _formatDate(entry.endedAt!);
    return Card(
      key: ValueKey('history-entry-${entry.id}'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.start,
              children: [
                AppText(
                  entry.profileName,
                  translateText: false,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Pill(
                  label: l10n.translate(entry.result.name),
                  color: _resultColor(entry.result),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                AppText(
                  'history protocol: {protocol}',
                  args: {'protocol': l10n.translate(entry.protocol)},
                ),
                AppText(
                  'history platform: {platform}',
                  args: {'platform': l10n.translate(entry.platform)},
                ),
                AppText('history start: {start}', args: {'start': _formatDate(entry.startedAt)}),
                AppText('history end: {end}', args: {'end': end}),
                AppText('history duration: {duration}', args: {'duration': duration}),
              ],
            ),
            if (entry.failureReason != null && entry.failureReason!.isNotEmpty) ...[
              const SizedBox(height: 8),
              AppText(
                'history failure: {reason}',
                args: {'reason': l10n.translate(entry.failureReason!)},
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (active)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: AppText(
                  'session still active',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }

  static Color _resultColor(ConnectionHistoryResult result) => switch (result) {
        ConnectionHistoryResult.connected => Colors.green,
        ConnectionHistoryResult.connecting => Colors.orange,
        ConnectionHistoryResult.disconnected => Colors.blueGrey,
        ConnectionHistoryResult.failed => Colors.red,
        ConnectionHistoryResult.cancelled => Colors.orange,
        ConnectionHistoryResult.interrupted => Colors.purple,
      };
}

String _formatDate(DateTime value) {
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}

String _formatDuration(Duration value, AppLocalizations l10n) {
  final hours = value.inHours;
  final minutes = value.inMinutes % 60;
  final seconds = value.inSeconds % 60;
  if (hours > 0) {
    return l10n.translate('{h}h {m}m', {
      'h': '$hours',
      'm': '$minutes',
    });
  }
  if (minutes > 0) {
    return l10n.translate('{m}m {s}s', {
      'm': '$minutes',
      's': '$seconds',
    });
  }
  return l10n.translate('{s}s', {'s': '$seconds'});
}
