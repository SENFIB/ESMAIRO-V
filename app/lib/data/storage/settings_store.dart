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
  // English is the explicit first-run default. null remains available for the
  // existing System option and is persisted as "system" so it survives restart.
  String? _language = 'en';
  NetworkSettings _network = const NetworkSettings();
  final List<LogEntry> _logs = [];

  ThemeMode get themeMode => _themeMode;
  String? get language => _language;
  Locale get locale => _language == null
      ? WidgetsBinding.instance.platformDispatcher.locale
      : Locale(_language!);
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
    if (language == 'system') {
      _language = null;
    } else if (language == 'en' || language == 'fa' || language == 'ar') {
      _language = language;
    } else {
      // Missing or invalid values must not silently select a device language.
      _language = 'en';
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

  Future<void> setLanguage(String? language) async {
    if (language != null &&
        language != 'en' &&
        language != 'fa' &&
        language != 'ar') {
      return;
    }
    _language = language;
    notifyListeners();
    await _persist();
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
    await prefs.setString('language', _language ?? 'system');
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
