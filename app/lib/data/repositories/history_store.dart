import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:esmairo_v/core/models/connection_history.dart';

/// Persistent, non-secret connection history. Profile names and canonical
/// protocol/platform identifiers are stored; credentials are never stored here.
class HistoryStore extends ChangeNotifier {
  static const String _preferencesKey = 'connectionHistory';
  static const int _maxEntries = 2000;

  final List<ConnectionHistoryEntry> _entries = <ConnectionHistoryEntry>[];
  Future<void> _writeQueue = Future<void>.value();

  List<ConnectionHistoryEntry> get entries =>
      List<ConnectionHistoryEntry>.unmodifiable(_entries);

  /// Wait until all queued SharedPreferences writes have completed. Useful for
  /// shutdown and deterministic persistence tests.
  Future<void> get idle => _writeQueue;

  Future<void> init() async {
    await _writeQueue;
    final prefs = await SharedPreferences.getInstance();
    _entries.clear();
    for (final raw in prefs.getStringList(_preferencesKey) ?? <String>[]) {
      try {
        _entries.add(ConnectionHistoryEntry.fromJson(
          Map<String, dynamic>.from(jsonDecode(raw) as Map),
        ));
      } catch (_) {
        // A corrupt row must not prevent the rest of the history from loading.
      }
    }
    _sortNewestFirst();
    await _interruptStaleSessions();
    notifyListeners();
  }

  /// Starts an in-memory session immediately and queues its durable write.
  /// The native attempt has already been authorized by ConnectionController;
  /// this method itself never emits a Connected state.
  String startSession({
    required String profileId,
    required String profileName,
    required String protocol,
    required String platform,
    DateTime? startedAt,
  }) {
    final id = const Uuid().v4();
    _entries.insert(
      0,
      ConnectionHistoryEntry(
        id: id,
        profileId: profileId,
        profileName: profileName,
        protocol: protocol,
        platform: platform,
        startedAt: startedAt ?? DateTime.now(),
        result: ConnectionHistoryResult.connecting,
      ),
    );
    _trimToLimit();
    _schedulePersist();
    notifyListeners();
    return id;
  }

  /// Records an event which did not originate from this controller, such as a
  /// native state delivered after a process restart. It never infers success.
  String recordEvent({
    required String profileId,
    required String profileName,
    required String protocol,
    required String platform,
    required ConnectionHistoryResult result,
    required DateTime startedAt,
    DateTime? endedAt,
    String? failureReason,
  }) {
    final id = const Uuid().v4();
    _entries.insert(
      0,
      ConnectionHistoryEntry(
        id: id,
        profileId: profileId,
        profileName: profileName,
        protocol: protocol,
        platform: platform,
        startedAt: startedAt,
        endedAt: endedAt,
        result: result,
        failureReason: failureReason,
      ),
    );
    _trimToLimit();
    _schedulePersist();
    notifyListeners();
    return id;
  }

  void updateSession(
    String id, {
    ConnectionHistoryResult? result,
    DateTime? endedAt,
    bool clearEndedAt = false,
    String? failureReason,
    bool clearFailureReason = false,
  }) {
    final index = _entries.indexWhere((entry) => entry.id == id);
    if (index < 0) return;
    _entries[index] = _entries[index].copyWith(
      result: result,
      endedAt: endedAt,
      clearEndedAt: clearEndedAt,
      failureReason: failureReason,
      clearFailureReason: clearFailureReason,
    );
    _schedulePersist();
    notifyListeners();
  }

  void finishSession(
    String id,
    ConnectionHistoryResult result, {
    DateTime? endedAt,
    String? failureReason,
  }) {
    final isFailure = result == ConnectionHistoryResult.failed ||
        result == ConnectionHistoryResult.interrupted;
    updateSession(
      id,
      result: result,
      endedAt: endedAt ?? DateTime.now(),
      failureReason: isFailure ? failureReason : null,
      clearFailureReason: !isFailure,
    );
  }

  Future<void> clear() async {
    _entries.clear();
    _schedulePersist();
    notifyListeners();
    await idle;
  }

  /// Filters canonical stored values. The History page additionally searches
  /// localized labels and translated failure reasons at the presentation layer.
  List<ConnectionHistoryEntry> filtered({
    String query = '',
    ConnectionHistoryResult? result,
    String? protocol,
    String? platform,
  }) {
    final normalizedQuery = query.trim().toLowerCase();
    final sorted = <ConnectionHistoryEntry>[..._entries]..sort(
        (a, b) => b.startedAt.compareTo(a.startedAt),
      );
    return sorted.where((entry) {
      if (result != null && entry.result != result) return false;
      if (protocol != null && entry.protocol != protocol) return false;
      if (platform != null && entry.platform != platform) return false;
      if (normalizedQuery.isEmpty) return true;
      return <String>[
        entry.profileName,
        entry.protocol,
        entry.platform,
        entry.result.name,
        entry.failureReason ?? '',
      ].any((value) => value.toLowerCase().contains(normalizedQuery));
    }).toList();
  }

  void _schedulePersist() {
    _writeQueue = _writeQueue.then((_) => _persist()).catchError((_) {
      // Keep a later edit able to persist even if one write was interrupted.
    });
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _preferencesKey,
      _entries.map((entry) => jsonEncode(entry.toJson())).toList(),
    );
  }

  void _sortNewestFirst() {
    _entries.sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }

  void _trimToLimit() {
    if (_entries.length > _maxEntries) {
      _entries.removeRange(_maxEntries, _entries.length);
    }
  }

  /// A process restart cannot prove that an active tunnel ended cleanly. Mark
  /// stale active rows as interrupted instead of leaving a false live session.
  Future<void> _interruptStaleSessions() async {
    var changed = false;
    final now = DateTime.now();
    for (var i = 0; i < _entries.length; i++) {
      final entry = _entries[i];
      if (entry.endedAt != null ||
          (entry.result != ConnectionHistoryResult.connecting &&
              entry.result != ConnectionHistoryResult.connected)) {
        continue;
      }
      final reason = entry.result == ConnectionHistoryResult.connected
          ? 'Application restarted before the session ended.'
          : 'Application restarted during a connection attempt.';
      _entries[i] = entry.copyWith(
        result: ConnectionHistoryResult.interrupted,
        endedAt: now,
        failureReason: reason,
      );
      changed = true;
    }
    if (changed) {
      _schedulePersist();
      await idle;
    }
  }
}
