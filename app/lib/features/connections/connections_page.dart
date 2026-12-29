import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/core/engine/vpn_engine.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/shared/widgets/common.dart';

class ConnectionsPage extends StatelessWidget {
  const ConnectionsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<ProfileRepository>();
    final conn = context.watch<ConnectionController>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('VPN Connections'),
        actions: [
          IconButton(
            icon: const Icon(Icons.upload_rounded),
            tooltip: 'Import',
            onPressed: () => _import(context, repo),
          ),
          IconButton(
            icon: const Icon(Icons.download_rounded),
            tooltip: 'Export',
            onPressed: () => _export(context, repo),
          ),
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: 'New connection',
            onPressed: () => showDialog(
              context: context,
              builder: (_) => ProfileEditorDialog(repo: repo),
            ),
          ),
        ],
      ),
      body: repo.profiles.isEmpty
          ? const EmptyHint('No connections. Tap + to create one.')
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: repo.profiles.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, i) {
                final p = repo.profiles[i];
                final active = conn.state.serverName == p.name && conn.isConnected;
                return Card(
                  child: ListTile(
                    leading: Icon(
                      active ? Icons.shield_rounded : Icons.shield_outlined,
                      color: active ? Colors.green : null,
                    ),
                    title: Row(
                      children: [
                        Expanded(child: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                        if (p.isDefault) const Pill(label: 'DEFAULT', color: Colors.blue),
                      ],
                    ),
                    subtitle: Text('${p.provider.label} · ${p.vpnType.name.toUpperCase()} · ${p.server}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.power_settings_new_rounded),
                          onPressed: () => conn.connect(p),
                        ),
                        IconButton(
                          icon: const Icon(Icons.edit_rounded),
                          onPressed: () => showDialog(
                            context: context,
                            builder: (_) => ProfileEditorDialog(repo: repo, profile: p),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () => _confirmDelete(context, repo, p),
                        ),
                      ],
                    ),
                    onLongPress: () => repo.setDefault(p.id),
                  ),
                );
              },
            ),
    );
  }

  void _confirmDelete(BuildContext context, ProfileRepository repo, VpnProfile p) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete connection?'),
        content: Text('Remove "${p.name}" permanently?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              repo.remove(p.id);
              Navigator.pop(context);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _export(BuildContext context, ProfileRepository repo) {
    final json = repo.exportJson();
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Exported profiles (JSON)'),
        content: SingleChildScrollView(
          child: SelectableText(json, style: const TextStyle(fontSize: 12)),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
      ),
    );
  }

  void _import(BuildContext context, ProfileRepository repo) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Import profiles (JSON)'),
        content: TextField(
          controller: ctrl,
          maxLines: 6,
          decoration: const InputDecoration(hintText: 'Paste exported JSON here…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Import')),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      try {
        await repo.importJson(ctrl.text.trim());
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Imported.')));
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Import failed: $e')));
        }
      }
    }
  }
}

class ProfileEditorDialog extends StatefulWidget {
  final ProfileRepository repo;
  final VpnProfile? profile;
  const ProfileEditorDialog({super.key, required this.repo, this.profile});

  @override
  State<ProfileEditorDialog> createState() => _ProfileEditorDialogState();
}

class _ProfileEditorDialogState extends State<ProfileEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _server;
  late final TextEditingController _user;
  late final TextEditingController _pass;
  late VpnProvider _provider;
  late VpnType _type;

  // WireGuard
  late final TextEditingController _wgPriv;
  late final TextEditingController _wgPub;
  late final TextEditingController _wgEndpoint;
  late final TextEditingController _wgAllowed;
  late final TextEditingController _wgDns;
  late final TextEditingController _wgAddress;
  late final TextEditingController _wgPsk;
  late final TextEditingController _wgListenPort;
  late final TextEditingController _wgMtu;
  late final TextEditingController _wgKeepalive;

  // OpenVPN
  late final TextEditingController _ovpnConfig;
  late final TextEditingController _ovpnCa;
  late final TextEditingController _ovpnCert;
  late final TextEditingController _ovpnKey;

  // IKEv2
  late final TextEditingController _ikeServer;
  late final TextEditingController _ikeAuth;
  late final TextEditingController _ikeIdentity;
  late final TextEditingController _ikePsk;

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    _name = TextEditingController(text: p?.name ?? '');
    _server = TextEditingController(text: p?.server ?? '');
    _user = TextEditingController(text: p?.username ?? '');
    _pass = TextEditingController();
    _provider = p?.provider ?? VpnProvider.wireguard;
    _type = p != null && VpnEngineRegistry.isImplemented(p.vpnType)
        ? p.vpnType
        : VpnType.wireguard;

    _wgPriv = TextEditingController(text: p?.wireguard?.privateKey ?? '');
    _wgPub = TextEditingController(text: p?.wireguard?.publicKey ?? '');
    _wgEndpoint = TextEditingController(text: p?.wireguard?.endpoint ?? '');
    _wgAllowed = TextEditingController(text: p?.wireguard?.allowedIPs ?? '0.0.0.0/0, ::/0');
    _wgDns = TextEditingController(text: p?.wireguard?.dns ?? '1.1.1.1');
    _wgAddress = TextEditingController(text: p?.wireguard?.address ?? '10.0.0.2/24');
    _wgPsk = TextEditingController(text: p?.wireguard?.presharedKey ?? '');
    _wgListenPort = TextEditingController(text: '${p?.wireguard?.listenPort ?? 0}');
    _wgMtu = TextEditingController(text: '${p?.wireguard?.mtu ?? 1420}');
    _wgKeepalive = TextEditingController(text: '${p?.wireguard?.persistentKeepalive ?? 25}');

    _ovpnConfig = TextEditingController(text: p?.openvpn?.configText ?? '');
    _ovpnCa = TextEditingController(text: p?.openvpn?.caCert ?? '');
    _ovpnCert = TextEditingController(text: p?.openvpn?.clientCert ?? '');
    _ovpnKey = TextEditingController(text: p?.openvpn?.tlsKey ?? '');

    _ikeServer = TextEditingController(text: p?.ikev2?.server ?? '');
    _ikeAuth = TextEditingController(text: p?.ikev2?.authType ?? 'eap-mschapv2');
    _ikeIdentity = TextEditingController(text: p?.ikev2?.eapIdentity ?? '');
    _ikePsk = TextEditingController(text: p?.ikev2?.psk ?? '');
  }

  @override
  void dispose() {
    for (final c in [
      _name, _server, _user, _pass, _wgPriv, _wgPub, _wgEndpoint, _wgAllowed,
      _wgDns, _wgAddress, _wgPsk, _wgListenPort, _wgMtu, _wgKeepalive,
      _ovpnConfig, _ovpnCa, _ovpnCert, _ovpnKey,
      _ikeServer, _ikeAuth, _ikeIdentity, _ikePsk,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.profile == null ? 'New connection' : 'Edit connection'),
      content: SizedBox(
        width: 520,
        height: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _field('Connection name', _name),
              _dropdown<VpnProvider>('VPN Provider', _provider, VpnProvider.values,
                  (e) => e.label, (v) => setState(() => _provider = v)),
              _field('Server name or address', _server),
              _dropdown<VpnType>('VPN Type', _type, VpnEngineRegistry.available(),
                  (e) => e.name.toUpperCase(), (v) => setState(() {
                        _type = v;
                        _provider = switch (v) {
                          VpnType.wireguard => VpnProvider.wireguard,
                          VpnType.openvpn => VpnProvider.wireguard,
                          VpnType.ikev2 => VpnProvider.wireguard,
                          VpnType.builtIn => VpnProvider.windowsBuiltIn,
                        };
                      })),
              _field('Username', _user),
              _field('Password', _pass, obscure: true),
              const Divider(height: 24),
              Text('Protocol-specific settings', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              ..._protocolFields(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }

  List<Widget> _protocolFields() {
    switch (_type) {
      case VpnType.wireguard:
        return [
          _field('Private Key', _wgPriv, obscure: true),
          _field('Peer Public Key', _wgPub),
          _field('Tunnel Address (IP/prefix)', _wgAddress),
          _field('Endpoint (host:port)', _wgEndpoint),
          _field('Allowed IPs', _wgAllowed),
          _field('DNS', _wgDns),
          _field('Pre-shared Key (optional)', _wgPsk, obscure: true),
          _field('Listen Port (0 = automatic)', _wgListenPort),
          _field('MTU', _wgMtu),
          _field('Persistent Keepalive (s)', _wgKeepalive),
        ];
      case VpnType.openvpn:
        return [
          _field('Config (.ovpn)', _ovpnConfig, maxLines: 4),
          _field('CA Certificate', _ovpnCa, maxLines: 3),
          _field('Client Certificate', _ovpnCert, maxLines: 3),
          _field('TLS Key', _ovpnKey, maxLines: 3),
        ];
      case VpnType.ikev2:
        return [
          _field('Server', _ikeServer),
          _field('Auth Type (certificate|eap-mschapv2|psk)', _ikeAuth),
          _field('EAP Identity', _ikeIdentity),
          _field('Pre-shared Key', _ikePsk, obscure: true),
        ];
      case VpnType.builtIn:
        return [const Text('Uses the OS built-in VPN. No extra config required.')];
    }
  }

  Widget _field(String label, TextEditingController c, {bool obscure = false, int maxLines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          obscureText: obscure,
          maxLines: maxLines,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  Widget _dropdown<T>(String label, T value, List<T> items, String Function(T) labelOf,
      ValueChanged<T> onChanged) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<T>(
        value: value,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        items: items
            .map((e) => DropdownMenuItem(value: e, child: Text(labelOf(e))))
            .toList(),
        onChanged: (v) => onChanged(v as T),
      ),
    );
  }

  void _save() async {
    final base = (widget.profile ??
            VpnProfile.create(
              provider: _provider,
              name: _name.text.trim(),
              server: _server.text.trim(),
              vpnType: _type,
              username: _user.text.trim(),
            ))
        .copyWith(
      provider: _provider,
      name: _name.text.trim(),
      server: _server.text.trim(),
      vpnType: _type,
      username: _user.text.trim().isEmpty ? null : _user.text.trim(),
    );

    VpnProfile finalProfile;
    switch (_type) {
      case VpnType.wireguard:
        finalProfile = base.copyWith(
          wireguard: WireGuardConfig(
            privateKey: _wgPriv.text.trim(),
            publicKey: _wgPub.text.trim(),
            endpoint: _wgEndpoint.text.trim(),
            allowedIPs: _wgAllowed.text.trim(),
            dns: _wgDns.text.trim(),
            address: _wgAddress.text.trim(),
            presharedKey: _wgPsk.text.trim(),
            listenPort: int.tryParse(_wgListenPort.text.trim()) ?? 0,
            mtu: int.tryParse(_wgMtu.text.trim()) ?? 1420,
            persistentKeepalive: int.tryParse(_wgKeepalive.text.trim()) ?? 25,
          ),
        );
        break;
      case VpnType.openvpn:
        finalProfile = base.copyWith(
          openvpn: OpenVpnConfig(
            configText: _ovpnConfig.text.trim(),
            caCert: _ovpnCa.text.trim(),
            clientCert: _ovpnCert.text.trim(),
            tlsKey: _ovpnKey.text.trim(),
          ),
        );
        break;
      case VpnType.ikev2:
        finalProfile = base.copyWith(
          ikev2: Ikev2Config(
            server: _ikeServer.text.trim(),
            authType: _ikeAuth.text.trim(),
            eapIdentity: _ikeIdentity.text.trim(),
            psk: _ikePsk.text.trim(),
          ),
        );
        break;
      case VpnType.builtIn:
        finalProfile = base;
        break;
    }

    await widget.repo.addOrUpdate(
      finalProfile,
      password: _pass.text.isEmpty ? null : _pass.text,
    );
    if (mounted) Navigator.pop(context);
  }
}
