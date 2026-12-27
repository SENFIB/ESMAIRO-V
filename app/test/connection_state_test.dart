import 'package:flutter_test/flutter_test.dart';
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
