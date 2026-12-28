import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:esmairo_v/core/engine/protocol_registry.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/shared/widgets/common.dart';

class ConnectionsPage extends StatelessWidget {
  const ConnectionsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final repository = context.watch<ProfileRepository>();
    final connection = context.watch<ConnectionController>();
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('VPN Profiles')),
        actions: [
          IconButton(
            icon: const Icon(Icons.upload_rounded),
            tooltip: context.t('Import JSON'),
            onPressed: () => _import(context, repository),
          ),
          IconButton(
            icon: const Icon(Icons.download_rounded),
            tooltip: context.t('Export JSON (secrets excluded)'),
            onPressed: () => _showText(
              context,
              'Exported profiles — secrets excluded',
              repository.exportJson(),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: context.t('New manual profile'),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => ProfileEditorDialog(repository: repository),
            ),
          ),
        ],
      ),
      body: repository.profiles.isEmpty
          ? EmptyHint(
              context.t(
                'No profiles. Add a manual profile or use VPN Gate.',
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: repository.profiles.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final profile = repository.profiles[index];
                final active = connection.state.profileId == profile.id &&
                    connection.isConnected;
                return Card(
                  child: ListTile(
                    leading: Icon(
                      profile.kind == ProfileKind.vpnGate
                          ? Icons.public_rounded
                          : Icons.shield_outlined,
                      color: active ? Colors.green : null,
                    ),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            profile.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (profile.isDefault)
                          Pill(
                            label: context.t('DEFAULT'),
                            color: Colors.blue,
                          ),
                      ],
                    ),
                    subtitle: Text(
                      '${profile.vpnType.label} · ${profile.server} · '
                      '${profile.kind == ProfileKind.vpnGate ? 'VPN Gate' : context.t('Manual')}',
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (action) => _profileAction(
                        context,
                        action,
                        profile,
                        repository,
                        connection,
                      ),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'connect',
                          child: Text(context.t('Connect')),
                        ),
                        PopupMenuItem(
                          value: 'edit',
                          child: Text(context.t('Edit')),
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
            ),
    );
  }

  Future<void> _profileAction(
    BuildContext context,
    String action,
    VpnProfile profile,
    ProfileRepository repository,
    ConnectionController connection,
  ) async {
    try {
      switch (action) {
        case 'connect':
          await connection.connect(profile);
        case 'edit':
          if (!context.mounted) return;
          await showDialog<void>(
            context: context,
            builder: (_) => ProfileEditorDialog(
              repository: repository,
              profile: profile,
            ),
          );
        case 'duplicate':
          await repository.duplicate(profile.id);
        case 'default':
          await repository.setDefault(profile.id);
        case 'delete':
          if (!context.mounted) return;
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: Text(context.t('Delete profile?')),
              content: Text(context.isPersian
                  ? 'پروفایل «${profile.name}» و اطلاعات ورود ذخیره‌شدهٔ آن حذف شود؟'
                  : 'Delete “${profile.name}” and its stored credentials?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: Text(context.t('Cancel')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(context.t('Delete')),
                ),
              ],
            ),
          );
          if (confirmed == true) await repository.remove(profile.id);
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    }
  }

  Future<void> _import(
    BuildContext context,
    ProfileRepository repository,
  ) async {
    final controller = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.t('Import profiles')),
        content: TextField(
          controller: controller,
          maxLines: 10,
          decoration: InputDecoration(
            hintText: context.t('Paste ESMAIRO V profile JSON'),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.t('Import')),
          ),
        ],
      ),
    );
    if (accepted != true || controller.text.trim().isEmpty) return;
    try {
      await repository.importJson(controller.text);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.isPersian
                ? 'ورود پروفایل ناموفق بود: $error'
                : 'Import failed: $error'),
          ),
        );
      }
    }
  }

  void _showText(BuildContext context, String title, String text) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.t(title)),
        content: SingleChildScrollView(child: SelectableText(text)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(context.t('Close')),
          ),
        ],
      ),
    );
  }
}

class ProfileEditorDialog extends StatefulWidget {
  final ProfileRepository repository;
  final VpnProfile? profile;

  const ProfileEditorDialog({
    super.key,
    required this.repository,
    this.profile,
  });

  @override
  State<ProfileEditorDialog> createState() => _ProfileEditorDialogState();
}

class _ProfileEditorDialogState extends State<ProfileEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _server;
  late final TextEditingController _port;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _psk;
  late final TextEditingController _identity;
  late final TextEditingController _wgPrivate;
  late final TextEditingController _wgAddresses;
  late final TextEditingController _wgPublic;
  late final TextEditingController _wgEndpoint;
  late final TextEditingController _wgAllowed;
  late final TextEditingController _wgDns;
  late final TextEditingController _openVpn;
  late VpnType _type;
  late String _ikeAuthType;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final profile = widget.profile;
    final platform = defaultTargetPlatform == TargetPlatform.windows
        ? VpnPlatform.windows
        : VpnPlatform.android;
    final available = VpnEngineRegistry.buildIntegrated(platform);
    _type = profile?.vpnType ??
        (available.isNotEmpty ? available.first : VpnType.ikev2);
    _ikeAuthType = profile?.ikev2?.authType ?? 'eap-mschapv2';
    _name = TextEditingController(text: profile?.name ?? '');
    _server = TextEditingController(text: profile?.server ?? '');
    _port = TextEditingController(text: profile?.port?.toString() ?? '');
    _username = TextEditingController(text: profile?.username ?? '');
    _password = TextEditingController();
    _psk = TextEditingController();
    _identity = TextEditingController(text: profile?.ikev2?.identity ?? '');
    _wgPrivate = TextEditingController();
    _wgAddresses = TextEditingController(
      text: profile?.wireguard?.addresses ?? '',
    );
    _wgPublic = TextEditingController(text: profile?.wireguard?.publicKey ?? '');
    _wgEndpoint = TextEditingController(text: profile?.wireguard?.endpoint ?? '');
    _wgAllowed = TextEditingController(
      text: profile?.wireguard?.allowedIPs ?? '0.0.0.0/0, ::/0',
    );
    _wgDns = TextEditingController(text: profile?.wireguard?.dns ?? '');
    _openVpn = TextEditingController(text: profile?.openvpn?.configText ?? '');
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _server,
      _port,
      _username,
      _password,
      _psk,
      _identity,
      _wgPrivate,
      _wgAddresses,
      _wgPublic,
      _wgEndpoint,
      _wgAllowed,
      _wgDns,
      _openVpn,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  List<VpnType> get _types {
    final platform = defaultTargetPlatform == TargetPlatform.windows
        ? VpnPlatform.windows
        : VpnPlatform.android;
    final values = VpnEngineRegistry.buildIntegrated(platform).toList();
    if (!values.contains(_type)) values.add(_type);
    return values;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(context.t(
          widget.profile == null ? 'New manual profile' : 'Edit profile',
        )),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.profile == null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.auto_awesome_rounded),
                      title: Text(context.isPersian
                          ? 'نام پروفایل به‌صورت خودکار تعیین می‌شود'
                          : 'The profile name is assigned automatically'),
                      subtitle: Text(context.isPersian
                          ? 'کمترین نام آزاد VPN 1، VPN 2 و … استفاده می‌شود. پس از ذخیره می‌توانید آن را ویرایش کنید.'
                          : 'The lowest available VPN 1, VPN 2, … name is used. You can rename it after saving.'),
                    ),
                  )
                else
                  _field('Profile name', _name),
                _field('Server hostname or IP', _server),
                _field('Port (optional)', _port, keyboard: TextInputType.number),
                DropdownButtonFormField<VpnType>(
                  value: _type,
                  decoration: InputDecoration(
                    labelText: context.t('Protocol'),
                    border: const OutlineInputBorder(),
                  ),
                  items: _types
                      .map((type) => DropdownMenuItem(
                            value: type,
                            child: Text(context.t(type.label)),
                          ))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) setState(() => _type = value);
                  },
                ),
                const SizedBox(height: 10),
                if (_type != VpnType.wireguard &&
                    (_type != VpnType.ikev2 ||
                        _ikeAuthType == 'eap-mschapv2')) ...[
                  _field('Username', _username),
                  _field(
                    context.t(widget.profile == null
                        ? 'Password'
                        : 'Password (blank keeps existing)'),
                    _password,
                    obscure: true,
                  ),
                ],
                ..._protocolFields(),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _error!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: Text(context.t('Cancel')),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(context.t(_saving ? 'Saving…' : 'Save')),
          ),
        ],
      );

  List<Widget> _protocolFields() => switch (_type) {
        VpnType.ikev2 => [
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: DropdownButtonFormField<String>(
                value: _ikeAuthType,
                decoration: InputDecoration(
                  labelText: context.t('Authentication'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem(
                    value: 'eap-mschapv2',
                    child: Text(context.t('Username and password (EAP)')),
                  ),
                  if (defaultTargetPlatform != TargetPlatform.windows ||
                      _ikeAuthType == 'psk')
                    DropdownMenuItem(
                      value: 'psk',
                      child: Text(context.t('Pre-shared key (PSK)')),
                    ),
                  if (_ikeAuthType == 'certificate')
                    DropdownMenuItem(
                      value: 'certificate',
                      child: Text(context.t('Certificate (imported profile)')),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _ikeAuthType = value);
                },
              ),
            ),
            _field('IKE identity (optional)', _identity),
            if (_ikeAuthType == 'psk')
              _field(
                widget.profile == null
                    ? 'Pre-shared key (secure storage)'
                    : 'Pre-shared key (blank keeps existing)',
                _psk,
                obscure: true,
              ),
          ],
        VpnType.l2tpIpsec => [
            _field('IPsec pre-shared key', _psk, obscure: true),
          ],
        VpnType.wireguard => [
            _field('Private key (secure storage)', _wgPrivate, obscure: true),
            _field('Interface addresses', _wgAddresses),
            _field('Peer public key', _wgPublic),
            _field('Endpoint host:port', _wgEndpoint),
            _field('Allowed IPs', _wgAllowed),
            _field('DNS', _wgDns),
          ],
        VpnType.openvpn => [
            _field('OpenVPN configuration', _openVpn, maxLines: 8),
          ],
        VpnType.sstp ||
        VpnType.softEther ||
        VpnType.pptp ||
        VpnType.legacyUnknown => const [],
      };

  Widget _field(
    String label,
    TextEditingController controller, {
    bool obscure = false,
    int maxLines = 1,
    TextInputType? keyboard,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: controller,
          obscureText: obscure,
          maxLines: maxLines,
          keyboardType: keyboard,
          decoration: InputDecoration(
            labelText: context.t(label),
            border: const OutlineInputBorder(),
          ),
        ),
      );

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final portText = _port.text.trim();
      final parsedPort = portText.isEmpty ? null : int.tryParse(portText);
      if (portText.isNotEmpty && parsedPort == null) {
        throw const ProfileRepositoryException(
          'INVALID_PORT',
          'Port must be a number between 1 and 65535.',
        );
      }
      final existing = widget.profile;
      final protocolChanged = existing != null && existing.vpnType != _type;
      if (_type == VpnType.wireguard &&
          _wgPrivate.text.isEmpty &&
          (existing == null || protocolChanged)) {
        throw const ProfileRepositoryException(
          'PRIVATE_KEY_REQUIRED',
          'A WireGuard private key is required in secure storage.',
        );
      }
      if (_type == VpnType.ikev2 &&
          _ikeAuthType == 'psk' &&
          _psk.text.isEmpty &&
          (existing == null || protocolChanged ||
              existing.ikev2?.authType != 'psk')) {
        throw const ProfileRepositoryException(
          'PSK_REQUIRED',
          'An IKEv2 pre-shared key is required in secure storage.',
        );
      }
      final openVpnNeedsPassword = _type == VpnType.openvpn &&
          RegExp(
            r'^\s*(?:--)?auth-user-pass(?:\s|$)|<auth-user-pass>',
            multiLine: true,
            caseSensitive: false,
          ).hasMatch(_openVpn.text);
      final needsPassword = _type == VpnType.l2tpIpsec ||
          _type == VpnType.sstp ||
          openVpnNeedsPassword ||
          _type == VpnType.softEther ||
          (_type == VpnType.ikev2 && _ikeAuthType == 'eap-mschapv2');
      final previouslyUsedPassword = existing != null &&
          !protocolChanged &&
          (existing.vpnType != VpnType.ikev2 ||
              existing.ikev2?.authType == 'eap-mschapv2');
      if (needsPassword &&
          _password.text.isEmpty &&
          !previouslyUsedPassword) {
        throw const ProfileRepositoryException(
          'PASSWORD_REQUIRED',
          'A password is required in secure storage.',
        );
      }
      if (_type == VpnType.l2tpIpsec &&
          _psk.text.isEmpty &&
          (existing == null || protocolChanged)) {
        throw const ProfileRepositoryException(
          'PSK_REQUIRED',
          'An IPsec pre-shared key is required in secure storage.',
        );
      }
      var profile = existing ??
          VpnProfile.create(
            name: _name.text,
            server: _server.text.trim(),
            vpnType: _type,
          );
      profile = profile.copyWith(
        name: _name.text,
        server: _server.text.trim(),
        port: parsedPort,
        clearPort: portText.isEmpty,
        vpnType: _type,
        username: _username.text.trim().isEmpty ? null : _username.text.trim(),
        clearUsername: _username.text.trim().isEmpty,
        wireguard: _type == VpnType.wireguard
            ? WireGuardConfig(
                addresses: _wgAddresses.text.trim(),
                publicKey: _wgPublic.text.trim(),
                endpoint: _wgEndpoint.text.trim(),
                allowedIPs: _wgAllowed.text.trim(),
                dns: _wgDns.text.trim(),
              )
            : null,
        clearWireguard: _type != VpnType.wireguard,
        openvpn: _type == VpnType.openvpn
            ? OpenVpnConfig(configText: _openVpn.text.trim())
            : null,
        clearOpenvpn: _type != VpnType.openvpn,
        ikev2: _type == VpnType.ikev2
            ? Ikev2Config(
                identity: _identity.text.trim(),
                authType: _ikeAuthType,
              )
            : null,
        clearIkev2: _type != VpnType.ikev2,
        l2tp: _type == VpnType.l2tpIpsec ? const L2tpConfig() : null,
        clearL2tp: _type != VpnType.l2tpIpsec,
      );
      await widget.repository.addOrUpdate(
        profile,
        password: _password.text.isEmpty ? null : _password.text,
        wgPrivateKey: _wgPrivate.text.isEmpty ? null : _wgPrivate.text,
        preSharedKey: _psk.text.isEmpty ? null : _psk.text,
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
