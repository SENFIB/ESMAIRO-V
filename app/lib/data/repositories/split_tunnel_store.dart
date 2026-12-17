import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esmairo_v/core/models/split_rule.dart';

/// Holds the live Split-Tunneling configuration: the active [TunnelMode] and the
/// ordered list of [SplitRule]s. Persisted locally (rules contain no secrets).
class SplitTunnelStore extends ChangeNotifier {
  TunnelMode _mode = TunnelMode.full;
  final List<SplitRule> _rules = [];

  TunnelMode get mode => _mode;
  List<SplitRule> get rules => List.unmodifiable(_rules);

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final mode = prefs.getString('tunnelMode');
    if (mode != null) {
      _mode = TunnelMode.values.firstWhere(
        (e) => e.name == mode,
        orElse: () => TunnelMode.full,
      );
    }
    final raw = prefs.getStringList('splitRules') ?? [];
    for (final s in raw) {
      try {
        _rules.add(SplitRule.fromJson(jsonDecode(s) as Map<String, dynamic>));
      } catch (_) {
        // skip corrupt
      }
    }
    notifyListeners();
  }

  void setMode(TunnelMode mode) {
    _mode = mode;
    _persist();
    notifyListeners();
  }

  void addRule(SplitRule rule) {
    _rules.add(rule);
    _persist();
    notifyListeners();
  }

  void updateRule(SplitRule rule) {
    final idx = _rules.indexWhere((r) => r.id == rule.id);
    if (idx >= 0) {
      _rules[idx] = rule;
      _persist();
      notifyListeners();
    }
  }

  void removeRule(String id) {
    _rules.removeWhere((r) => r.id == id);
    _persist();
    notifyListeners();
  }

  void moveRule(String id, int newPriority) {
    final idx = _rules.indexWhere((r) => r.id == id);
    if (idx >= 0) {
      _rules[idx] = _rules[idx].copyWith(priority: newPriority);
      _persist();
      notifyListeners();
    }
  }

  /// Export rules as JSON (used by Domain/IP import/export features).
  String exportJson() => jsonEncode({
        'mode': _mode.name,
        'rules': _rules.map((r) => r.toJson()).toList(),
      });

  Future<void> importJson(String json) async {
    final data = jsonDecode(json) as Map<String, dynamic>;
    final mode = data['mode'] as String?;
    if (mode != null) {
      _mode = TunnelMode.values.firstWhere((e) => e.name == mode, orElse: () => _mode);
    }
    final list = (data['rules'] as List<dynamic>?) ?? [];
    for (final item in list) {
      final r = SplitRule.fromJson(item as Map<String, dynamic>);
      if (!_rules.any((e) => e.id == r.id)) _rules.add(r);
    }
    _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('tunnelMode', _mode.name);
    await prefs.setStringList('splitRules', _rules.map((r) => jsonEncode(r.toJson())).toList());
  }
}
