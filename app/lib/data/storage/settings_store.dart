import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esmairo_v/core/models/log_entry.dart';
import 'package:esmairo_v/core/models/network_settings.dart';

/// Persists non-secret app state: theme, advanced network settings, and logs.
///
/// Secrets are NEVER stored here (see [SecureStorage]). Logs are sanitised before
/// insertion (no passwords / private keys).
class SettingsStore extends ChangeNotifier {
  ThemeMode _themeMode = ThemeMode.system;
  Locale _locale = const Locale('fa');
  NetworkSettings _network = const NetworkSettings();
  final List<LogEntry> _logs = [];

  ThemeMode get themeMode => _themeMode;
  Locale get locale => _locale;
  NetworkSettings get network => _network;
  List<LogEntry> get logs => List.unmodifiable(_logs);

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final language = prefs.getString('languageCode');
    if (language == 'en' || language == 'fa') {
      _locale = Locale(language!);
    }
    final theme = prefs.getString('themeMode');
    if (theme != null) {
      _themeMode = ThemeMode.values.firstWhere(
        (e) => e.name == theme,
        orElse: () => ThemeMode.system,
      );
    }
    final netJson = prefs.getString('networkSettings');
    if (netJson != null) {
      try {
        _network = NetworkSettings.fromJson(
          Map<String, dynamic>.from(_decode(netJson)),
        );
      } catch (_) {
        // keep defaults if corrupt
      }
    }
    final logsJson = prefs.getStringList('logs') ?? [];
    var redactedLegacyLog = false;
    for (final l in logsJson) {
      try {
        final entry = LogEntry.fromJson(_decode(l));
        final sanitized = sanitizeLogMessage(entry.message);
        redactedLegacyLog |= sanitized != entry.message;
        _logs.add(LogEntry(
          time: entry.time,
          level: entry.level,
          category: entry.category,
          message: sanitized,
        ));
      } catch (_) {
        // skip corrupt line
      }
    }
    if (redactedLegacyLog) await _persistLogs();
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    _persist();
    notifyListeners();
  }

  void setLocale(Locale locale) {
    if (locale.languageCode != 'fa' && locale.languageCode != 'en') return;
    _locale = Locale(locale.languageCode);
    _persist();
    notifyListeners();
  }

  void updateNetwork(NetworkSettings next) {
    _network = next;
    _persist();
    notifyListeners();
  }

  void addLog(LogEntry entry) {
    _logs.add(LogEntry(
      time: entry.time,
      level: entry.level,
      category: entry.category,
      message: sanitizeLogMessage(entry.message),
    ));
    if (_logs.length > 1000) _logs.removeAt(0);
    _persistLogs();
    notifyListeners();
  }

  void clearLogs() {
    _logs.clear();
    _persistLogs();
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('themeMode', _themeMode.name);
    await prefs.setString('languageCode', _locale.languageCode);
    await prefs.setString('networkSettings', _encode(_network.toJson()));
  }

  Future<void> _persistLogs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('logs', _logs.map((e) => _encode(e.toJson())).toList());
  }

  Map<String, dynamic> _decode(String value) =>
      Map<String, dynamic>.from(jsonDecode(value) as Map);

  String _encode(Map<String, dynamic> value) => jsonEncode(value);
}
