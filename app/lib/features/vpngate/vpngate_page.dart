import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
        'Public volunteer servers. Listing does not establish a VPN. '
        'VPN Gate normally uses vpn / vpn; L2TP/IPsec uses PSK vpn. '
        'WireGuard and V2Ray require separate compatible servers.')),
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
              trailing: IconButton(icon: const Icon(Icons.copy), tooltip: 'Copy IP', onPressed: () {
                Clipboard.setData(ClipboardData(text: server.ip));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('IP copied')));
              }),
            );
          });
        },
      )),
    ]),
  );
}
