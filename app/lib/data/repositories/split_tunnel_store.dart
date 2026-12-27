import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esmairo_v/core/engine/rule_validator.dart';
import 'package:esmairo_v/core/models/split_rule.dart';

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
        (value) => value.name == mode,
        orElse: () => TunnelMode.full,
      );
    }
    for (final encoded in prefs.getStringList('splitRules') ?? const []) {
      try {
        final rule = SplitRule.fromJson(
          Map<String, dynamic>.from(jsonDecode(encoded) as Map),
        );
        RuleValidator.validate(rule);
        _rules.add(rule);
      } catch (_) {
        // Isolate invalid legacy rules instead of applying unsafe routes.
      }
    }
    notifyListeners();
  }

  Future<void> setMode(TunnelMode mode) async {
    _mode = mode;
    await _persist();
    notifyListeners();
  }

  Future<void> addRule(SplitRule rule) async {
    RuleValidator.validate(rule);
    final duplicate = _rules.any((item) =>
        item.type == rule.type &&
        item.target.toLowerCase() == rule.target.toLowerCase() &&
        item.route == rule.route);
    if (duplicate) {
      throw const RuleValidationException(
        'DUPLICATE_RULE',
        'An equivalent routing rule already exists.',
      );
    }
    _rules.add(rule.copyWith(target: rule.target.trim()));
    await _persist();
    notifyListeners();
  }

  Future<void> updateRule(SplitRule rule) async {
    RuleValidator.validate(rule);
    final index = _rules.indexWhere((item) => item.id == rule.id);
    if (index >= 0) {
      _rules[index] = rule.copyWith(target: rule.target.trim());
      await _persist();
      notifyListeners();
    }
  }

  Future<void> removeRule(String id) async {
    _rules.removeWhere((rule) => rule.id == id);
    await _persist();
    notifyListeners();
  }

  Future<void> moveRule(String id, int newPriority) async {
    final index = _rules.indexWhere((rule) => rule.id == id);
    if (index >= 0) {
      _rules[index] = _rules[index].copyWith(
        priority: newPriority.clamp(-100000, 100000).toInt(),
      );
      await _persist();
      notifyListeners();
    }
  }

  String exportJson() => jsonEncode({
        'schemaVersion': 1,
        'mode': _mode.name,
        'rules': _rules.map((rule) => rule.toJson()).toList(),
      });

  Future<void> importJson(String encoded) async {
    final data = Map<String, dynamic>.from(
      jsonDecode(encoded) as Map<dynamic, dynamic>,
    );
    final mode = data['mode'] as String?;
    final imported = (data['rules'] as List<dynamic>? ?? const [])
        .map((item) => SplitRule.fromJson(
              Map<String, dynamic>.from(item as Map),
            ))
        .toList();
    for (final rule in imported) {
      RuleValidator.validate(rule);
    }
    if (mode != null) {
      _mode = TunnelMode.values.firstWhere(
        (value) => value.name == mode,
        orElse: () => _mode,
      );
    }
    for (final rule in imported) {
      if (!_rules.any((item) => item.id == rule.id)) _rules.add(rule);
    }
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('tunnelMode', _mode.name);
    await prefs.setStringList(
      'splitRules',
      _rules.map((rule) => jsonEncode(rule.toJson())).toList(),
    );
  }
}
