import 'package:flutter_test/flutter_test.dart';
import 'package:esmairo_v/core/engine/vpn_error.dart';
import 'package:esmairo_v/core/models/connection_state.dart';

void main() {
  test('formal lifecycle accepts a verified connection path', () {
    final path = [
      ConnectionStatus.disconnected,
      ConnectionStatus.initializing,
      ConnectionStatus.waitingForPermission,
      ConnectionStatus.connecting,
      ConnectionStatus.authenticating,
      ConnectionStatus.establishingTunnel,
      ConnectionStatus.connected,
      ConnectionStatus.disconnecting,
      ConnectionStatus.disconnected,
    ];
    for (var index = 1; index < path.length; index++) {
      expect(
        ConnectionStateMachine.canTransition(path[index - 1], path[index]),
        isTrue,
        reason: '${path[index - 1]} -> ${path[index]}',
      );
    }
  });

  test('lifecycle accepts a native startup recovery failure', () {
    expect(
      ConnectionStateMachine.canTransition(
        ConnectionStatus.disconnected,
        ConnectionStatus.failed,
      ),
      isTrue,
    );
  });

  test('lifecycle accepts replay of a platform-owned reconnect', () {
    expect(
      ConnectionStateMachine.canTransition(
        ConnectionStatus.disconnected,
        ConnectionStatus.connecting,
      ),
      isTrue,
    );
    expect(
      ConnectionStateMachine.canTransition(
        ConnectionStatus.connecting,
        ConnectionStatus.reconnecting,
      ),
      isTrue,
    );
  });

  test('lifecycle accepts recovery during authentication and restoration', () {
    expect(
      ConnectionStateMachine.canTransition(
        ConnectionStatus.disconnected,
        ConnectionStatus.reconnecting,
      ),
      isTrue,
    );
    expect(
      ConnectionStateMachine.canTransition(
        ConnectionStatus.reconnecting,
        ConnectionStatus.disconnected,
      ),
      isTrue,
    );
    for (final status in [
      ConnectionStatus.authenticating,
      ConnectionStatus.establishingTunnel,
    ]) {
      expect(
        ConnectionStateMachine.canTransition(
          status,
          ConnectionStatus.reconnecting,
        ),
        isTrue,
      );
    }
  });

  test('Persian errors are localized without changing English diagnostics', () {
    expect(
      localizedVpnErrorMessage(
        VpnErrorCode.authenticationFailed,
        'OpenVPN authentication failed.',
        persian: true,
      ),
      contains('احراز هویت ناموفق بود'),
    );
    expect(
      localizedVpnErrorMessage(
        VpnErrorCode.connectionTimeout,
        'native timeout detail',
        persian: true,
      ),
      contains('زمان انتظار'),
    );
    expect(
      localizedVpnErrorMessage(
        VpnErrorCode.authenticationFailed,
        'OpenVPN authentication failed.',
        persian: false,
      ),
      'OpenVPN authentication failed.',
    );
    expect(
      localizedVpnErrorMessage(
        VpnErrorCode.unknown,
        'password=do-not-display',
        persian: true,
      ),
      isNot(contains('do-not-display')),
    );
  });

  test('lifecycle rejects UI-only success', () {
    expect(
      ConnectionStateMachine.canTransition(
        ConnectionStatus.disconnected,
        ConnectionStatus.connected,
      ),
      isFalse,
    );
  });
}
