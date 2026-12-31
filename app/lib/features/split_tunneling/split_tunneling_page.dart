import 'package:flutter/material.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/shared/widgets/common.dart';

class SplitTunnelingPage extends StatelessWidget {
  const SplitTunnelingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final split = context.watch<SplitTunnelStore>();
    final bridge = context.read<NativeVpnBridge>();

    return Scaffold(
      appBar: AppBar(
        title: const AppText('Split Tunneling'),
        actions: const [LanguageSelector()],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AppText('Tunnel mode',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const AppText('Full Tunnel'),
                      selected: split.mode == TunnelMode.full,
                      onSelected: (_) => split.setMode(TunnelMode.full),
                    ),
                    ChoiceChip(
                      label: const AppText('Split'),
                      selected: split.mode == TunnelMode.split,
                      onSelected: (_) => split.setMode(TunnelMode.split),
                    ),
                    ChoiceChip(
                      label: const AppText('Bypass'),
                      selected: split.mode == TunnelMode.bypass,
                      onSelected: (_) => split.setMode(TunnelMode.bypass),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                AppText(
                  _modeHint(split.mode),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                AppText(
                  bridge.ruleSupportMessage,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: DefaultTabController(
              length: 3,
              child: Column(
                children: [
                  TabBar(
                    tabs: [
                      Tab(
                        icon: const Icon(Icons.apps_rounded),
                        text: AppLocalizations.of(context).translate('apps'),
                      ),
                      Tab(
                        icon: const Icon(Icons.language_rounded),
                        text: AppLocalizations.of(context).translate('domains'),
                      ),
                      Tab(
                        icon: const Icon(Icons.dns_rounded),
                        text: AppLocalizations.of(context).translate('ip / cidr'),
                      ),
                    ],
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        _AppRulesTab(),
                        _DomainRulesTab(),
                        _IpRulesTab(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _modeHint(TunnelMode mode) {
    switch (mode) {
      case TunnelMode.full:
        return 'All traffic goes through the VPN tunnel.';
      case TunnelMode.split:
        return 'Only selected apps/domains/IPs use the VPN; everything else goes direct.';
      case TunnelMode.bypass:
        return 'All traffic uses the VPN except the selected apps/domains/IPs (direct).';
    }
  }
}

class _AppRulesTab extends StatefulWidget {
  @override
  State<_AppRulesTab> createState() => _AppRulesTabState();
}

class _AppRulesTabState extends State<_AppRulesTab> {
  List<InstalledApp> _apps = [];
  bool _loading = false;
  final Set<String> _selected = {};

  String? _error;
  Map<String, String> _errorArgs = const {};

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bridge = context.read<NativeVpnBridge>();
      final apps = await bridge.listApps();
      if (!mounted) return;
      final saved = context.read<SplitTunnelStore>()
          .rules
          .where((r) => r.type == RuleType.app)
          .map((r) => r.target);
      setState(() {
        _apps = apps;
        _selected
          ..clear()
          ..addAll(saved);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'could not load installed apps: {error}';
        _errorArgs = {'error': '$e'};
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final split = context.watch<SplitTunnelStore>();
    final localizations = AppLocalizations.of(context);
    final supportsApps = context.read<NativeVpnBridge>().supportsAppRules;
    final appRules = split.rules.where((r) => r.type == RuleType.app).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_error != null)
          AppText(
            _error!,
            args: _errorArgs,
            isError: true,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (!supportsApps)
          const EmptyHint('Per-application routing is not implemented by the Windows native backend. '
              'Saved app rules will be rejected; remove them before connecting.')
        else if (_apps.isEmpty)
          const EmptyHint('App list requires the native engine (Android VpnService). '
              'You can still add apps manually by package name.')
        else
          ..._apps.map((a) => CheckboxListTile(
                title: AppText(
                  a.name.isEmpty ? localizations.translate('unknown') : a.name,
                  translateText: false,
                ),
                subtitle: AppText(a.package, translateText: false),
                value: _selected.contains(a.package),
                onChanged: (v) => setState(() {
                  if (v == true) _selected.add(a.package);
                  else _selected.remove(a.package);
                }),
              )),
        if (supportsApps) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ElevatedButton.icon(
                icon: const Icon(Icons.refresh_rounded),
                label: _loading ? const AppText('Loading…') : const AppText('Load installed apps'),
                onPressed: _loading ? null : _load,
              ),
              if (_apps.isNotEmpty)
                ElevatedButton(
                  onPressed: _selected.isEmpty
                      ? null
                      : () {
                          final split = context.read<SplitTunnelStore>();
                          for (final pkg in _selected) {
                            split.addRule(SplitRule.create(
                              type: RuleType.app,
                              target: pkg,
                              route: RouteChoice.vpn,
                            ));
                          }
                          setState(() => _selected.clear());
                        },
                  child: const AppText('Add selected to VPN'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(),
          const AppText('Manually add an app', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          _ManualAddRow(
            hint: 'Package name (com.x)',
            onAdd: (value) => split.addRule(SplitRule.create(
              type: RuleType.app,
              target: value,
              route: RouteChoice.vpn,
            )),
          ),
        ],
        const SizedBox(height: 12),
        ...appRules.map((r) => _RuleTile(rule: r)),
      ],
    );
  }
}

class _DomainRulesTab extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final split = context.watch<SplitTunnelStore>();
    final supportsDomains = context.read<NativeVpnBridge>().supportsDomainRules;
    final rules = split.rules.where((r) => r.type == RuleType.domain).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!supportsDomains)
          const EmptyHint('Domain rules are rejected by the current native planners because they do not provide DNS-aware forwarding. '
              'Saved domain rules will be rejected; remove them before connecting.')
        else ...[
          const AppText('Add a domain (subdomains are matched automatically).',
              style: TextStyle(fontSize: 13)),
          const SizedBox(height: 8),
          _ManualAddRow(
            hint: 'example.com',
            onAdd: (value) => split.addRule(SplitRule.create(
              type: RuleType.domain,
              target: value,
              route: RouteChoice.vpn,
            )),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            if (supportsDomains) ...[
              Expanded(child: OutlinedButton.icon(
                icon: const Icon(Icons.upload_rounded),
                label: const AppText('Import'),
                onPressed: () => _import(context, split, RuleType.domain),
              )),
              const SizedBox(width: 8),
            ],
            Expanded(child: OutlinedButton.icon(
              icon: const Icon(Icons.download_rounded),
              label: const AppText('Export'),
              onPressed: () => _export(context, split),
            )),
          ],
        ),
        const SizedBox(height: 12),
        ...rules.map((r) => _RuleTile(rule: r)),
      ],
    );
  }

  void _import(BuildContext context, SplitTunnelStore split, RuleType type) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const AppText('Import domain list (one per line)'),
        content: TextField(controller: ctrl, maxLines: 6),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const AppText('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const AppText('Import')),
        ],
      ),
    );
    final text = ctrl.text;
    ctrl.dispose();
    if (ok == true) {
      for (final line in text.split('\n')) {
        final d = line.trim();
        if (d.isNotEmpty) {
          split.addRule(SplitRule.create(type: type, target: d, route: RouteChoice.vpn));
        }
      }
    }
  }

  void _export(BuildContext context, SplitTunnelStore split) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const AppText('Exported rules (JSON)'),
        content: SingleChildScrollView(child: SelectableText(split.exportJson())),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const AppText('Close'))],
      ),
    );
  }
}

class _IpRulesTab extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final split = context.watch<SplitTunnelStore>();
    final bridge = context.read<NativeVpnBridge>();
    final supportsIpRules = bridge.supportsNetworkRules;
    final supportsDirect = bridge.supportsDirectNetworkRules;
    final rules = split.rules.where((r) => r.type == RuleType.ipRange).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!supportsIpRules)
          const EmptyHint('IP/CIDR rules require the Android or Windows native planner. '
              'Saved network rules will be rejected; remove them before connecting.')
        else ...[
          AppText(
            supportsDirect
                ? 'Add IPv4 / IPv6 / CIDR / range rules. VPN and direct exceptions are compiled with priority; '
                    'domain rules and mixed app/network rules remain unsupported.'
                : 'Add IPv4 / IPv6 / CIDR / range VPN routes (for example 10.0.0.0/24). '
                    'This Windows planner rejects direct network exceptions.',
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 8),
          _ManualAddRow(
            hint: '1.2.3.0/24',
            onAdd: (value) => split.addRule(SplitRule.create(
              type: RuleType.ipRange,
              target: value,
              route: RouteChoice.vpn,
            )),
          ),
        ],
        const SizedBox(height: 12),
        ...rules.map((r) => _RuleTile(rule: r)),
      ],
    );
  }
}

class _ManualAddRow extends StatefulWidget {
  final String hint;
  final ValueChanged<String> onAdd;
  const _ManualAddRow({required this.hint, required this.onAdd});

  @override
  State<_ManualAddRow> createState() => _ManualAddRowState();
}

class _ManualAddRowState extends State<_ManualAddRow> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: TextField(
              controller: _c,
              decoration: InputDecoration(
                hintText: AppLocalizations.of(context).translate(widget.hint),
                border: const OutlineInputBorder(),
              ),
              onSubmitted: _submit,
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: () => _submit(_c.text),
            child: const AppText('Add'),
          ),
        ],
      );

  void _submit(String v) {
    final val = v.trim();
    if (val.isNotEmpty) {
      widget.onAdd(val);
      _c.clear();
    }
  }
}

class _RuleTile extends StatelessWidget {
  final SplitRule rule;
  const _RuleTile({required this.rule});

  @override
  Widget build(BuildContext context) {
    final split = context.read<SplitTunnelStore>();
    final localizations = AppLocalizations.of(context);
    final isVpn = rule.route == RouteChoice.vpn;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(isVpn ? Icons.vpn_lock_rounded : Icons.public_rounded,
            color: isVpn ? Colors.blue : Colors.green),
        title: AppText(rule.target, translateText: false),
        subtitle: AppText(
          '{type} · {route} · priority {priority}',
          args: {
            'type': localizations.translate(rule.type.label),
            'route': localizations.translate(rule.route.label),
            'priority': '${rule.priority}',
          },
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: Icon(rule.enabled ? Icons.visibility_rounded : Icons.visibility_off_rounded),
              onPressed: () => split.updateRule(rule.copyWith(enabled: !rule.enabled)),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => split.removeRule(rule.id),
            ),
          ],
        ),
      ),
    );
  }
}
