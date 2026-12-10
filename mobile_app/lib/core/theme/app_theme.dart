import 'package:flutter/material.dart';

class AppTheme {
  static const Color midnight = Color(0xFF0F172A);
  static const Color cardSurface = Color(0xFF1E293B);
  static const Color cardElevated = Color(0xFF263349);
  static const Color coral = Color(0xFFFA8871);
  static const Color teal = Color(0xFF2DD4BF);
  static const Color cream = Color(0xFFF8F0E6);
  static const Color mutedText = Color(0xFF94A3B8);
  static const Color danger = Color(0xFFEF4444);

  static ThemeData darkTheme() {
    const scheme = ColorScheme.dark(
      primary: coral,
      secondary: teal,
      surface: cardSurface,
      error: danger,
      onPrimary: midnight,
      onSecondary: midnight,
      onSurface: cream,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: midnight,
      appBarTheme: const AppBarTheme(
        backgroundColor: midnight,
        foregroundColor: cream,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: cardSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cardElevated,
        hintStyle: const TextStyle(color: mutedText),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: coral,
          foregroundColor: midnight,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cardSurface,
        indicatorColor: coral.withValues(alpha: 0.2),
        labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
