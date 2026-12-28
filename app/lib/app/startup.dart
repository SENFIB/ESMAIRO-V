import 'dart:async';
import 'dart:io';

class StartupIssue {
  final String component;
  final bool timedOut;
  final String messageFa;
  final String messageEn;

  const StartupIssue({
    required this.component,
    required this.timedOut,
    required this.messageFa,
    required this.messageEn,
  });

  String messageFor(String languageCode) =>
      languageCode == 'fa' ? messageFa : messageEn;
}

class StartupDiagnostics {
  StartupDiagnostics._();

  static final String path =
      '${Directory.systemTemp.path}${Platform.pathSeparator}esmairo-v-startup.log';
  static Future<void> _writeQueue = Future<void>.value();

  static Future<void> reset() async {
    try {
      await File(path).writeAsString(
        '${DateTime.now().toUtc().toIso8601String()} startup begin\n',
        flush: true,
      );
    } catch (_) {
      // Diagnostics must never become a startup dependency.
    }
  }

  static void record(String component, String outcome, {String? detail}) {
    final safeComponent = _safe(component);
    final safeOutcome = _safe(outcome);
    final safeDetail = detail == null ? '' : ' detail=${_safe(detail)}';
    final line =
        '${DateTime.now().toUtc().toIso8601String()} component=$safeComponent outcome=$safeOutcome$safeDetail\n';
    _writeQueue = _writeQueue.catchError((_) {}).then((_) async {
      try {
        await File(path).writeAsString(line, mode: FileMode.append, flush: true);
      } catch (_) {
        // A missing/unwritable temporary directory must not block the UI.
      }
    });
  }

  static String _safe(String value) {
    final sanitized = value.replaceAll(RegExp(r'[^A-Za-z0-9_.:-]'), '_');
    return sanitized.substring(0, sanitized.length.clamp(0, 120).toInt());
  }
}

Future<StartupIssue?> runStartupStep({
  required String component,
  required Future<void> Function() operation,
  required Duration timeout,
  required String timeoutMessageFa,
  required String timeoutMessageEn,
  required String failureMessageFa,
  required String failureMessageEn,
}) async {
  StartupDiagnostics.record(component, 'started');
  try {
    await operation().timeout(timeout);
    StartupDiagnostics.record(component, 'completed');
    return null;
  } on TimeoutException {
    StartupDiagnostics.record(component, 'timeout');
    return StartupIssue(
      component: component,
      timedOut: true,
      messageFa: timeoutMessageFa,
      messageEn: timeoutMessageEn,
    );
  } catch (error) {
    StartupDiagnostics.record(
      component,
      'failed',
      detail: error.runtimeType.toString(),
    );
    return StartupIssue(
      component: component,
      timedOut: false,
      messageFa: failureMessageFa,
      messageEn: failureMessageEn,
    );
  }
}
