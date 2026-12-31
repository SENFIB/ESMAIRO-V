import 'package:flutter/material.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/core/engine/split_tunnel_engine.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';
import 'package:esmairo_v/shared/widgets/common.dart';

class RuleManagerPage extends StatelessWidget {
  const RuleManagerPage({super.key});

  @override
  Widget build(BuildContext context) {
    final split = context.watch<SplitTunnelStore>();
    final bridge = context.read<NativeVpnBridge>();
    final sorted = [...split.rules]..sort((a, b) => b.priority.compareTo(a.priority));

    return Scaffold(
      appBar: AppBar(
        title: const AppText('Application / Domain / IP Rules'),
        actions: const [LanguageSelector()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: 'Active tunnel mode',
            children: [
              AppText(split.mode.label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
              const SizedBox(height: 4),
              const AppText('Rules are evaluated highest-priority first; the first match wins. '
                  'Unmatched flows fall back to the mode default.', style: TextStyle(fontSize: 13)),
              const SizedBox(height: 8),
              AppText(bridge.ruleSupportMessage, style: const TextStyle(fontSize: 13)),
            ],
          ),
          const SizedBox(height: 16),
          const _ResolverTester(),
          const SizedBox(height: 16),
          if (sorted.isEmpty)
            const EmptyHint('No rules yet. Add them from the Split Tunneling tab.')
          else
            ...sorted.map((r) => _RuleCard(rule: r)),
        ],
      ),
    );
  }
}

class _RuleCard extends StatelessWidget {
  final SplitRule rule;
  const _RuleCard({required this.rule});

  @override
  Widget build(BuildContext context) {
    final split = context.read<SplitTunnelStore>();
    final localizations = AppLocalizations.of(context);
    final isVpn = rule.route == RouteChoice.vpn;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(isVpn ? Icons.vpn_lock_rounded : Icons.public_rounded,
                    color: isVpn ? Colors.blue : Colors.green),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        rule.target,
                        translateText: false,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      AppText(
                        '{type} · {route} · priority {priority} · {enabled}',
                        args: {
                          'type': localizations.translate(rule.type.label),
                          'route': localizations.translate(rule.route.label),
                          'priority': '${rule.priority}',
                          'enabled': localizations.translate(
                            rule.enabled ? 'enabled' : 'disabled',
                          ),
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Wrap(
              children: [
                IconButton(
                  icon: const Icon(Icons.remove_rounded),
                  tooltip: localizations.translate('lower priority'),
                  onPressed: () => split.moveRule(rule.id, rule.priority - 1),
                ),
                IconButton(
                  icon: const Icon(Icons.add_rounded),
                  tooltip: localizations.translate('higher priority'),
                  onPressed: () => split.moveRule(rule.id, rule.priority + 1),
                ),
                IconButton(
                  icon: Icon(rule.enabled ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                  tooltip: localizations.translate(rule.enabled ? 'disable rule' : 'enable rule'),
                  onPressed: () => split.updateRule(rule.copyWith(enabled: !rule.enabled)),
                ),
                IconButton(
                  icon: const Icon(Icons.swap_horiz_rounded),
                  tooltip: localizations.translate('toggle vpn/direct'),
                  onPressed: () => split.updateRule(rule.copyWith(
                    route: isVpn ? RouteChoice.direct : RouteChoice.vpn,
                  )),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded),
                  tooltip: localizations.translate('delete rule'),
                  onPressed: () => split.removeRule(rule.id),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Live test panel: prove the SplitTunnelEngine resolves a flow correctly.
class _ResolverTester extends StatefulWidget {
  const _ResolverTester();
  @override
  State<_ResolverTester> createState() => _ResolverTesterState();
}

class _ResolverTesterState extends State<_ResolverTester> {
  final _app = TextEditingController();
  final _domain = TextEditingController();
  final _ip = TextEditingController();
  RouteChoice? _resultRoute;
  TunnelMode? _resultMode;
  int? _resultCount;

  @override
  void dispose() {
    _app.dispose();
    _domain.dispose();
    _ip.dispose();
    super.dispose();
  }

  void _test() {
    final split = context.read<SplitTunnelStore>();
    final choice = SplitTunnelEngine.resolve(
      split.mode,
      split.rules,
      appId: _app.text.trim().isEmpty ? null : _app.text.trim(),
      domain: _domain.text.trim().isEmpty ? null : _domain.text.trim(),
      ip: _ip.text.trim().isEmpty ? null : _ip.text.trim(),
    );
    setState(() {
      _resultRoute = choice;
      _resultMode = split.mode;
      _resultCount = split.rules.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Rule resolver (live test)',
      children: [
        const AppText('Enter a flow context and see the real engine decision.', style: TextStyle(fontSize: 13)),
        const SizedBox(height: 8),
        TextField(
          controller: _app,
          decoration: InputDecoration(
            labelText: AppLocalizations.of(context).translate('app (package / exe)'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _domain,
          decoration: InputDecoration(
            labelText: AppLocalizations.of(context).translate('domain'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _ip,
          decoration: InputDecoration(
            labelText: AppLocalizations.of(context).translate('ip / cidr'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        FilledButton(onPressed: _test, child: const AppText('Resolve route')),
        if (_resultRoute != null) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: AppText(
              '→ {route}  (mode: {mode}, rules evaluated: {count})',
              args: {
                'route': AppLocalizations.of(context).translate(_resultRoute!.label),
                'mode': AppLocalizations.of(context).translate(_resultMode!.name),
                'count': '$_resultCount',
              },
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ],
    );
  }
}
