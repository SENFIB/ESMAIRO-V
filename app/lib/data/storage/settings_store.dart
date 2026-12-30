import 'dart:convert' as _c;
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
  String? _language; // null = system, otherwise en or fa
  NetworkSettings _network = const NetworkSettings();
  final List<LogEntry> _logs = [];

  ThemeMode get themeMode => _themeMode;
  String? get language => _language;
  Locale? get locale => _language == null ? null : Locale(_language!);
  NetworkSettings get network => _network;
  List<LogEntry> get logs => List.unmodifiable(_logs);

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final theme = prefs.getString('themeMode');
    if (theme != null) {
      _themeMode = ThemeMode.values.firstWhere(
        (e) => e.name == theme,
        orElse: () => ThemeMode.system,
      );
    }
    final language = prefs.getString('language');
    if (language == 'en' || language == 'fa') _language = language;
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
    for (final l in logsJson) {
      try {
        _logs.add(LogEntry.fromJson(_decode(l)));
      } catch (_) {
        // skip corrupt line
      }
    }
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    _persist();
    notifyListeners();
  }

  void setLanguage(String? language) {
    if (language != null && language != 'en' && language != 'fa') return;
    _language = language;
    _persist();
    notifyListeners();
  }

  void updateNetwork(NetworkSettings next) {
    _network = next;
    _persist();
    notifyListeners();
  }

  void addLog(LogEntry entry) {
    _logs.add(entry);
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
    if (_language == null) {
      await prefs.remove('language');
    } else {
      await prefs.setString('language', _language!);
    }
    await prefs.setString('networkSettings', _encode(_network.toJson()));
  }

  Future<void> _persistLogs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('logs', _logs.map((e) => _encode(e.toJson())).toList());
  }

  Map<String, dynamic> _decode(String s) {
    // Minimal JSON parse without dart:convert import clutter.
    // (Uses dart:convert under the hood via a top-level helper.)
    return _jsonDecode(s);
  }

  String _encode(Map<String, dynamic> m) => _jsonEncode(m);
}

Map<String, dynamic> _jsonDecode(String s) => Map<String, dynamic>.from(_c.jsonDecode(s));
String _jsonEncode(Map<String, dynamic> m) => _c.jsonEncode(m);
