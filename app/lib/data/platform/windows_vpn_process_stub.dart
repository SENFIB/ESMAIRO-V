/// Non-Windows fallback. Keeping this API identical lets the shared bridge use
/// the process transport without importing dart:io on web builds.
class VpnProcessException implements Exception {
  final String message;
  const VpnProcessException(this.message);
  @override
  String toString() => message;
}

class WindowsVpnProcess {
  static bool get isSupported => false;

  Stream<Map<String, dynamic>> get stateStream => const Stream.empty();
  Stream<Map<String, dynamic>> get statsStream => const Stream.empty();

  Future<void> connect(String requestJson) async =>
      throw UnsupportedError('Windows native process transport is unavailable');
  Future<void> disconnect() async {}
  Future<void> reconnectLast() async =>
      throw UnsupportedError('No Windows native connection is available');
  Future<List<dynamic>> listApps() async =>
      throw UnsupportedError('Installed-application listing requires Windows');
  Future<String> getRouteTable() async =>
      throw UnsupportedError('Route inspection requires Windows');
  Future<Map<dynamic, dynamic>> getDnsStatus() async =>
      throw UnsupportedError('DNS inspection requires Windows');
  Future<void> simulateNetworkChange() async =>
      throw UnsupportedError('Network-change handling requires Windows');
  void dispose() {}
}
