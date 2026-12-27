import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/app/localization.dart';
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
    final values = await Future.wait<dynamic>([
      bridge.fetchRouteTable(),
      bridge.fetchDnsStatus(),
    ]);
    if (!mounted) return;
    setState(() {
      _routeTable = values[0] as String;
      _dnsStatus = values[1] as Map<String, dynamic>;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SettingsStore>();
    final settings = store.network;
    return Scaffold(
      appBar: AppBar(title: Text(context.t('DNS & Advanced Settings'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: context.t('Connection protection'),
            children: [
              DropdownButtonFormField<KillSwitchMode>(
                value: settings.killSwitchMode,
                decoration: InputDecoration(
                  labelText: context.t('Kill switch policy'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem(
                    value: KillSwitchMode.disabled,
                    child: Text(context.t('Disabled')),
                  ),
                  DropdownMenuItem(
                    value: KillSwitchMode.onUnexpectedDisconnect,
                    child: Text(context.t('Block on unexpected disconnect')),
                  ),
                  DropdownMenuItem(
                    value: KillSwitchMode.strict,
                    child: Text(context.t('Strict')),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    store.updateNetwork(settings.copyWith(killSwitchMode: value));
                  }
                },
              ),
              const SizedBox(height: 8),
              Text(
                context.isPersian
                    ? 'اگر موتور نتواند سیاست انتخاب‌شده را اعمال کند، اتصال رد می‌شود. ESMAIRO V هرگز سیاست دیوارهٔ آتش دردسترس‌نبودنی را فعال اعلام نمی‌کند.'
                    : 'A backend rejects connection when the selected policy cannot be enforced. ESMAIRO V never labels an unavailable firewall policy as active.',
                style: const TextStyle(fontSize: 12),
              ),
              if (Platform.isAndroid) ...[
                const SizedBox(height: 8),
                Text(
                  context.isPersian
                      ? 'در Android ابتدا در تنظیمات سیستم، ESMAIRO V را به‌عنوان VPN همیشه‌روشن انتخاب و «مسدودکردن اتصال‌های بدون VPN» را فعال کنید. محافظت فقط برای تونل کاملِ بدون استثنای مستقیم پذیرفته می‌شود.'
                      : 'On Android, first select ESMAIRO V as the system Always-on VPN and enable “Block connections without VPN”. Protection is accepted only for a full tunnel without direct exceptions.',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
              const Divider(height: 24),
              SettingsSwitch(
                label: context.t('DNS leak protection'),
                subtitle: context.t(
                  'Requires support from the selected native backend.',
                ),
                value: settings.dnsLeakProtection,
                onChanged: (value) => store.updateNetwork(
                  settings.copyWith(dnsLeakProtection: value),
                ),
              ),
              SettingsSwitch(
                label: context.t('Automatic reconnect'),
                value: settings.autoReconnect,
                onChanged: (value) => store.updateNetwork(
                  settings.copyWith(autoReconnect: value),
                ),
              ),
              SettingsSwitch(
                label: context.t('Connect on launch'),
                value: settings.autoConnectOnLaunch,
                onChanged: (value) => store.updateNetwork(
                  settings.copyWith(autoConnectOnLaunch: value),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'DNS',
            children: [
              SegmentedButton<DnsMode>(
                selected: {settings.dnsMode},
                onSelectionChanged: (selection) => store.updateNetwork(
                  settings.copyWith(dnsMode: selection.first),
                ),
                segments: [
                  ButtonSegment(
                    value: DnsMode.automatic,
                    label: Text(context.t('Automatic')),
                  ),
                  ButtonSegment(
                    value: DnsMode.custom,
                    label: Text(context.t('Custom')),
                  ),
                  ButtonSegment(
                    value: DnsMode.throughVpn,
                    label: Text(context.t('VPN')),
                  ),
                ],
              ),
              if (settings.dnsMode == DnsMode.custom) ...[
                const SizedBox(height: 12),
                ...settings.customDns.map(
                  (server) => ListTile(
                    dense: true,
                    title: Text(server),
                    trailing: IconButton(
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                      onPressed: () => store.updateNetwork(
                        settings.copyWith(
                          customDns: settings.customDns
                              .where((value) => value != server)
                              .toList(),
                        ),
                      ),
                    ),
                  ),
                ),
                _DnsAddRow(
                  onAdd: (server) => store.updateNetwork(
                    settings.copyWith(
                      customDns: [...settings.customDns, server],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: context.t('Addressing'),
            children: [
              SettingsSwitch(
                label: 'IPv4',
                value: settings.ipv4,
                onChanged: (value) =>
                    store.updateNetwork(settings.copyWith(ipv4: value)),
              ),
              SettingsSwitch(
                label: 'IPv6',
                value: settings.ipv6,
                onChanged: (value) =>
                    store.updateNetwork(settings.copyWith(ipv6: value)),
              ),
              Row(
                children: [
                  const Text('MTU'),
                  Expanded(
                    child: Slider(
                      value: settings.mtu.toDouble(),
                      min: 1280,
                      max: 1500,
                      divisions: 22,
                      label: settings.mtu.toString(),
                      onChanged: (value) => store.updateNetwork(
                        settings.copyWith(mtu: value.toInt()),
                      ),
                    ),
                  ),
                  Text(settings.mtu.toString()),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: context.t('Native diagnostics'),
            trailing: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : IconButton(
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: _refresh,
                  ),
            children: [
              SelectableText('DNS: ${_dnsStatus.toString()}'),
              const SizedBox(height: 10),
              Text(
                context.t('Route table'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).canvasColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  _routeTable ?? '(loading)',
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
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
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              decoration: InputDecoration(
                hintText: '1.1.1.1 or 2606:4700:4700::1111',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: _submit,
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () => _submit(_controller.text),
            child: Text(context.t('Add')),
          ),
        ],
      );

  void _submit(String input) {
    final server = input.trim();
    if (InternetAddress.tryParse(server) == null) {
      setState(() => _error = context.isPersian
          ? 'یک نشانی معتبر IPv4 یا IPv6 وارد کنید.'
          : 'Enter a valid IPv4 or IPv6 address.');
      return;
    }
    setState(() => _error = null);
    widget.onAdd(server);
    _controller.clear();
  }
}
