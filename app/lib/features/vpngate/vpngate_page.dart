import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:esmairo_v/data/repositories/connection_controller.dart';
import 'package:esmairo_v/data/vpngate/vpngate_service.dart';

class VpnGatePage extends StatefulWidget {
  const VpnGatePage({super.key});
  @override
  State<VpnGatePage> createState() => _VpnGatePageState();
}

class _VpnGatePageState extends State<VpnGatePage> {
  late Future<List<VpnGateServer>> servers;
  @override
  void initState() {
    super.initState();
    servers = VpnGateService().fetch();
  }
  void refresh() => setState(() => servers = VpnGateService().fetch());

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('VPN Gate'), actions: [
      IconButton(onPressed: refresh, icon: const Icon(Icons.refresh), tooltip: 'Refresh'),
    ]),
    body: Column(children: [
      const Padding(padding: EdgeInsets.all(12), child: Text(
        'Android: tap a server to try OpenVPN. Public volunteers may log traffic. '
        'VPN Gate on Windows and V2Ray are not implemented. No kill switch.')),
      Consumer<ConnectionController>(builder: (context, conn, _) => ListTile(
        title: Text('Status: ${conn.state.status.name}'),
        subtitle: Text(conn.state.errorMessage ?? conn.state.serverName ?? 'Not connected'),
        trailing: conn.isConnected ? TextButton(onPressed: conn.disconnect, child: const Text('Disconnect')) : null,
      )),
      Expanded(child: FutureBuilder<List<VpnGateServer>>(
        future: servers,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Center(child: Text('Unable to load VPN Gate list. Check connectivity and retry.'));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final items = snapshot.data!;
          if (items.isEmpty) return const Center(child: Text('No servers returned.'));
          return ListView.builder(itemCount: items.length, itemBuilder: (context, index) {
            final server = items[index];
            return ListTile(
              title: Text('${server.country} · ${server.ip}'),
              subtitle: Text('${server.host} · ping ${server.ping ?? "?"} ms'),
              trailing: const Icon(Icons.power_settings_new),
              enabled: server.openVpnConfig != null && server.openVpnConfig!.isNotEmpty,
              onTap: () => context.read<ConnectionController>().connectVpnGate(server),
            );
          });
        },
      )),
    ]),
  );
}
