import 'package:flutter/material.dart';

/// Centralised, real light/dark theme definitions.
class AppThemes {
  AppThemes._();

  static const String fontFamily = 'Shabnam';
  static const Color _brand = Color(0xFF3B82F6);
  static const Color _brandDark = Color(0xFF60A5FA);

  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorSchemeSeed: _brand,
      fontFamily: fontFamily,
    );
    return base.copyWith(
      scaffoldBackgroundColor: const Color(0xFFF5F7FA),
      cardTheme: CardTheme(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        color: Colors.white,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: _brand,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  static ThemeData dark() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorSchemeSeed: _brandDark,
      fontFamily: fontFamily,
    );
    return base.copyWith(
      scaffoldBackgroundColor: const Color(0xFF0B0F17),
      cardTheme: CardTheme(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        color: const Color(0xFF151B26),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0B0F17),
        foregroundColor: Colors.white70,
        elevation: 0,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: _brandDark,
          foregroundColor: Colors.black,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }
}
