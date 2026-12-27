import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/repositories/split_tunnel_store.dart';
import 'package:esmairo_v/data/services/vpn_gate_service.dart';
import 'package:esmairo_v/features/connections/connections_page.dart';
import 'package:esmairo_v/shared/widgets/common.dart';

class VpnGatePage extends StatefulWidget {
  const VpnGatePage({super.key});

  @override
  State<VpnGatePage> createState() => _VpnGatePageState();
}

class _VpnGatePageState extends State<VpnGatePage> {
  final VpnGateService _service = VpnGateService();
  List<VpnGateServer> _servers = const [];
  bool _loading = false;
  String? _error;
  String _query = '';

  @override
  void dispose() {
    _service.close();
    super.dispose();
  }

  Future<void> _discover() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final servers = await _service.discover();
      if (!mounted) return;
      setState(() => _servers = servers);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profiles = context.watch<ProfileRepository>();
    final split = context.watch<SplitTunnelStore>();
    final filtered = _servers.where((server) {
      final query = _query.trim().toLowerCase();
      return query.isEmpty ||
          server.hostname.toLowerCase().contains(query) ||
          server.ip.contains(query) ||
          server.countryName.toLowerCase().contains(query) ||
          server.countryCode.toLowerCase().contains(query);
    }).take(200).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('VPN Gate'),
        actions: [
          IconButton(
            tooltip: context.t('Add server manually'),
            icon: const Icon(Icons.add_rounded),
            onPressed: () => _showManualDialog(context),
          ),
          IconButton(
            tooltip: context.t('Refresh official list'),
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loading ? null : _discover,
          ),
        ],
      ),
      body: DefaultTabController(
        length: 2,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SectionCard(
                title: context.t('Routing mode'),
                children: [
                  SegmentedButton<TunnelMode>(
                    selected: {split.mode},
                    onSelectionChanged: (selection) =>
                        split.setMode(selection.first),
                    segments: [
                      ButtonSegment(
                        value: TunnelMode.full,
                        label: Text(context.t('Full')),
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
                ],
              ),
            ),
            TabBar(
              tabs: [
                Tab(
                  icon: const Icon(Icons.favorite_rounded),
                  text: context.isPersian ? 'ذخیره‌شده' : 'Saved',
                ),
                Tab(
                  icon: const Icon(Icons.public_rounded),
                  text: context.isPersian ? 'کشف سرورها' : 'Discover',
                ),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _SavedProfiles(profiles: profiles),
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: TextField(
                          onChanged: (value) => setState(() => _query = value),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search_rounded),
                            hintText: context.t('Country, host, or IP'),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      if (_loading) const LinearProgressIndicator(),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      Expanded(
                        child: filtered.isEmpty
                            ? EmptyHint(
                                _servers.isEmpty
                                    ? (context.isPersian
                                        ? 'فهرست رسمی سرورهای VPN Gate را بارگذاری کنید یا یک نشانی را دستی بیفزایید.'
                                        : 'Load the official VPN Gate server list, or add an address manually.')
                                    : (context.isPersian
                                        ? 'هیچ سرور منتشرشده‌ای با این جست‌وجو مطابقت ندارد.'
                                        : 'No published server matches this search.'),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.all(12),
                                itemCount: filtered.length,
                                itemBuilder: (context, index) =>
                                    _serverCard(context, filtered[index]),
                              ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _serverCard(BuildContext context, VpnGateServer server) {
    final formats = server.publishedFormats.map((type) => type.label).join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: CircleAvatar(
          child: Text(server.countryCode.isEmpty ? '—' : server.countryCode),
        ),
        title: Text('${server.countryName} · ${server.hostname}'),
        subtitle: Text(context.isPersian
            ? '${server.ip}\n$formats · '
                '${server.latencyMs == null ? 'تأخیر منتشر نشده' : '${server.latencyMs} میلی‌ثانیه'} · '
                '${server.activeSessions} نشست'
            : '${server.ip}\n$formats · '
                '${server.latencyMs == null ? 'latency not published' : '${server.latencyMs} ms'} · '
                '${server.activeSessions} sessions'),
        isThreeLine: true,
        trailing: FilledButton(
          onPressed: () => _showDiscoveredDialog(context, server),
          child: Text(context.t('Add')),
        ),
      ),
    );
  }

  Future<void> _showDiscoveredDialog(
    BuildContext context,
    VpnGateServer server,
  ) async {
    final name = TextEditingController();
    var type = server.openVpnConfig.isNotEmpty
        ? VpnType.openvpn
        : VpnType.softEther;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(context.t('Add VPN Gate server')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: InputDecoration(
                  labelText: context.isPersian
                      ? 'نام پروفایل (اختیاری)'
                      : 'Profile name (optional)',
                  hintText: context.isPersian
                      ? 'خودکار: VPN 1، VPN 2، …'
                      : 'Automatically: VPN 1, VPN 2, …',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<VpnType>(
                value: type,
                decoration: InputDecoration(
                  labelText:
                      context.isPersian ? 'قالب منتشرشده' : 'Published format',
                ),
                items: server.publishedFormats
                    .map((format) => DropdownMenuItem(
                          value: format,
                          child: Text(format.label),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value != null) setDialogState(() => type = value);
                },
              ),
              const SizedBox(height: 12),
              Text(
                context.isPersian
                    ? 'پروفایل حتی اگر وابستگی انتقال آن نصب نباشد ذخیره می‌شود. هنگام اتصال هرگز پروتکل دیگری بی‌صدا جایگزین نمی‌شود.'
                    : 'The profile is saved even when its transport dependency is not installed. Connect will never silently substitute another protocol.',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(context.t('Save')),
            ),
          ],
        ),
      ),
    );
    if (accepted != true || !context.mounted) return;
    await _create(
      context,
      requestedName: name.text,
      server: server.ip,
      protocol: type,
      metadata: VpnGateMetadata(
        countryCode: server.countryCode,
        countryName: server.countryName,
        publishedIp: server.ip,
        publishedFormats: server.publishedFormats,
      ),
      openvpn: type == VpnType.openvpn
          ? OpenVpnConfig(configText: server.openVpnConfig)
          : null,
      documentedCredentials: type == VpnType.openvpn &&
          RegExp(
            r'^\s*auth-user-pass(?:\s|$)',
            multiLine: true,
            caseSensitive: false,
          )
              .hasMatch(server.openVpnConfig),
    );
  }

  Future<void> _showManualDialog(BuildContext context) async {
    final name = TextEditingController();
    final server = TextEditingController();
    final openVpnConfig = TextEditingController();
    var type = VpnType.l2tpIpsec;
    var documentedDefaults = true;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(context.t('Manual VPN Gate server')),
          content: SizedBox(
            width: 430,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: server,
                  decoration: InputDecoration(
                    labelText: context.t('Server hostname or IP'),
                  ),
                ),
                TextField(
                  controller: name,
                  decoration: InputDecoration(
                    labelText: context.isPersian
                        ? 'نام پروفایل (اختیاری)'
                        : 'Profile name (optional)',
                    hintText: 'VPN 1',
                  ),
                ),
                DropdownButtonFormField<VpnType>(
                  value: type,
                  decoration: InputDecoration(
                    labelText: context.isPersian ? 'قالب' : 'Format',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: VpnType.l2tpIpsec,
                      child: Text('L2TP/IPsec'),
                    ),
                    DropdownMenuItem(
                      value: VpnType.openvpn,
                      child: Text('OpenVPN (config required later)'),
                    ),
                    DropdownMenuItem(
                      value: VpnType.softEther,
                      child: Text('SoftEther VPN'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => type = value);
                  },
                ),
                if (type == VpnType.openvpn)
                  TextField(
                    controller: openVpnConfig,
                    minLines: 3,
                    maxLines: 7,
                    decoration: InputDecoration(
                      labelText: context.isPersian
                          ? 'پیکربندی منتشرشدهٔ OpenVPN'
                          : 'Published OpenVPN configuration',
                      hintText: context.isPersian
                          ? 'محتوای ‎.ovpn ارائه‌شده توسط سرور را جای‌گذاری کنید'
                          : 'Paste the server-provided .ovpn content',
                    ),
                  ),
                if (type == VpnType.l2tpIpsec)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: documentedDefaults,
                    onChanged: (value) => setDialogState(
                      () => documentedDefaults = value ?? false,
                    ),
                    title: Text(
                      context.t('Use standard VPN Gate credentials'),
                    ),
                    subtitle: Text(context.isPersian
                        ? 'نام کاربری vpn، گذرواژه vpn و IPsec PSK برابر vpn. فقط برای سروری استفاده کنید که سازگاری آن با VPN Gate مستند است.'
                        : 'Username vpn · password vpn · IPsec PSK vpn. Use only for a server documented as VPN Gate-compatible.'),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(context.t('Save')),
            ),
          ],
        ),
      ),
    );
    if (accepted != true || !context.mounted) return;
    await _create(
      context,
      requestedName: name.text,
      server: server.text.trim(),
      protocol: type,
      metadata: VpnGateMetadata(
        publishedIp: server.text.trim(),
        publishedFormats: [type],
      ),
      openvpn: type == VpnType.openvpn
          ? OpenVpnConfig(configText: openVpnConfig.text.trim())
          : null,
      documentedCredentials: type == VpnType.openvpn &&
          RegExp(
            r'^\s*auth-user-pass(?:\s|$)',
            multiLine: true,
            caseSensitive: false,
          ).hasMatch(openVpnConfig.text),
      documentedDefaults: documentedDefaults,
    );
  }

  Future<void> _create(
    BuildContext context, {
    required String requestedName,
    required String server,
    required VpnType protocol,
    required VpnGateMetadata metadata,
    OpenVpnConfig? openvpn,
    bool documentedCredentials = false,
    bool documentedDefaults = false,
  }) async {
    try {
      await context.read<ProfileRepository>().createVpnGateProfile(
            requestedName: requestedName,
            server: server,
            protocol: protocol,
            metadata: metadata,
            openvpn: openvpn,
            useDocumentedVpnGateCredentials: documentedCredentials,
            useDocumentedL2tpDefaults:
                protocol == VpnType.l2tpIpsec && documentedDefaults,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.t('VPN Gate profile saved.'))),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.isPersian
                ? 'ذخیرهٔ پروفایل ممکن نشد: $error'
                : 'Could not save profile: $error'),
          ),
        );
      }
    }
  }
}

class _SavedProfiles extends StatelessWidget {
  final ProfileRepository profiles;

  const _SavedProfiles({required this.profiles});

  @override
  Widget build(BuildContext context) {
    final items = profiles.vpnGateProfiles.toList()
      ..sort((a, b) {
        final favorite = (b.vpnGate?.favorite == true ? 1 : 0) -
            (a.vpnGate?.favorite == true ? 1 : 0);
        if (favorite != 0) return favorite;
        final aTime = a.vpnGate?.lastSuccessfulConnection;
        final bTime = b.vpnGate?.lastSuccessfulConnection;
        if (aTime == null && bTime == null) return a.name.compareTo(b.name);
        if (aTime == null) return 1;
        if (bTime == null) return -1;
        return bTime.compareTo(aTime);
      });
    if (items.isEmpty) {
      return EmptyHint(context.isPersian
          ? 'هنوز پروفایل VPN Gate ندارید. یک سرور منتشرشده پیدا کنید یا سروری را دستی بیفزایید.'
          : 'No VPN Gate profiles yet. Discover a published server or add one manually.');
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final profile = items[index];
        return Card(
          child: ListTile(
            leading: IconButton(
              icon: Icon(
                profile.vpnGate?.favorite == true
                    ? Icons.star_rounded
                    : Icons.star_border_rounded,
              ),
              onPressed: () => profiles.addOrUpdate(
                profile.copyWith(
                  vpnGate: profile.vpnGate?.copyWith(
                    favorite: profile.vpnGate?.favorite != true,
                  ),
                ),
              ),
            ),
            title: Text(profile.name),
            subtitle: Text(context.isPersian
                ? '${profile.vpnType.label} · ${profile.server}\n'
                    'آخرین موفقیت: ${profile.vpnGate?.lastSuccessfulConnection?.toLocal() ?? 'هرگز'}'
                : '${profile.vpnType.label} · ${profile.server}\n'
                    'Last success: ${profile.vpnGate?.lastSuccessfulConnection?.toLocal() ?? 'never'}'),
            isThreeLine: true,
            trailing: PopupMenuButton<String>(
              onSelected: (action) async {
                switch (action) {
                  case 'connect':
                    await context.read<ConnectionController>().connect(profile);
                  case 'edit':
                    await showDialog<void>(
                      context: context,
                      builder: (_) => ProfileEditorDialog(
                        repository: profiles,
                        profile: profile,
                      ),
                    );
                  case 'duplicate':
                    await profiles.duplicate(profile.id);
                  case 'default':
                    await profiles.setDefault(profile.id);
                  case 'delete':
                    await profiles.remove(profile.id);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'connect',
                  child: Text(context.t('Connect')),
                ),
                PopupMenuItem(
                  value: 'edit',
                  child: Text(context.t('Rename / edit address')),
                ),
                PopupMenuItem(
                  value: 'duplicate',
                  child: Text(context.t('Duplicate')),
                ),
                PopupMenuItem(
                  value: 'default',
                  child: Text(context.t('Set default')),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(context.t('Delete')),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
