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
    required this.message,
    DateTime? time,
  }) : time = time ?? DateTime.now();

  String get line {
    final t = '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}';
    return '[$t] ${level.label} ${category.name.toUpperCase()}: $message';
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

/// Redacts credential-shaped values before a message reaches persistent logs.
///
/// Call sites must still avoid logging secrets in the first place. This is a
/// final defence for errors returned by platform APIs and imported profiles.
String sanitizeLogMessage(String message) {
  var sanitized = message;
  final authorization = RegExp(
    r'\b(?:authorization\s*[:=]\s*)?(bearer|basic)\s+[a-z0-9._~+/=-]+',
    caseSensitive: false,
  );
  final credential = RegExp(
    r'\b(password|passwd|pwd|psk|pre[-_ ]?shared[-_ ]?key|private[-_ ]?key|token|secret|authorization)\b\s*[:=]\s*([^\s,;]+)',
    caseSensitive: false,
  );
  final privateKey = RegExp(
    r'-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----.*?-----END (?:RSA |EC |OPENSSH )?PRIVATE KEY-----',
    caseSensitive: false,
    dotAll: true,
  );
  sanitized = sanitized.replaceAll(authorization, '[REDACTED AUTHORIZATION]');
  sanitized = sanitized.replaceAllMapped(
    credential,
    (match) => '${match.group(1)}=[REDACTED]',
  );
  sanitized = sanitized.replaceAll(privateKey, '[REDACTED PRIVATE KEY]');
  return sanitized;
}

/// Helper: mask a private key / password so it never lands in logs.
String maskSecret(String? value) {
  if (value == null || value.isEmpty) return '(none)';
  if (value.length <= 4) return '••••';
  return '${value.substring(0, 2)}••••${value.substring(value.length - 2)}';
}
