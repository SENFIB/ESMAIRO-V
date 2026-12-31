import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Windows native process transport.
///
/// The Go helper owns Wintun, wireguard-go, WFP and OS route/DNS changes. This
/// class only exchanges newline-delimited JSON with that helper; it never
/// manufactures a connected state. The helper is terminated by closing stdin or
/// by [dispose], which also gives it a chance to clean up its WFP session.
class WindowsVpnProcess {
  WindowsVpnProcess();

  static bool get isSupported => Platform.isWindows;

  final _stateController = StreamController<Map<String, dynamic>>.broadcast();
  final _statsController = StreamController<Map<String, dynamic>>.broadcast();
  final _pending = <int, Completer<Map<String, dynamic>>>{};
  final _stderr = <String>[];

  Process? _process;
  StreamSubscription<String>? _stdoutSubscription;
  StreamSubscription<List<int>>? _stderrSubscription;
  Future<void>? _startFuture;
  int _nextId = 1;
  bool _disposed = false;
  bool _intentionalExit = false;
  String? _lastRequestJson;

  Stream<Map<String, dynamic>> get stateStream => _stateController.stream;
  Stream<Map<String, dynamic>> get statsStream => _statsController.stream;

  Future<void> connect(String requestJson) async {
    _lastRequestJson = requestJson;
    await _ensureStarted();
    final response = await _send('connect', requestJson: requestJson);
    if (response['ok'] != true) {
      throw VpnProcessException(_errorMessage(response));
    }
    // The helper emits a separate state event only after Wintun, routes, DNS,
    // WFP and upstream socket setup have all succeeded.
  }

  Future<void> disconnect() async {
    if (_process == null) return;
    final response = await _send('disconnect');
    if (response['ok'] != true) {
      throw VpnProcessException(_errorMessage(response));
    }
  }

  Future<void> reconnectLast() async {
    final request = _lastRequestJson;
    if (request == null) {
      throw VpnProcessException('No in-memory Windows connection request is available');
    }
    await connect(request);
  }

  Future<List<dynamic>> listApps() async {
    final response = await _send('listApps');
    _throwIfError(response);
    return (response['result'] as List<dynamic>? ?? const []);
  }

  Future<String> getRouteTable() async {
    final response = await _send('getRouteTable');
    _throwIfError(response);
    return response['result'] as String? ?? '';
  }

  Future<Map<dynamic, dynamic>> getDnsStatus() async {
    final response = await _send('getDnsStatus');
    _throwIfError(response);
    return Map<dynamic, dynamic>.from(response['result'] as Map? ?? {});
  }

  Future<void> simulateNetworkChange() async {
    final response = await _send('simulateNetworkChange');
    _throwIfError(response);
  }

  Future<void> _ensureStarted() async {
    if (_disposed) throw VpnProcessException('Windows VPN transport is disposed');
    if (_process != null) return;
    if (_startFuture != null) {
      await _startFuture;
      return;
    }
    _startFuture = _start();
    try {
      await _startFuture;
    } finally {
      _startFuture = null;
    }
  }

  Future<void> _start() async {
    final helper = _findHelper();
    if (helper == null) {
      throw VpnProcessException(
        'esmairo-vpn-helper.exe was not found beside the application. '
        'Install the Windows package or set ESMAIRO_WG_HELPER.',
      );
    }
    final process = await Process.start(
      helper.path,
      const [],
      workingDirectory: helper.parent.path,
      runInShell: false,
    );
    _process = process;
    _intentionalExit = false;
    _stdoutSubscription = utf8.decoder
        .bind(process.stdout)
        .transform(const LineSplitter())
        .listen(_onOutputLine, onError: _onOutputError);
    _stderrSubscription = process.stderr.listen(
      (data) {
        final line = utf8.decode(data, allowMalformed: true).trim();
        if (line.isNotEmpty) {
          _stderr.add(line);
          if (_stderr.length > 20) _stderr.removeAt(0);
        }
      },
      onError: (_) {},
    );
    process.exitCode.then((code) {
      _onExit(code);
    });
  }

  File? _findHelper() {
    final configured = Platform.environment['ESMAIRO_WG_HELPER'];
    if (configured != null && configured.isNotEmpty) {
      final file = File(configured);
      if (file.existsSync()) return file;
    }
    final directories = <String>[
      if (Platform.resolvedExecutable.isNotEmpty)
        File(Platform.resolvedExecutable).parent.path,
      Directory.current.path,
    ];
    for (final directory in directories) {
      final candidate = File('$directory${Platform.pathSeparator}esmairo-vpn-helper.exe');
      if (candidate.existsSync()) return candidate;
    }
    return null;
  }

  Future<Map<String, dynamic>> _send(String operation, {String? requestJson}) async {
    final process = _process;
    if (process == null) throw VpnProcessException('Windows VPN helper is not running');
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    final command = <String, dynamic>{'id': id, 'op': operation};
    if (requestJson != null) command['request'] = jsonDecode(requestJson);
    try {
      process.stdin.writeln(jsonEncode(command));
      await process.stdin.flush();
      return await completer.future.timeout(
        const Duration(seconds: 45),
        onTimeout: () {
          _pending.remove(id);
          throw VpnProcessException('Windows VPN helper timed out during $operation');
        },
      );
    } on VpnProcessException {
      _pending.remove(id);
      rethrow;
    } catch (error) {
      _pending.remove(id);
      throw VpnProcessException('Windows VPN helper communication failed: $error');
    }
  }

  void _onOutputLine(String line) {
    if (line.trim().isEmpty) return;
    dynamic decoded;
    try {
      decoded = jsonDecode(line);
    } catch (_) {
      // stdout is a protocol channel. A malformed line is surfaced as an error
      // rather than being mistaken for a successful connection.
      _stateController.add({
        'status': 'error',
        'errorMessage': 'Invalid response from Windows VPN helper',
        'activeProtocol': 'wireguard',
      });
      return;
    }
    if (decoded is! Map) return;
    final message = Map<String, dynamic>.from(decoded);
    final event = message['event'] as String?;
    if (event == 'state') {
      final state = message['state'];
      if (state is! Map) {
        _stateController.add({
          'status': 'error',
          'errorMessage': 'Invalid state payload from Windows VPN helper',
          'activeProtocol': 'wireguard',
        });
        return;
      }
      _stateController.add(Map<String, dynamic>.from(state));
      return;
    }
    if (event == 'stats') {
      final stats = message['stats'];
      if (stats is Map) {
        _statsController.add(Map<String, dynamic>.from(stats));
      }
      return;
    }
    final id = (message['id'] as num?)?.toInt();
    if (id == null) return;
    final completer = _pending.remove(id);
    if (completer != null && !completer.isCompleted) completer.complete(message);
  }

  void _onOutputError(Object error) {
    _stateController.add({
      'status': 'error',
      'errorMessage': 'Windows VPN helper output stream failed: $error',
      'activeProtocol': 'wireguard',
    });
  }

  void _onExit(int code) {
    _process = null;
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(VpnProcessException('Windows VPN helper exited with code $code'));
      }
    }
    _pending.clear();
    if (!_intentionalExit && !_disposed) {
      final detail = _stderr.isEmpty ? '' : ' (${_stderr.last})';
      _stateController.add({
        'status': 'error',
        'errorMessage': 'Windows VPN helper exited with code $code$detail',
        'activeProtocol': 'wireguard',
      });
    }
  }

  void _throwIfError(Map<String, dynamic> response) {
    if (response['ok'] != true) throw VpnProcessException(_errorMessage(response));
  }

  String _errorMessage(Map<String, dynamic> response) =>
      response['error'] as String? ?? 'Windows VPN helper returned an unknown error';

  void dispose() {
    _disposed = true;
    _intentionalExit = true;
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(VpnProcessException('Windows VPN transport disposed'));
      }
    }
    _pending.clear();
    final process = _process;
    _process = null;
    _stdoutSubscription?.cancel();
    _stderrSubscription?.cancel();
    if (process != null) {
      // Closing stdin makes the Go helper leave its scan loop and run
      // engine.Close(). Give that cleanup a chance to finish instead of
      // immediately killing the process and leaving WFP/routes behind.
      unawaited(_shutdownProcess(process));
    }
    _stateController.close();
    _statsController.close();
  }

  Future<void> _shutdownProcess(Process process) async {
    try {
      await process.stdin.close();
      await process.exitCode.timeout(const Duration(seconds: 5));
    } on TimeoutException {
      process.kill();
    } catch (_) {
      // A broken pipe or an already-failed process must not prevent the
      // best-effort kill fallback.
      process.kill();
    }
  }
}

class VpnProcessException implements Exception {
  final String message;
  const VpnProcessException(this.message);
  @override
  String toString() => message;
}
