import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/app/localization.dart';
import 'package:esmairo_v/core/engine/vpn_error.dart';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/core/models/split_rule.dart';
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
    final connectable = profiles.profiles.isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: Text(context.t('Dashboard'))),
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
                  Text(context.t(state.status.label),
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(fontWeight: FontWeight.bold, color: statusColor)),
                  const SizedBox(height: 4),
                  Text(
                    state.errorCode == null && state.errorMessage == null
                        ? (state.serverName ?? context.t('No active connection'))
                        : localizedVpnErrorMessage(
                            state.errorCode,
                            state.errorMessage,
                            persian: context.isPersian,
                          ),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      icon: Icon(state.status.isConnected
                          ? Icons.stop_rounded
                          : Icons.power_settings_new_rounded),
                      label: Text(context.t(
                        state.status.isConnected ? 'Disconnect' : 'Connect',
                      )),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: state.status.isConnected ? Colors.redAccent : null,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      onPressed: !connectable || state.status.isBusy
                          ? null
                          : () {
                              if (state.status.isConnected) {
                                conn.disconnect();
                              } else {
                                final p = profiles.defaultProfile;
                                if (p != null) conn.connect(p);
                              }
                            },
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
            childAspectRatio: 2.4,
            children: [
              _StatTile(
                label: context.t('Public IP'),
                value: state.publicIp ?? '—',
              ),
              _StatTile(
                label: context.t('Server'),
                value: state.serverName ?? '—',
              ),
              _StatTile(
                label: context.t('Protocol'),
                value: state.activeProtocol ?? '—',
              ),
              _StatTile(
                label: context.t('Uptime'),
                value: _formatDuration(state.uptime),
              ),
              _StatTile(
                label: context.t('↓ Download'),
                value: _formatSpeed(stats.rxSpeedBps),
              ),
              _StatTile(
                label: context.t('↑ Upload'),
                value: _formatSpeed(stats.txSpeedBps),
              ),
              _StatTile(
                label: context.t('Data used'),
                value: _formatBytes(stats.rxTotalBytes + stats.txTotalBytes),
              ),
              _StatTile(
                label: context.t('Tunnel mode'),
                value: state.tunnelMode == null
                    ? '—'
                    : context.t(state.tunnelMode!.label),
              ),
              _StatTile(
                label: context.t('Profiles'),
                value: '${profiles.profiles.length}',
              ),
            ],
          ),

          const SizedBox(height: 16),
          if (!connectable)
            EmptyHint(
              context.t(
                'No VPN profiles yet. Add one from the Connections tab.',
              ),
            ),
        ],
      ),
    );
  }

  Color _statusColor(ConnectionStatus s) {
    switch (s) {
      case ConnectionStatus.connected:
        return Colors.green;
      case ConnectionStatus.initializing:
      case ConnectionStatus.waitingForPermission:
      case ConnectionStatus.connecting:
      case ConnectionStatus.authenticating:
      case ConnectionStatus.establishingTunnel:
      case ConnectionStatus.reconnecting:
      case ConnectionStatus.disconnecting:
        return Colors.orange;
      case ConnectionStatus.failed:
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
    final color = status == ConnectionStatus.connected
        ? Colors.green
        : status == ConnectionStatus.failed
            ? Colors.red
            : status == ConnectionStatus.disconnected
                ? Colors.grey
                : Colors.orange;
    return SizedBox(
      width: 96,
      height: 96,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CircularProgressIndicator(
            value: status == ConnectionStatus.connected
                ? 1
                : status == ConnectionStatus.disconnected ||
                        status == ConnectionStatus.failed
                    ? 0
                    : null,
            strokeWidth: 8,
            color: color,
            backgroundColor: color.withOpacity(0.2),
          ),
          Icon(
            status == ConnectionStatus.connected
                ? Icons.shield_rounded
                : status == ConnectionStatus.failed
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
        border: Border.all(color: Theme.of(context).dividerColor.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label.toUpperCase(),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).hintColor)),
          const SizedBox(height: 4),
          Text(value, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
