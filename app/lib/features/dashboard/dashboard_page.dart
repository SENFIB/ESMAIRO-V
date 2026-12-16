import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/core/engine/vpn_engine.dart';
import 'package:esmairo_v/core/models/connection_state.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/repositories/profile_repository.dart';
import 'package:esmairo_v/l10n/app_strings.dart';
import 'package:esmairo_v/shared/widgets/common.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final conn = context.watch<ConnectionController>();
    final profiles = context.watch<ProfileRepository>();
    final strings = AppStrings.of(context);
    final state = conn.state;
    final stats = conn.stats;
    final profile = profiles.defaultProfile;
    final backendAvailable = profile != null && VpnEngineRegistry.isImplemented(profile.vpnType);
    final canDisconnect = state.status.isActive;
    final canConnect = profiles.profiles.isNotEmpty && backendAvailable;
    final statusColor = _statusColor(state.status, Theme.of(context).colorScheme);
    final backendError = (state.errorMessage ?? '').toLowerCase().contains('native vpn backend');
    final statusMessage = backendError
        ? strings.text('backendUnavailable')
        : state.errorMessage ?? state.serverName ?? strings.text('noActive');
    final width = MediaQuery.of(context).size.width;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 24,
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                gradient: const LinearGradient(colors: [Color(0xFF38BDF8), Color(0xFF6366F1)]),
              ),
              child: const Icon(Icons.shield_rounded, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 11),
            Text(strings.text('dashboard'), style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: ListView(
            padding: EdgeInsets.fromLTRB(width >= 720 ? 32 : 18, 20, width >= 720 ? 32 : 18, 32),
            children: [
              _ConnectionHero(
                status: state.status,
                statusColor: statusColor,
                message: statusMessage,
                subtitle: strings.text('productSubtitle'),
                buttonLabel: canDisconnect ? strings.text('disconnect') : strings.text('connect'),
                enabled: canDisconnect || canConnect,
                onPressed: () {
                  if (canDisconnect) {
                    conn.disconnect();
                  } else if (canConnect && profile != null) {
                    conn.connect(profile);
                  }
                },
                strings: strings,
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: Text(strings.text('connectionOverview'),
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  _StatusChip(label: strings.status(state.status.name), color: statusColor),
                ],
              ),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: width >= 1050 ? 4 : width >= 620 ? 3 : 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: width < 420 ? 1.55 : 1.85,
                children: [
                  _StatTile(icon: Icons.public_rounded, label: strings.text('publicIp'), value: state.publicIp ?? '—'),
                  _StatTile(icon: Icons.dns_rounded, label: strings.text('server'), value: state.serverName ?? '—'),
                  _StatTile(icon: Icons.hub_rounded, label: strings.text('protocol'), value: state.activeProtocol ?? '—'),
                  _StatTile(icon: Icons.timer_outlined, label: strings.text('uptime'), value: _formatDuration(state.uptime)),
                  _StatTile(icon: Icons.south_rounded, label: strings.text('download'), value: _formatSpeed(stats.rxSpeedBps)),
                  _StatTile(icon: Icons.north_rounded, label: strings.text('upload'), value: _formatSpeed(stats.txSpeedBps)),
                  _StatTile(icon: Icons.data_usage_rounded, label: strings.text('dataUsed'), value: _formatBytes(stats.rxTotalBytes + stats.txTotalBytes)),
                  _StatTile(icon: Icons.alt_route_rounded, label: strings.text('tunnelMode'), value: state.tunnelMode?.name.toUpperCase() ?? '—'),
                ],
              ),
              const SizedBox(height: 18),
              if (!backendAvailable)
                _InfoBanner(
                  icon: Icons.info_outline_rounded,
                  message: strings.text('backendUnavailable'),
                ),
              if (profiles.profiles.isEmpty) ...[
                const SizedBox(height: 10),
                EmptyHint(strings.text('noProfiles')),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Color _statusColor(ConnectionStatus status, ColorScheme scheme) {
    switch (status) {
      case ConnectionStatus.connected:
        return const Color(0xFF22C55E);
      case ConnectionStatus.connecting:
      case ConnectionStatus.reconnecting:
        return const Color(0xFFF59E0B);
      case ConnectionStatus.error:
        return scheme.error;
      case ConnectionStatus.disconnected:
        return scheme.outline;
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

class _ConnectionHero extends StatelessWidget {
  const _ConnectionHero({
    required this.status,
    required this.statusColor,
    required this.message,
    required this.subtitle,
    required this.buttonLabel,
    required this.enabled,
    required this.onPressed,
    required this.strings,
  });

  final ConnectionStatus status;
  final Color statusColor;
  final String message;
  final String subtitle;
  final String buttonLabel;
  final bool enabled;
  final VoidCallback onPressed;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF172554), Color(0xFF111827), Color(0xFF151B26)]
              : const [Color(0xFFE0F2FE), Color(0xFFEDE9FE), Color(0xFFFFFFFF)],
        ),
        border: Border.all(color: scheme.outlineVariant.withOpacity(0.45)),
        boxShadow: [
          BoxShadow(color: const Color(0xFF6366F1).withOpacity(isDark ? 0.12 : 0.08), blurRadius: 28, offset: const Offset(0, 12)),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 540;
          final content = Column(
            crossAxisAlignment: compact ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              _StatusRing(status: status, color: statusColor),
              const SizedBox(height: 18),
              Text(strings.text('appName'), style: Theme.of(context).textTheme.labelLarge?.copyWith(color: scheme.primary, letterSpacing: 1.3, fontWeight: FontWeight.w800)),
              const SizedBox(height: 5),
              Text(strings.status(status.name), style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5)),
              const SizedBox(height: 7),
              Text(message, textAlign: compact ? TextAlign.center : TextAlign.start, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 14),
              Text(subtitle, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant.withOpacity(0.8))),
              const SizedBox(height: 22),
              SizedBox(
                width: compact ? double.infinity : 240,
                height: 52,
                child: FilledButton.icon(
                  onPressed: enabled ? onPressed : null,
                  icon: Icon(status.isActive ? Icons.stop_circle_outlined : Icons.shield_rounded),
                  label: Text(buttonLabel, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          );
          if (compact) return content;
          return Row(children: [Expanded(child: content), const SizedBox(width: 24), const _DecorativeShield()]);
        },
      ),
    );
  }
}

class _DecorativeShield extends StatelessWidget {
  const _DecorativeShield();
  @override
  Widget build(BuildContext context) => Container(
        width: 150,
        height: 150,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withOpacity(0.035),
          border: Border.all(color: Colors.white.withOpacity(0.08)),
        ),
        child: const Icon(Icons.shield_rounded, size: 82, color: Color(0xFF60A5FA)),
      );
}

class _StatusRing extends StatelessWidget {
  const _StatusRing({required this.status, required this.color});
  final ConnectionStatus status;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          shape: BoxShape.circle,
          border: Border.all(color: color.withOpacity(0.38), width: 1.5),
        ),
        child: Icon(
          status == ConnectionStatus.connected ? Icons.shield_rounded : Icons.shield_outlined,
          size: 31,
          color: color,
        ),
      );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(50)),
        child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12)),
      );
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withOpacity(0.48)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(icon, size: 20, color: scheme.primary),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 4),
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ]),
        ],
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.icon, required this.message});
  final IconData icon;
  final String message;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(color: scheme.errorContainer.withOpacity(0.45), borderRadius: BorderRadius.circular(18)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: scheme.onErrorContainer),
        const SizedBox(width: 12),
        Expanded(child: Text(message, style: TextStyle(color: scheme.onErrorContainer, height: 1.4))),
      ]),
    );
  }
}
