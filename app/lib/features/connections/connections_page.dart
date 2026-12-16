import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/core/engine/vpn_engine.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/data/storage/secure_storage.dart';
import 'package:esmairo_v/shared/widgets/common.dart';
import 'package:esmairo_v/l10n/app_strings.dart';

class ConnectionsPage extends StatelessWidget {
  const ConnectionsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<ProfileRepository>();
    final conn = context.watch<ConnectionController>();
    final strings = AppStrings.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.text('vpnConnections')),
        actions: [
          IconButton(
            icon: const Icon(Icons.upload_rounded),
            tooltip: strings.text('import'),
            onPressed: () => _import(context, repo),
          ),
          IconButton(
            icon: const Icon(Icons.download_rounded),
            tooltip: strings.text('export'),
            onPressed: () => _export(context, repo),
          ),
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: strings.text('newConnection'),
            onPressed: () => showDialog(
              context: context,
              builder: (_) => ProfileEditorDialog(repo: repo),
            ),
          ),
        ],
      ),
      body: repo.profiles.isEmpty
          ? EmptyHint(strings.text('noConnections'))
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
                        if (p.isDefault) Pill(label: strings.text('default'), color: Colors.blue),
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
        title: Text(AppStrings.of(context).text('deleteConnection')),
        content: Text('${AppStrings.of(context).text('removeConfirm')}\n${p.name}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(AppStrings.of(context).text('cancel'))),
          TextButton(
            onPressed: () {
              repo.remove(p.id);
              Navigator.pop(context);
            },
            child: Text(AppStrings.of(context).text('delete')),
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
        title: Text('${AppStrings.of(context).text('export')} profiles (JSON)'),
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
        title: Text(AppStrings.of(context).text('importProfiles')),
        content: TextField(
          controller: ctrl,
          maxLines: 6,
          decoration: InputDecoration(hintText: AppStrings.of(context).text('pasteJson')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppStrings.of(context).text('cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(AppStrings.of(context).text('import'))),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      try {
        await repo.importJson(ctrl.text.trim());
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).text('imported'))));
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppStrings.of(context).text('importFailed')}: $e')));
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
  late final TextEditingController _windowsPsk;

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    _name = TextEditingController(text: p?.name ?? '');
    _server = TextEditingController(text: p?.server ?? '');
    _user = TextEditingController(text: p?.username ?? '');
    _pass = TextEditingController();
    // Preserve the existing profile's protocol/provider when editing. Resetting
    // these to OpenVPN made a saved profile silently change type on Save.
    _provider = p?.provider ?? VpnProvider.openvpn;
    _type = p?.vpnType ?? VpnType.openvpn;

    _wgPriv = TextEditingController(text: p?.wireguard?.privateKey ?? '');
    _wgPub = TextEditingController(text: p?.wireguard?.publicKey ?? '');
    _wgEndpoint = TextEditingController(text: p?.wireguard?.endpoint ?? '');
    _wgAllowed = TextEditingController(text: p?.wireguard?.allowedIPs ?? '0.0.0.0/0, ::/0');
    _wgDns = TextEditingController(text: p?.wireguard?.dns ?? '1.1.1.1');
    _wgKeepalive = TextEditingController(text: '${p?.wireguard?.persistentKeepalive ?? 25}');

    _ovpnConfig = TextEditingController(text: p?.openvpn?.configText ?? '');
    _ovpnCa = TextEditingController(text: p?.openvpn?.caCert ?? '');
    _ovpnCert = TextEditingController(text: p?.openvpn?.clientCert ?? '');
    _ovpnKey = TextEditingController(text: p?.openvpn?.tlsKey ?? '');

    _ikeServer = TextEditingController(text: p?.ikev2?.server ?? '');
    _ikeAuth = TextEditingController(text: p?.ikev2?.authType ?? 'eap-mschapv2');
    _ikeIdentity = TextEditingController(text: p?.ikev2?.eapIdentity ?? '');
    _ikePsk = TextEditingController(text: p?.ikev2?.psk ?? '');
    _windowsPsk = TextEditingController();
  }

  @override
  void dispose() {
    for (final c in [
      _name, _server, _user, _pass, _wgPriv, _wgPub, _wgEndpoint, _wgAllowed,
      _wgDns, _wgKeepalive, _ovpnConfig, _ovpnCa, _ovpnCert, _ovpnKey,
      _ikeServer, _ikeAuth, _ikeIdentity, _ikePsk, _windowsPsk,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return AlertDialog(
      title: Text(widget.profile == null ? strings.text('newConnection') : strings.text('editConnection')),
      content: SizedBox(
        width: 520,
        height: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _field(strings.text('profileName'), _name),
              _dropdown<VpnProvider>('VPN Provider', _provider,
                  Platform.isWindows
                      ? const [VpnProvider.windowsBuiltIn, VpnProvider.openvpn]
                      : const [VpnProvider.openvpn],
                  (e) => e.label, (v) => setState(() {
                    _provider = v;
                    if (v == VpnProvider.windowsBuiltIn) _type = VpnType.windowsL2tp;
                    if (v == VpnProvider.openvpn) _type = VpnType.openvpn;
                  })),
              _field(strings.text('serverAddress'), _server),
              if (VpnEngineRegistry.available().isEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.info_outline),
                  title: Text(strings.text('noBackend')),
                  subtitle: Text(strings.text('engineNeeded')),
                )
              else
                _dropdown<VpnType>('VPN Type', _type,
                    _provider == VpnProvider.windowsBuiltIn
                        ? VpnEngineRegistry.available().where((type) => type.name.startsWith('windows')).toList()
                        : const [VpnType.openvpn],
                    (e) => switch (e) {
                      VpnType.windowsAutomatic => 'Automatic',
                      VpnType.windowsPptp => 'PPTP',
                      VpnType.windowsL2tp => 'L2TP/IPsec',
                      VpnType.windowsSstp => 'SSTP',
                      VpnType.windowsIkev2 => 'IKEv2',
                      _ => e.name.toUpperCase(),
                    }, (v) => setState(() => _type = v)),
              _field(strings.text('username'), _user),
              _field(strings.text('password'), _pass, obscure: true),
              const Divider(height: 24),
              Text(strings.text('protocolSettings'), style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              ..._protocolFields(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(AppStrings.of(context).text('cancel'))),
        FilledButton(onPressed: _save, child: Text(strings.text('save'))),
      ],
    );
  }

  List<Widget> _protocolFields() {
    final strings = AppStrings.of(context);
    switch (_type) {
      case VpnType.wireguard:
        return [
          _field(strings.text('privateKey'), _wgPriv),
          _field(strings.text('publicKey'), _wgPub),
          _field(strings.text('endpoint'), _wgEndpoint),
          _field(strings.text('allowedIPs'), _wgAllowed),
          _field(strings.text('dns'), _wgDns),
          _field(strings.text('keepalive'), _wgKeepalive),
        ];
      case VpnType.openvpn:
        return [
          _field(strings.text('configOvpn'), _ovpnConfig, maxLines: 4),
          _field(strings.text('caCertificate'), _ovpnCa, maxLines: 3),
          _field(strings.text('clientCertificate'), _ovpnCert, maxLines: 3),
          _field(strings.text('tlsKey'), _ovpnKey, maxLines: 3),
        ];
      case VpnType.ikev2:
        return [
          _field(strings.text('server'), _ikeServer),
          _field(strings.text('authType'), _ikeAuth),
          _field(strings.text('eapIdentity'), _ikeIdentity),
          _field(strings.text('psk'), _ikePsk, obscure: true),
        ];
      case VpnType.windowsL2tp:
        return [
          _field('L2TP/IPsec pre-shared key', _windowsPsk, obscure: true),
        ];
      case VpnType.windowsAutomatic:
      case VpnType.windowsPptp:
      case VpnType.windowsSstp:
      case VpnType.windowsIkev2:
        return [const Text('Uses the selected Windows built-in VPN protocol.')];
      case VpnType.builtIn:
        return [Text(strings.text('builtInDescription'))];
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
      case VpnType.windowsAutomatic:
      case VpnType.windowsPptp:
      case VpnType.windowsL2tp:
      case VpnType.windowsSstp:
      case VpnType.windowsIkev2:
        finalProfile = base.copyWith(
          windowsVpn: WindowsVpnConfig(
            preSharedKeyRef: _type == VpnType.windowsL2tp
                ? SecureStorage.windowsPskKey(base.id)
                : null,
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
      windowsPsk: _windowsPsk.text.trim().isEmpty ? null : _windowsPsk.text.trim(),
    );
    if (mounted) Navigator.pop(context);
  }
}
