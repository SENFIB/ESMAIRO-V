import 'package:flutter/material.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import 'package:esmairo_v/core/engine/protocol_capability.dart';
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
    final localizations = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const AppText('VPN Connections'),
        actions: [
          const LanguageSelector(),
          IconButton(
            icon: const Icon(Icons.upload_rounded),
            tooltip: localizations.translate('import'),
            onPressed: () => _import(context, repo),
          ),
          IconButton(
            icon: const Icon(Icons.download_rounded),
            tooltip: localizations.translate('export'),
            onPressed: () => _export(context, repo),
          ),
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: localizations.translate('new connection'),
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
                final targetPlatform = VpnProtocolCapabilities.currentPlatform;
                final implemented = targetPlatform == null
                    ? VpnEngineRegistry.isImplemented(p.vpnType)
                    : VpnEngineRegistry.isImplementedOn(p.vpnType, targetPlatform);
                return Card(
                  child: ListTile(
                    leading: Icon(
                      active ? Icons.shield_rounded : Icons.shield_outlined,
                      color: active ? Colors.green : null,
                    ),
                    title: Row(
                      children: [
                        Expanded(
                          child: AppText(
                            p.name,
                            translateText: false,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (p.isDefault) const Pill(label: 'default', color: Colors.blue),
                      ],
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppText(
                          'profile subtitle',
                          args: {
                            'provider': localizations.translate(p.provider.label),
                            'type': localizations.translate(p.vpnType.protocolId),
                            'server': p.server,
                          },
                        ),
                        if (!implemented)
                          AppText(
                            'unsupported profile — connection is blocked',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                    trailing: PopupMenuButton<String>(
                      tooltip: localizations.translate('connection actions'),
                      onSelected: (action) {
                        if (action == 'connect') {
                          conn.connect(p);
                        } else if (action == 'edit') {
                          showDialog(
                            context: context,
                            builder: (_) => ProfileEditorDialog(repo: repo, profile: p),
                          );
                        } else if (action == 'delete') {
                          _confirmDelete(context, repo, p);
                        } else if (action == 'default') {
                          repo.setDefault(p.id);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'connect',
                          enabled: implemented,
                          child: AppText('Connect'),
                        ),
                        const PopupMenuItem(value: 'edit', child: AppText('Edit')),
                        const PopupMenuItem(
                          value: 'default',
                          child: AppText('Set as default'),
                        ),
                        const PopupMenuItem(value: 'delete', child: AppText('Delete')),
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
        title: const AppText('Delete connection?'),
        content: AppText(
          'remove "{name}" permanently?',
          args: {'name': p.name},
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const AppText('Cancel')),
          TextButton(
            onPressed: () {
              repo.remove(p.id);
              Navigator.pop(context);
            },
            child: const AppText('Delete'),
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
        title: const AppText('Exported profiles (JSON)'),
        content: SingleChildScrollView(
          child: SelectableText(json, style: const TextStyle(fontSize: 12)),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const AppText('Close'))],
      ),
    );
  }

  void _import(BuildContext context, ProfileRepository repo) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const AppText('Import profiles (JSON)'),
        content: TextField(
          controller: ctrl,
          maxLines: 6,
          decoration: InputDecoration(
            hintText: AppLocalizations.of(context).translate('paste exported json here…'),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const AppText('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const AppText('Import')),
        ],
      ),
    );
    final importText = ctrl.text.trim();
    ctrl.dispose();
    if (ok == true && importText.isNotEmpty) {
      try {
        await repo.importJson(importText);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: AppText('Imported.')));
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: AppText(
                'import failed: {error}',
                args: {'error': '$e'},
                isError: true,
              ),
            ),
          );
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
  String? _error;
  Map<String, String> _errorArgs = const {};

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
    _type = p?.vpnType ?? VpnType.wireguard;
    _provider = _providerForType(_type);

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
      title: AppText(widget.profile == null ? 'New connection' : 'Edit connection'),
      content: SizedBox(
        width: 520,
        height: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _field('Connection name', _name),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppText(
                  'vpn provider value',
                  args: {
                    'provider': AppLocalizations.of(context).translate(_provider.label),
                  },
                ),
              ),
              _field('Server name or address', _server),
              _dropdown<VpnType>(
                'VPN Type',
                _type,
                VpnType.values,
                (e) => e.protocolId,
                (v) => setState(() {
                  _type = v;
                  _provider = _providerForType(v);
                  _error = null;
                  _errorArgs = const {};
                }),
                argsOf: (e) => {
                  'protocol': AppLocalizations.of(context).translate(e.protocolId),
                },
                enabledOf: VpnEngineRegistry.isImplemented,
              ),
              if (_type != VpnType.wireguard) ...[
                _field('Username', _user),
                _field('Password', _pass, obscure: true),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                AppText(
                  _error!,
                  args: _errorArgs,
                  isError: true,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const Divider(height: 24),
              AppText('Protocol-specific settings', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              ..._protocolFields(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const AppText('Cancel')),
        FilledButton(onPressed: _save, child: const AppText('Save')),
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
      case VpnType.ikev2:
      case VpnType.l2tpIpsec:
      case VpnType.sstp:
      case VpnType.softether:
      case VpnType.v2ray:
      case VpnType.builtIn:
        final platform = VpnProtocolCapabilities.currentPlatform;
        final capability = platform == null
            ? null
            : VpnProtocolCapabilities.find(_type.protocolId, platform);
        return [
          AppText(
            capability?.blocker ??
                'This engine is not implemented. It cannot be saved as an active connection or reported as connected.',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ];
    }
  }

  Widget _field(String label, TextEditingController c, {bool obscure = false, int maxLines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          obscureText: obscure,
          maxLines: maxLines,
          decoration: InputDecoration(
            labelText: AppLocalizations.of(context).translate(label),
            border: const OutlineInputBorder(),
          ),
        ),
      );

  Widget _dropdown<T>(
    String label,
    T value,
    List<T> items,
    String Function(T) labelOf,
    ValueChanged<T> onChanged, {
    Map<String, String> Function(T)? argsOf,
    bool Function(T)? enabledOf,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<T>(
        initialValue: value,
        decoration: InputDecoration(
          labelText: AppLocalizations.of(context).translate(label),
          border: const OutlineInputBorder(),
        ),
        items: items
            .map(
              (e) => DropdownMenuItem(
                value: e,
                enabled: enabledOf?.call(e) ?? true,
                child: AppText(labelOf(e), args: argsOf?.call(e) ?? const {}),
              ),
            )
            .toList(),
        onChanged: (v) => onChanged(v as T),
      ),
    );
  }

  VpnProvider _providerForType(VpnType type) => switch (type) {
        VpnType.wireguard => VpnProvider.wireguard,
        VpnType.openvpn => VpnProvider.openvpn,
        VpnType.ikev2 => VpnProvider.ikev2,
        VpnType.l2tpIpsec => VpnProvider.l2tpIpsec,
        VpnType.sstp => VpnProvider.sstp,
        VpnType.softether => VpnProvider.softether,
        VpnType.v2ray => VpnProvider.v2ray,
        VpnType.builtIn => VpnProvider.windowsBuiltIn,
      };

  void _showError(String message, [Map<String, String> args = const {}]) {
    if (mounted) setState(() {
      _error = message;
      _errorArgs = args;
    });
  }

  Future<void> _save() async {
    final targetPlatform = VpnProtocolCapabilities.currentPlatform;
    if (!VpnEngineRegistry.isImplementedOn(_type, targetPlatform) &&
        !(targetPlatform == null && VpnEngineRegistry.isImplemented(_type))) {
      final capability = targetPlatform == null
          ? null
          : VpnProtocolCapabilities.find(_type.protocolId, targetPlatform);
      _showError(
        capability?.blocker ??
            'This engine is not implemented and cannot be connected.',
      );
      return;
    }
    final name = _name.text.trim();
    final server = _server.text.trim();
    if (name.isEmpty || server.isEmpty) {
      _showError('Connection name and server are required.');
      return;
    }

    final listenPort = int.tryParse(_wgListenPort.text.trim());
    final mtu = int.tryParse(_wgMtu.text.trim());
    final keepalive = int.tryParse(_wgKeepalive.text.trim());
    if (listenPort == null || listenPort < 0 || listenPort > 65535 ||
        mtu == null || mtu < 576 || mtu > 65535 ||
        keepalive == null || keepalive < 0 || keepalive > 65535) {
      _showError('Listen port, MTU and keepalive contain invalid values.');
      return;
    }
    if (_wgPriv.text.trim().isEmpty || _wgPub.text.trim().isEmpty ||
        _wgEndpoint.text.trim().isEmpty || _wgAllowed.text.trim().isEmpty ||
        _wgAddress.text.trim().isEmpty) {
      _showError('WireGuard keys, endpoint, Allowed IPs and tunnel address are required.');
      return;
    }

    final existing = widget.profile;
    final profile = VpnProfile(
      id: existing?.id ?? const Uuid().v4(),
      provider: _providerForType(_type),
      name: name,
      server: server,
      vpnType: _type,
      username: _user.text.trim().isEmpty ? null : _user.text.trim(),
      passwordRef: existing?.passwordRef,
      wireguard: WireGuardConfig(
        privateKey: _wgPriv.text.trim(),
        publicKey: _wgPub.text.trim(),
        endpoint: _wgEndpoint.text.trim(),
        allowedIPs: _wgAllowed.text.trim(),
        dns: _wgDns.text.trim(),
        address: _wgAddress.text.trim(),
        presharedKey: _wgPsk.text.trim(),
        listenPort: listenPort,
        mtu: mtu,
        persistentKeepalive: keepalive,
      ),
      isDefault: existing?.isDefault ?? widget.repo.profiles.isEmpty,
    );
    try {
      await widget.repo.addOrUpdate(
        profile,
        password: _pass.text.isEmpty ? null : _pass.text,
        wgPrivateKey: profile.wireguard?.privateKey,
        wgPsk: profile.wireguard?.presharedKey,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _showError('could not save the profile: {error}', {'error': '$e'});
    }
  }

}
