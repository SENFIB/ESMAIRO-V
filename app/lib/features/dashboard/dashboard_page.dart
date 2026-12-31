import 'package:flutter/material.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/core/engine/protocol_capability.dart';
import 'package:esmairo_v/core/engine/vpn_engine.dart';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/shared/widgets/common.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final conn = context.watch<ConnectionController>();
    final profiles = context.watch<ProfileRepository>();
    final state = conn.state;
    final stats = conn.stats;

    final statusColor = _statusColor(state.status);
    final defaultProfile = profiles.defaultProfile;
    final targetPlatform = VpnProtocolCapabilities.currentPlatform;
    final engineAvailable = defaultProfile == null
        ? false
        : targetPlatform == null
            ? VpnEngineRegistry.isImplemented(defaultProfile.vpnType)
            : VpnEngineRegistry.isImplementedOn(
                defaultProfile.vpnType,
                targetPlatform,
              );
    final connectable = engineAvailable;
    final hasProfiles = profiles.profiles.isNotEmpty;
    final canDisconnect = state.status.canDisconnect;
    final localizations = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const AppText('Dashboard'),
        actions: const [LanguageSelector()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Hero connect card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  _StatusRing(status: state.status),
                  const SizedBox(height: 16),
                  AppText(state.status.label,
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(fontWeight: FontWeight.bold, color: statusColor)),
                  const SizedBox(height: 4),
                  AppText(
                    state.errorMessage ?? (state.serverName ?? 'No active connection'),
                    translateText: state.errorMessage != null || state.serverName == null,
                    isError: state.errorMessage != null,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      icon: Icon(canDisconnect ? Icons.stop_rounded : Icons.power_settings_new_rounded),
                      label: AppText(canDisconnect ? 'Disconnect' : 'Connect'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: canDisconnect ? Colors.redAccent : null,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      onPressed: (connectable || canDisconnect)
                          ? () {
                              if (canDisconnect) {
                                conn.disconnect();
                              } else if (defaultProfile != null) {
                                conn.connect(defaultProfile);
                              }
                            }
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Stats grid
          GridView.count(
            crossAxisCount: MediaQuery.of(context).size.width >= 720 ? 3 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: MediaQuery.of(context).size.width >= 720 ? 2.4 : 1.35,
            children: [
              _StatTile(
                label: 'Public IP',
                value: state.publicIp ?? localizations.translate('not measured'),
              ),
              _StatTile(label: 'Server', value: state.serverName ?? '—'),
              _StatTile(
                label: 'Protocol',
                value: state.activeProtocol == null
                    ? '—'
                    : localizations.translate(state.activeProtocol!),
              ),
              _StatTile(
                label: 'Uptime',
                value: localizations.translate(_formatDuration(state.uptime)),
              ),
              _StatTile(label: '↓ Download', value: _formatSpeed(stats.rxSpeedBps)),
              _StatTile(label: '↑ Upload', value: _formatSpeed(stats.txSpeedBps)),
              _StatTile(label: 'Data used', value: _formatBytes(stats.rxTotalBytes + stats.txTotalBytes)),
              _StatTile(
                label: 'Tunnel mode',
                value: state.tunnelMode == null
                    ? '—'
                    : localizations.translate(state.tunnelMode!.name),
              ),
              _StatTile(label: 'Profiles', value: '${profiles.profiles.length}'),
            ],
          ),

          const SizedBox(height: 16),
          if (!hasProfiles)
            const EmptyHint('No VPN profiles yet. Add one from the Connections tab.'),
          if (defaultProfile != null && !engineAvailable && !canDisconnect) ...[
            const SizedBox(height: 12),
            AppText(
              'configuration saved — connection is blocked',
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Color _statusColor(ConnectionStatus s) {
    switch (s) {
      case ConnectionStatus.connected:
        return Colors.green;
      case ConnectionStatus.connecting:
      case ConnectionStatus.reconnecting:
        return Colors.orange;
      case ConnectionStatus.error:
        return Colors.red;
      case ConnectionStatus.disconnected:
        return Colors.grey;
    }
  }

  String _formatDuration(Duration? d) {
    if (d == null) return '—';
    final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }

  String _formatSpeed(double bps) {
    if (bps >= 1 << 20) return '${(bps / (1 << 20)).toStringAsFixed(1)} MB/s';
    if (bps >= 1 << 10) return '${(bps / (1 << 10)).toStringAsFixed(1)} KB/s';
    return '${bps.toStringAsFixed(0)} B/s';
  }

  String _formatBytes(int b) {
    if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(2)} GB';
    if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
    if (b >= 1 << 10) return '${(b / (1 << 10)).toStringAsFixed(1)} KB';
    return '$b B';
  }
}

class _StatusRing extends StatelessWidget {
  final ConnectionStatus status;
  const _StatusRing({required this.status});

  @override
  Widget build(BuildContext context) {
    final color = {
      ConnectionStatus.connected: Colors.green,
      ConnectionStatus.connecting: Colors.orange,
      ConnectionStatus.reconnecting: Colors.orange,
      ConnectionStatus.error: Colors.red,
      ConnectionStatus.disconnected: Colors.grey,
    }[status]!;
    return SizedBox(
      width: 96,
      height: 96,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CircularProgressIndicator(
            value: status == ConnectionStatus.connected ? 1 : null,
            strokeWidth: 8,
            color: color,
            backgroundColor: color.withValues(alpha: 0.2),
          ),
          Icon(
            status == ConnectionStatus.connected
                ? Icons.shield_rounded
                : status == ConnectionStatus.error
                    ? Icons.error_outline_rounded
                    : Icons.shield_outlined,
            size: 40,
            color: color,
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  const _StatTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AppText(label.toUpperCase(),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).hintColor)),
          const SizedBox(height: 4),
          AppText(
            value,
            translateText: false,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
