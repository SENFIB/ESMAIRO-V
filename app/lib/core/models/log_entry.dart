export 'connection_state.dart' show ConnectionStatus;

enum LogLevel { info, success, warning, error }

extension LogLevelX on LogLevel {
  String get label {
    switch (this) {
      case LogLevel.info:
        return 'INFO';
      case LogLevel.success:
        return 'OK';
      case LogLevel.warning:
        return 'WARN';
      case LogLevel.error:
        return 'ERROR';
    }
  }
}

enum LogCategory { connection, tunnel, rule, dns, route, system }

/// A single, sanitized log line. Secrets are never placed in [message].
class LogEntry {
  final DateTime time;
  final LogLevel level;
  final LogCategory category;
  final String message;

  LogEntry({
    required this.level,
    required this.category,
    required String message,
    DateTime? time,
  })  : message = sanitizeLogMessage(message),
        time = time ?? DateTime.now();

  String get line {
    final t = '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}';
    return '[$t] ${level.label} ${category.name.toUpperCase()}: $message';
  }

  /// Localizes the presentation without changing the canonical message stored
  /// in preferences or exported diagnostics. The translator is supplied by the
  /// UI layer, keeping this model independent of Flutter localization.
  String localizedLine(
    String Function(String) translate, [
    String Function(String)? errorTranslator,
  ]) {
    final t = '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}';
    final localizedMessage = level == LogLevel.error && errorTranslator != null
        ? errorTranslator(message)
        : translate(message);
    return '[$t] ${translate(level.label)} ${translate(category.name)}: '
        '$localizedMessage';
  }

  Map<String, dynamic> toJson() => {
        'time': time.toIso8601String(),
        'level': level.name,
        'category': category.name,
        'message': message,
      };

  factory LogEntry.fromJson(Map<String, dynamic> j) => LogEntry(
        time: DateTime.parse(j['time'] as String),
        level: LogLevel.values.firstWhere((e) => e.name == j['level']),
        category: LogCategory.values.firstWhere((e) => e.name == j['category']),
        message: j['message'] as String,
      );
}

/// Removes common key/password assignments before a native error or user
/// supplied message is persisted. Unknown text is retained for diagnostics.
String sanitizeLogMessage(String message) {
  // Match both native `key=value` diagnostics and JSON-like `"key": "value"`
  // fragments. Quoted values may contain spaces; unquoted values end at the
  // same delimiters as the original sanitizer.
  final assignment = RegExp(
    r'''(["']?(?:private|pre[-_ ]?shared|tls|password|psk)(?:[_ -]?key)?["']?\s*[:=]\s*)("[^"]*"|'[^']*'|[^\s,;]+)''',
    caseSensitive: false,
  );
  return message.replaceAllMapped(
    assignment,
    (match) => '${match.group(1)}••••',
  );
}

/// Helper: mask a private key / password so it never lands in logs.
String maskSecret(String? value) {
  if (value == null || value.isEmpty) return '(none)';
  if (value.length <= 4) return '••••';
  return '${value.substring(0, 2)}••••${value.substring(value.length - 2)}';
}
