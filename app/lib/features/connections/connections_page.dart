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
            key: const ValueKey('new-connection'),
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
                            'configuration saved — connection is blocked',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                    trailing: PopupMenuButton<String>(
                      key: const ValueKey('connection-actions'),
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

const _protocolSettingLabels = <VpnType, Map<String, String>>{
  VpnType.openvpn: {
    'configText': 'Config (.ovpn)',
    'caCert': 'CA Certificate',
    'clientCert': 'Client Certificate',
    'tlsKey': 'TLS Key',
  },
  VpnType.ikev2: {
    'authType': 'Auth Type (certificate|eap-mschapv2|psk)',
    'eapIdentity': 'EAP Identity',
    'psk': 'Pre-shared Key',
  },
  VpnType.l2tpIpsec: {
    'presharedKey': 'Pre-shared Key',
    'ipsecGateway': 'IPsec Gateway (optional)',
  },
  VpnType.sstp: {
    'certificateThumbprint': 'Certificate Thumbprint (optional)',
  },
  VpnType.softether: {
    'hubName': 'Hub Name',
  },
  VpnType.v2ray: {
    'port': 'Port',
    'userId': 'User ID / UUID',
    'transport': 'Transport',
  },
  VpnType.builtIn: {
    'tunnelType': 'Tunnel Type',
  },
};

const _protocolSettingDefaults = <VpnType, Map<String, String>>{
  VpnType.openvpn: {
    'configText': '',
    'caCert': '',
    'clientCert': '',
    'tlsKey': '',
    'authUserPass': 'true',
  },
  VpnType.ikev2: {
    'server': '',
    'authType': 'eap-mschapv2',
    'eapIdentity': '',
    'psk': '',
  },
  VpnType.l2tpIpsec: {
    'presharedKey': '',
    'ipsecGateway': '',
  },
  VpnType.sstp: {
    'certificateThumbprint': '',
  },
  VpnType.softether: {
    'hubName': '',
  },
  VpnType.v2ray: {
    'port': '443',
    'userId': '',
    'transport': 'tcp',
  },
  VpnType.builtIn: {
    'tunnelType': 'automatic',
  },
};

const _obscureProtocolSettings = <String>{
  'configText',
  'caCert',
  'clientCert',
  'tlsKey',
  'psk',
  'presharedKey',
  'userId',
};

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

  // Each protocol keeps its own controllers while the user switches forms.
  late final Map<VpnType, Map<String, TextEditingController>> _protocolControllers;

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    _name = TextEditingController(text: p?.name ?? '');
    _server = TextEditingController(text: p?.server ?? '');
    _user = TextEditingController(text: p?.username ?? '');
    _pass = TextEditingController();
    _type = p?.vpnType ?? VpnType.wireguard;
    _provider = _type.provider;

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

    final savedSettings = p?.effectiveProtocolSettings ?? const <String, String>{};
    final platform = VpnProtocolCapabilities.currentPlatform;
    _protocolControllers = <VpnType, Map<String, TextEditingController>>{};
    for (final type in VpnType.values) {
      if (type == VpnType.wireguard) continue;
      final controllers = <String, TextEditingController>{};
      final isSavedType = p?.vpnType == type;
      for (final entry in _protocolSettingLabels[type]!.entries) {
        final hasSavedValue = isSavedType && savedSettings.containsKey(entry.key);
        // Do not migrate an existing EAP profile just because it is opened on
        // Windows. Only a new/different protocol form gets the Windows PSK
        // default; Android and legacy profiles retain their EAP default.
        final useWindowsPskDefault = type == VpnType.ikev2 &&
            entry.key == 'authType' &&
            platform == VpnPlatform.windows &&
            !isSavedType;
        controllers[entry.key] = TextEditingController(
          text: hasSavedValue
              ? savedSettings[entry.key]!
              : useWindowsPskDefault
                  ? 'psk'
                  : _protocolSettingDefaults[type]?[entry.key] ?? '',
        );
      }
      _protocolControllers[type] = controllers;
    }
  }

  @override
  void dispose() {
    for (final c in [
      _name, _server, _user, _pass, _wgPriv, _wgPub, _wgEndpoint, _wgAllowed,
      _wgDns, _wgAddress, _wgPsk, _wgListenPort, _wgMtu, _wgKeepalive,
    ]) {
      c.dispose();
    }
    for (final group in _protocolControllers.values) {
      for (final controller in group.values) {
        controller.dispose();
      }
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
              _field(
                'Connection name',
                _name,
                fieldKey: const ValueKey('profile-name'),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppText(
                  'vpn provider value',
                  args: {
                    'provider': AppLocalizations.of(context).translate(_provider.label),
                  },
                ),
              ),
              _field(
                'Server name or address',
                _server,
                fieldKey: const ValueKey('profile-server'),
              ),
              _dropdown<VpnType>(
                'VPN Type',
                _type,
                VpnType.values,
                (e) => e.protocolId,
                (v) => setState(() {
                  _type = v;
                  _provider = v.provider;
                  _error = null;
                  _errorArgs = const {};
                }),
                key: const ValueKey('protocol-selector'),
                keyOf: (e) => ValueKey('protocol-option-${e.protocolId}'),
                argsOf: (e) => {
                  'protocol': AppLocalizations.of(context).translate(e.protocolId),
                },
              ),
              if (_type != VpnType.wireguard) ...[
                _field(
                  'Username',
                  _user,
                  fieldKey: const ValueKey('profile-username'),
                ),
                _field(
                  'Password',
                  _pass,
                  obscure: true,
                  fieldKey: const ValueKey('profile-password'),
                ),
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
              KeyedSubtree(
                key: ValueKey('protocol-form-${_type.protocolId}'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _protocolFields(),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const AppText('Cancel')),
        FilledButton(
          key: const ValueKey('save-profile'),
          onPressed: _save,
          child: const AppText('Save'),
        ),
      ],
    );
  }

  List<Widget> _protocolFields() {
    if (_type == VpnType.wireguard) {
      return [
        _field('Private Key', _wgPriv, obscure: true,
            fieldKey: const ValueKey('setting-wireguard-privateKey')),
        _field('Peer Public Key', _wgPub,
            fieldKey: const ValueKey('setting-wireguard-publicKey')),
        _field('Tunnel Address (IP/prefix)', _wgAddress,
            fieldKey: const ValueKey('setting-wireguard-address')),
        _field('Endpoint (host:port)', _wgEndpoint,
            fieldKey: const ValueKey('setting-wireguard-endpoint')),
        _field('Allowed IPs', _wgAllowed,
            fieldKey: const ValueKey('setting-wireguard-allowedIPs')),
        _field('DNS', _wgDns,
            fieldKey: const ValueKey('setting-wireguard-dns')),
        _field('Pre-shared Key (optional)', _wgPsk, obscure: true,
            fieldKey: const ValueKey('setting-wireguard-presharedKey')),
        _field('Listen Port (0 = automatic)', _wgListenPort,
            fieldKey: const ValueKey('setting-wireguard-listenPort')),
        _field('MTU', _wgMtu,
            fieldKey: const ValueKey('setting-wireguard-mtu')),
        _field('Persistent Keepalive (s)', _wgKeepalive,
            fieldKey: const ValueKey('setting-wireguard-keepalive')),
      ];
    }

    final platform = VpnProtocolCapabilities.currentPlatform;
    final capability = platform == null
        ? null
        : VpnProtocolCapabilities.find(_type.protocolId, platform);
    final controllers = _protocolControllers[_type]!;
    return [
      AppText(
        'Configuration can be saved; connection is blocked because this engine is not implemented.',
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      if (capability != null) ...[
        const SizedBox(height: 4),
        AppText(
          capability.blocker,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
      if (_type == VpnType.ikev2 && platform == VpnPlatform.windows) ...[
        const SizedBox(height: 4),
        AppText(
          'Windows RAS currently supports PSK only. Existing EAP profiles are preserved, '
          'but are rejected before a native connection attempt.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
      const SizedBox(height: 8),
      for (final entry in _protocolSettingLabels[_type]!.entries)
        _field(
          entry.value,
          controllers[entry.key]!,
          // Flutter does not allow obscureText on multiline fields. Keep
          // multiline configurations/certificates editable and mask only
          // single-line secrets.
          obscure: _obscureProtocolSettings.contains(entry.key) &&
              !(entry.key == 'configText' ||
                  entry.key.contains('Cert') ||
                  entry.key == 'tlsKey'),
          maxLines: entry.key == 'configText'
              ? 4
              : entry.key.contains('Cert') || entry.key == 'tlsKey'
                  ? 3
                  : 1,
          fieldKey: ValueKey('setting-${_type.protocolId}-${entry.key}'),
        ),
    ];
  }

  Widget _field(
    String label,
    TextEditingController c, {
    bool obscure = false,
    int maxLines = 1,
    Key? fieldKey,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          key: fieldKey,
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
    Key? key,
    Key Function(T)? keyOf,
    Map<String, String> Function(T)? argsOf,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<T>(
        key: key,
        initialValue: value,
        decoration: InputDecoration(
          labelText: AppLocalizations.of(context).translate(label),
          border: const OutlineInputBorder(),
        ),
        items: items
            .map(
              (e) => DropdownMenuItem(
                key: keyOf?.call(e),
                value: e,
                child: AppText(labelOf(e), args: argsOf?.call(e) ?? const {}),
              ),
            )
            .toList(),
        onChanged: (v) {
          if (v != null) onChanged(v as T);
        },
      ),
    );
  }

  void _showError(String message, [Map<String, String> args = const {}]) {
    if (mounted) setState(() {
      _error = message;
      _errorArgs = args;
    });
  }

  Map<String, String> _currentProtocolSettings() {
    final result = <String, String>{};
    for (final entry in _protocolSettingLabels[_type]!.entries) {
      final value = _protocolControllers[_type]![entry.key]!.text;
      result[entry.key] = entry.key == 'configText' ||
              entry.key.contains('Cert') ||
              entry.key == 'tlsKey'
          ? value
          : value.trim();
    }
    return result;
  }

  Future<void> _save() async {
    final existing = widget.profile;
    final name = _name.text.trim();
    final server = _server.text.trim();
    if (name.isEmpty || server.isEmpty) {
      _showError('Connection name and server are required.');
      return;
    }

    WireGuardConfig? wireguard;
    OpenVpnConfig? openvpn;
    Ikev2Config? ikev2;
    Map<String, String> protocolSettings = const <String, String>{};

    if (_type == VpnType.wireguard) {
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
      wireguard = WireGuardConfig(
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
      );
    } else {
      protocolSettings = _currentProtocolSettings();
      switch (_type) {
        case VpnType.openvpn:
          openvpn = OpenVpnConfig(
            configText: protocolSettings['configText'] ?? '',
            caCert: protocolSettings['caCert'] ?? '',
            clientCert: protocolSettings['clientCert'] ?? '',
            tlsKey: protocolSettings['tlsKey'] ?? '',
            authUserPass: existing?.openvpn?.authUserPass ?? true,
          );
          protocolSettings['authUserPass'] = openvpn.authUserPass.toString();
          break;
        case VpnType.ikev2:
          ikev2 = Ikev2Config(
            server: server,
            authType: protocolSettings['authType'] ?? 'eap-mschapv2',
            eapIdentity: protocolSettings['eapIdentity'] ?? '',
            psk: protocolSettings['psk'] ?? '',
          );
          protocolSettings['server'] = server;
          break;
        default:
          break;
      }
    }

    final profile = VpnProfile(
      id: existing?.id ?? const Uuid().v4(),
      provider: _type.provider,
      name: name,
      server: server,
      vpnType: _type,
      username: _user.text.trim().isEmpty ? null : _user.text.trim(),
      passwordRef: existing?.passwordRef,
      wireguard: wireguard,
      openvpn: openvpn,
      ikev2: ikev2,
      protocolSettings: protocolSettings,
      isDefault: existing?.isDefault ?? widget.repo.profiles.isEmpty,
    );
    try {
      await widget.repo.addOrUpdate(
        profile,
        password: _pass.text.isEmpty ? null : _pass.text,
        wgPrivateKey: wireguard?.privateKey,
        wgPsk: wireguard?.presharedKey,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _showError('could not save the profile: {error}', {'error': '$e'});
    }
  }
}
