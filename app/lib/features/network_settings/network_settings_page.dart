import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/core/models/network_settings.dart';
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
  Map<String, dynamic> _dnsStatus = const {};
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final bridge = context.read<NativeVpnBridge>();
    final routes = await bridge.fetchRouteTable();
    final dns = await bridge.fetchDnsStatus();
    setState(() {
      _routeTable = routes;
      _dnsStatus = dns;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();
    final n = settings.network;

    return Scaffold(
      appBar: AppBar(title: const Text('Network & Security')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: 'Security',
            children: [
              SettingsSwitch(
                label: 'Kill Switch',
                subtitle: 'Not implemented: keep off. Android system lockdown is separate.',
                value: n.killSwitch,
                onChanged: (v) => settings.updateNetwork(n.copyWith(killSwitch: v)),
              ),
              SettingsSwitch(
                label: 'DNS Leak Protection',
                subtitle: 'Not implemented: keep off. Use DNS in the WireGuard profile.',
                value: n.dnsLeakProtection,
                onChanged: (v) => settings.updateNetwork(n.copyWith(dnsLeakProtection: v)),
              ),
              SettingsSwitch(
                label: 'Automatic Reconnect (not implemented)',
                value: n.autoReconnect,
                onChanged: (v) => settings.updateNetwork(n.copyWith(autoReconnect: v)),
              ),
              SettingsSwitch(
                label: 'Connect on launch (not implemented)',
                value: n.autoConnectOnLaunch,
                onChanged: (v) => settings.updateNetwork(n.copyWith(autoConnectOnLaunch: v)),
              ),
              SettingsSwitch(
                label: 'Block on network change',
                subtitle: 'Not implemented: keep off.',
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
                  const Text('MTU', style: TextStyle(fontWeight: FontWeight.w500)),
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
                  SizedBox(width: 48, child: Text('${n.mtu}', textAlign: TextAlign.end)),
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
                    title: Text(d),
                    trailing: IconButton(
                      icon: const Icon(Icons.remove_circle_outline_rounded),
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
                : IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _refresh),
            children: [
              Text('DNS status: ${_dnsStatus['status'] ?? 'unknown'}'
                  '${_dnsStatus['servers'] != null ? ' (${_dnsStatus['servers']})' : ''}'),
              const SizedBox(height: 8),
              const Text('Route table', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).canvasColor,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Theme.of(context).dividerColor),
                ),
                child: SelectableText(_routeTable ?? '(loading…)', style: const TextStyle(fontSize: 12)),
              ),
              const SizedBox(height: 10),
              FilledButton.tonal(
                onPressed: () => context.read<NativeVpnBridge>().simulateNetworkChange(),
                child: const Text('Simulate network change'),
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
            child: const Text('Add'),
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
