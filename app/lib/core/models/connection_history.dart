import 'package:uuid/uuid.dart';
import 'package:esmairo_v/core/models/log_entry.dart';

/// The canonical, persisted result of one real connection attempt or session.
/// These values are storage identifiers; the UI translates them at presentation.
enum ConnectionHistoryResult {
  connecting,
  connected,
  disconnected,
  failed,
  cancelled,
  interrupted,
}

/// One persisted VPN session. A row represents an attempt and its lifecycle,
/// rather than a fabricated event for a button press.
class ConnectionHistoryEntry {
  final String id;
  final String profileId;
  final String profileName;
  final String protocol;
  final String platform;
  final DateTime startedAt;
  final DateTime? endedAt;
  final ConnectionHistoryResult result;
  final String? failureReason;

  ConnectionHistoryEntry({
    required this.id,
    required this.profileId,
    required this.profileName,
    required this.protocol,
    required this.platform,
    required this.startedAt,
    this.endedAt,
    required this.result,
    String? failureReason,
  }) : failureReason = failureReason == null
            ? null
            : sanitizeLogMessage(failureReason);

  Duration duration([DateTime? now]) {
    final end = endedAt ?? now;
    if (end == null) return Duration.zero;
    final value = end.difference(startedAt);
    return value.isNegative ? Duration.zero : value;
  }

  ConnectionHistoryEntry copyWith({
    String? profileId,
    String? profileName,
    String? protocol,
    String? platform,
    DateTime? startedAt,
    DateTime? endedAt,
    bool clearEndedAt = false,
    ConnectionHistoryResult? result,
    String? failureReason,
    bool clearFailureReason = false,
  }) {
    return ConnectionHistoryEntry(
      id: id,
      profileId: profileId ?? this.profileId,
      profileName: profileName ?? this.profileName,
      protocol: protocol ?? this.protocol,
      platform: platform ?? this.platform,
      startedAt: startedAt ?? this.startedAt,
      endedAt: clearEndedAt ? null : endedAt ?? this.endedAt,
      result: result ?? this.result,
      failureReason: clearFailureReason
          ? null
          : failureReason ?? this.failureReason,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'profileId': profileId,
        'profileName': profileName,
        'protocol': protocol,
        'platform': platform,
        'startedAt': startedAt.toIso8601String(),
        'endedAt': endedAt?.toIso8601String(),
        'result': result.name,
        'failureReason': failureReason == null
            ? null
            : sanitizeLogMessage(failureReason!),
      };

  factory ConnectionHistoryEntry.fromJson(Map<String, dynamic> json) {
    final started = DateTime.tryParse(json['startedAt'] as String? ?? '');
    final ended = DateTime.tryParse(json['endedAt'] as String? ?? '');
    final result = ConnectionHistoryResult.values.firstWhere(
      (value) => value.name == json['result'],
      orElse: () => ConnectionHistoryResult.failed,
    );
    final reason = json['failureReason'] as String?;
    return ConnectionHistoryEntry(
      id: json['id'] as String? ?? const Uuid().v4(),
      profileId: json['profileId'] as String? ?? '',
      profileName: json['profileName'] as String? ?? '',
      protocol: json['protocol'] as String? ?? 'unknown',
      platform: json['platform'] as String? ?? 'unknown',
      startedAt: started ?? DateTime.fromMillisecondsSinceEpoch(0),
      endedAt: ended,
      result: result,
      failureReason: reason == null ? null : sanitizeLogMessage(reason),
    );
  }
}
