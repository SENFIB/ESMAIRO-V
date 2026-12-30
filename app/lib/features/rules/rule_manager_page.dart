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
      appBar: AppBar(title: const AppText('Application / Domain / IP Rules')),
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
                      AppText(rule.target, style: const TextStyle(fontWeight: FontWeight.w600)),
                      AppText('${rule.type.label} · ${rule.route.label} · '
                          'priority ${rule.priority} · ${rule.enabled ? "enabled" : "disabled"}'),
                    ],
                  ),
                ),
              ],
            ),
            Wrap(
              children: [
                IconButton(
                  icon: const Icon(Icons.remove_rounded),
                  tooltip: 'Lower priority',
                  onPressed: () => split.moveRule(rule.id, rule.priority - 1),
                ),
                IconButton(
                  icon: const Icon(Icons.add_rounded),
                  tooltip: 'Higher priority',
                  onPressed: () => split.moveRule(rule.id, rule.priority + 1),
                ),
                IconButton(
                  icon: Icon(rule.enabled ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                  onPressed: () => split.updateRule(rule.copyWith(enabled: !rule.enabled)),
                ),
                IconButton(
                  icon: const Icon(Icons.swap_horiz_rounded),
                  tooltip: 'Toggle VPN/Direct',
                  onPressed: () => split.updateRule(rule.copyWith(
                    route: isVpn ? RouteChoice.direct : RouteChoice.vpn,
                  )),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded),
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
  String? _result;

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
    setState(() => _result =
        '→ ${choice.label}  (mode: ${split.mode.name}, rules evaluated: ${split.rules.length})');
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
          decoration: const InputDecoration(labelText: 'App (package / exe)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _domain,
          decoration: const InputDecoration(labelText: 'Domain', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _ip,
          decoration: const InputDecoration(labelText: 'IP / CIDR', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        FilledButton(onPressed: _test, child: const AppText('Resolve route')),
        if (_result != null) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: AppText(_result!, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ],
    );
  }
}
