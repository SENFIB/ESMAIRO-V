import 'package:flutter/material.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/data/platform/native_vpn_bridge.dart';
import 'package:esmairo_v/data/storage/settings_store.dart';
import 'package:esmairo_v/shared/widgets/common.dart';

class NetworkSettingsPage extends StatefulWidget {
  const NetworkSettingsPage({super.key});

  @override
  State<NetworkSettingsPage> createState() => _NetworkSettingsPageState();
}

class _NetworkSettingsPageState extends State<NetworkSettingsPage> {
  String? _routeTable;
  String? _routeError;
  Map<String, String> _routeErrorArgs = const {};
  Map<String, dynamic> _dnsStatus = const {};
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() => _loading = true);
    final bridge = context.read<NativeVpnBridge>();
    try {
      final routes = await bridge.fetchRouteTable();
      final dns = await bridge.fetchDnsStatus();
      if (!mounted) return;
      setState(() {
        _routeTable = routes;
        _routeError = null;
        _routeErrorArgs = const {};
        _dnsStatus = dns;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _routeTable = null;
        _routeError = 'route inspection failed: {error}';
        _routeErrorArgs = {'error': '$e'};
        _dnsStatus = <String, dynamic>{'status': 'unavailable', 'errorMessage': '$e'};
        _loading = false;
      });
    }
  }

  Future<void> _simulateNetworkChange() async {
    try {
      await context.read<NativeVpnBridge>().simulateNetworkChange();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: AppText(
              'network-change request failed: {error}',
              args: {'error': '$e'},
              isError: true,
            ),
          ),
        );
      }
    }
  }

  String _routeTableForDisplay(String value) {
    const statusValues = <String>{'(empty)', '(unavailable)'};
    if (statusValues.contains(value) ||
        value.startsWith('(route table requires the native engine')) {
      return AppLocalizations.of(context).translate(value);
    }
    final lower = value.toLowerCase();
    if (value.startsWith('(') &&
        (lower.contains('unavailable') || lower.contains('failed') || lower.contains('error'))) {
      return AppLocalizations.of(context).translateError(value);
    }
    return value;
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();
    final n = settings.network;
    final localizations = AppLocalizations.of(context);
    final dnsStatus = _dnsStatus['status']?.toString() ?? 'unknown';
    final dnsServers = _dnsStatus['servers']?.toString();

    return Scaffold(
      appBar: AppBar(
        title: const AppText('Network & Security'),
        actions: const [LanguageSelector()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: 'Security',
            children: [
              AppText(
                'IKEv2 currently requires Kill Switch and DNS leak protection to be disabled. '
                'This does not change the shared WireGuard settings.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              SettingsSwitch(
                label: 'Kill Switch',
                subtitle: 'Block all traffic if the tunnel drops (OS-level).',
                value: n.killSwitch,
                onChanged: (v) => settings.updateNetwork(n.copyWith(killSwitch: v)),
              ),
              SettingsSwitch(
                label: 'DNS Leak Protection',
                subtitle: 'Force all DNS through the tunnel DNS.',
                value: n.dnsLeakProtection,
                onChanged: (v) => settings.updateNetwork(n.copyWith(dnsLeakProtection: v)),
              ),
              SettingsSwitch(
                label: 'Automatic Reconnect',
                value: n.autoReconnect,
                onChanged: (v) => settings.updateNetwork(n.copyWith(autoReconnect: v)),
              ),
              SettingsSwitch(
                label: 'Connect on launch',
                value: n.autoConnectOnLaunch,
                onChanged: (v) => settings.updateNetwork(n.copyWith(autoConnectOnLaunch: v)),
              ),
              SettingsSwitch(
                label: 'Block on network change',
                subtitle: 'Re-evaluate kill switch when the network changes.',
                value: n.blockOnNetworkChange,
                onChanged: (v) => settings.updateNetwork(n.copyWith(blockOnNetworkChange: v)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Protocol & addressing',
            children: [
              SettingsSwitch(
                label: 'IPv4',
                value: n.ipv4,
                onChanged: (v) => settings.updateNetwork(n.copyWith(ipv4: v)),
              ),
              SettingsSwitch(
                label: 'IPv6',
                value: n.ipv6,
                onChanged: (v) => settings.updateNetwork(n.copyWith(ipv6: v)),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const AppText('MTU', style: TextStyle(fontWeight: FontWeight.w500)),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Slider(
                      value: n.mtu.toDouble(),
                      min: 576,
                      max: 1500,
                      divisions: 92,
                      label: '${n.mtu}',
                      onChanged: (v) => settings.updateNetwork(n.copyWith(mtu: v.toInt())),
                    ),
                  ),
                  SizedBox(width: 48, child: AppText('${n.mtu}', textAlign: TextAlign.end)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Custom DNS',
            children: [
              ...n.customDns.map((d) => ListTile(
                    dense: true,
                    title: AppText(d, translateText: false),
                    trailing: IconButton(
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                      tooltip: localizations.translate('remove dns'),
                      onPressed: () => settings.updateNetwork(
                        n.copyWith(customDns: n.customDns.where((e) => e != d).toList()),
                      ),
                    ),
                  )),
              _DnsAddRow(
                onAdd: (v) => settings.updateNetwork(
                  n.copyWith(customDns: [...n.customDns, v]),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Live status',
            trailing: _loading
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : IconButton(
                    icon: const Icon(Icons.refresh_rounded),
                    tooltip: localizations.translate('refresh'),
                    onPressed: _refresh,
                  ),
            children: [
              AppText(
                dnsServers == null
                    ? 'dns status: {status}'
                    : 'dns status: {status} ({servers})',
                args: {
                  'status': localizations.translate(dnsStatus),
                  'servers': dnsServers ?? '',
                },
              ),
              const SizedBox(height: 8),
              const AppText('Route table', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).canvasColor,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Theme.of(context).dividerColor),
                ),
                child: _routeError != null
                    ? AppText(
                        _routeError!,
                        args: _routeErrorArgs,
                        isError: true,
                        style: const TextStyle(fontSize: 12),
                      )
                    : SelectableText(
                        _routeTable == null
                            ? localizations.translate('(loading…)')
                            : _routeTableForDisplay(_routeTable!),
                        style: const TextStyle(fontSize: 12),
                      ),
              ),
              const SizedBox(height: 10),
              FilledButton.tonal(
                onPressed: _simulateNetworkChange,
                child: const AppText('Simulate network change'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DnsAddRow extends StatefulWidget {
  final ValueChanged<String> onAdd;
  const _DnsAddRow({required this.onAdd});
  @override
  State<_DnsAddRow> createState() => _DnsAddRowState();
}

class _DnsAddRowState extends State<_DnsAddRow> {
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
              decoration: const InputDecoration(hintText: '1.1.1.1', border: OutlineInputBorder()),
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
