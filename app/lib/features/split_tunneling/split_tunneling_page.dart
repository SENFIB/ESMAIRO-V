import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/shared/widgets/common.dart';

class SplitTunnelingPage extends StatelessWidget {
  final int initialIndex;
  final String title;

  const SplitTunnelingPage({
    super.key,
    this.initialIndex = 0,
    this.title = 'Split Tunneling',
  });

  @override
  Widget build(BuildContext context) {
    final split = context.watch<SplitTunnelStore>();

    return Scaffold(
      appBar: AppBar(title: Text(context.t(title))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t('Tunnel mode'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 10),
                SegmentedButton<TunnelMode>(
                  selected: {split.mode},
                  onSelectionChanged: (s) => split.setMode(s.first),
                  segments: [
                    ButtonSegment(
                      value: TunnelMode.full,
                      label: Text(context.t('Full Tunnel')),
                    ),
                    ButtonSegment(
                      value: TunnelMode.split,
                      label: Text(context.t('Split')),
                    ),
                    ButtonSegment(
                      value: TunnelMode.bypass,
                      label: Text(context.t('Bypass')),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _modeHint(context, split.mode),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (split.mode != TunnelMode.full)
                  Text(
                    context.isPersian
                        ? 'موتور بومی انتخاب‌شده باید پشتیبانی مسیریابی سیاستی را اعلام کند. ساخت‌های فعلی RAS و IKEv2 سکویی برای جلوگیری از نشت ترافیک این حالت را رد می‌کنند.'
                        : 'The selected native backend must advertise policy-routing support. Current RAS and platform-IKEv2 builds reject this mode rather than leaking traffic.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: DefaultTabController(
              length: 3,
              initialIndex: initialIndex,
              child: Column(
                children: [
                  TabBar(
                    tabs: [
                      Tab(
                        icon: const Icon(Icons.apps_rounded),
                        text: context.t('Apps'),
                      ),
                      Tab(
                        icon: const Icon(Icons.language_rounded),
                        text: context.t('Domains'),
                      ),
                      Tab(
                        icon: const Icon(Icons.dns_rounded),
                        text: context.t('IP / CIDR'),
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

  String _modeHint(BuildContext context, TunnelMode mode) {
    if (context.isPersian) {
      switch (mode) {
        case TunnelMode.full:
          return 'سیاست: همهٔ ترافیک پشتیبانی‌شده از تونل VPN عبور می‌کند.';
        case TunnelMode.split:
          return 'سیاست: فقط برنامه‌ها، دامنه‌ها و IPهای انتخاب‌شده از VPN عبور می‌کنند و بقیه مستقیم هستند.';
        case TunnelMode.bypass:
          return 'سیاست: ترافیک از VPN عبور می‌کند، به‌جز موارد مستقیمی که انتخاب شده‌اند.';
      }
    }
    switch (mode) {
      case TunnelMode.full:
        return 'Policy: all supported traffic goes through the VPN tunnel.';
      case TunnelMode.split:
        return 'Policy: only selected apps/domains/IPs use VPN; unmatched traffic is direct.';
      case TunnelMode.bypass:
        return 'Policy: traffic uses VPN except selected direct applications/domains/IPs.';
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

  Future<void> _load() async {
    setState(() => _loading = true);
    final bridge = context.read<NativeVpnBridge>();
    final apps = await bridge.listApps();
    if (!mounted) return;
    setState(() {
      _apps = apps;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final split = context.watch<SplitTunnelStore>();
    final appRules = split.rules.where((r) => r.type == RuleType.app).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_apps.isEmpty)
          EmptyHint(context.isPersian
              ? 'کشف برنامه‌ها در این ساخت بومی دردسترس نیست. می‌توانید قواعد را آماده کنید، اما تا وقتی موتور انتخاب‌شده نتواند آن‌ها را اعمال کند اتصال رد می‌شود.'
              : 'Application discovery is unavailable from this native build. Rules may be prepared, but connect is rejected unless the selected backend can enforce them.')
        else
          ..._apps.map((a) => CheckboxListTile(
                title: Text(a.name),
                subtitle: Text(a.package),
                value: _selected.contains(a.package),
                onChanged: (v) => setState(() {
                  if (v == true) {
                    _selected.add(a.package);
                  } else {
                    _selected.remove(a.package);
                  }
                }),
              )),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ElevatedButton.icon(
              icon: const Icon(Icons.refresh_rounded),
              label: Text(context.t(
                _loading ? 'Loading…' : 'Load installed apps',
              )),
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
                child: Text(context.t('Add selected to VPN')),
              ),
          ],
        ),
        const SizedBox(height: 12),
        const Divider(),
        Text(
          context.t('Manually add an app'),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        _ManualAddRow(
          hint: 'Package name (com.x) or exe name (app.exe)',
          onAdd: (value) => split.addRule(SplitRule.create(
            type: RuleType.app,
            target: value,
            route: RouteChoice.vpn,
          )),
        ),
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
    final rules = split.rules.where((r) => r.type == RuleType.domain).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          context.t(
            'Add a domain (subdomains are matched automatically).',
          ),
          style: const TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 8),
        _ManualAddRow(
          hint: 'example.com',
          onAdd: (value) => split.addRule(SplitRule.create(
            type: RuleType.domain,
            target: value,
            route: RouteChoice.vpn,
          )),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: OutlinedButton.icon(
              icon: const Icon(Icons.upload_rounded),
              label: Text(context.t('Import')),
              onPressed: () => _import(context, split, RuleType.domain),
            )),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(
              icon: const Icon(Icons.download_rounded),
              label: Text(context.t('Export')),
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
        title: Text(context.t('Import domain list (one per line)')),
        content: TextField(controller: ctrl, maxLines: 6),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.t('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.t('Import')),
          ),
        ],
      ),
    );
    if (ok == true) {
      for (final line in ctrl.text.split('\n')) {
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
        title: Text(context.t('Exported rules (JSON)')),
        content: SingleChildScrollView(child: SelectableText(split.exportJson())),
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

class _IpRulesTab extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final split = context.watch<SplitTunnelStore>();
    final rules = split.rules.where((r) => r.type == RuleType.ipRange).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          context.isPersian
              ? 'یک نشانی IPv4،‏ IPv6،‏ CIDR یا بازه اضافه کنید؛ مانند 10.0.0.0/24.'
              : 'Add IPv4 / IPv6 / CIDR / range (e.g. 10.0.0.0/24 or 1.2.3.4-1.2.3.20).',
          style: const TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 8),
        _ManualAddRow(
          hint: '1.2.3.0/24',
          onAdd: (value) => split.addRule(SplitRule.create(
            type: RuleType.ipRange,
            target: value,
            route: RouteChoice.direct,
          )),
        ),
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
              decoration: InputDecoration(hintText: widget.hint, border: const OutlineInputBorder()),
              onSubmitted: _submit,
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: () => _submit(_c.text),
            child: Text(context.t('Add')),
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
    final isVpn = rule.route == RouteChoice.vpn;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(isVpn ? Icons.vpn_lock_rounded : Icons.public_rounded,
            color: isVpn ? Colors.blue : Colors.green),
        title: Text(rule.target),
        subtitle: Text(context.isPersian
            ? '${context.t(rule.type.label)} · ${context.t(rule.route.label)} · اولویت ${rule.priority}'
            : '${rule.type.label} · ${rule.route.label} · priority ${rule.priority}'),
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
