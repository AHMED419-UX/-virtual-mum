import 'package:flutter/material.dart';

class AppTheme {
  static const Color deepSpace = Color(0xFF050817);
  static const Color midnight = Color(0xFF0B112B);
  static const Color cardSurface = Color(0xCC162040);
  static const Color cardElevated = Color(0xD91F2C54);
  static const Color coral = Color(0xFFFA8871);
  static const Color violet = Color(0xFF8B5CF6);
  static const Color teal = Color(0xFF2DD4BF);
  static const Color amberGlow = Color(0xFFF59E0B);
  static const Color cream = Color(0xFFF8F0E6);
  static const Color mutedText = Color(0xFFA5B4CE);
  static const Color danger = Color(0xFFEF4444);

  static ThemeData darkTheme() {
    const scheme = ColorScheme.dark(
      primary: coral,
      secondary: teal,
      tertiary: violet,
      surface: cardSurface,
      error: danger,
      onPrimary: deepSpace,
      onSecondary: deepSpace,
      onSurface: cream,
    );

    return ThemeData(
      useMaterial3: true,
      visualDensity: VisualDensity.adaptivePlatformDensity,
      splashFactory: InkRipple.splashFactory,
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.transparent,
      appBarTheme: AppBarTheme(
        backgroundColor: midnight.withValues(alpha: 0.68),
        foregroundColor: cream,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: cardSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.13)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cardElevated,
        hintStyle: const TextStyle(color: mutedText),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: teal, width: 1.4),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: teal,
          foregroundColor: deepSpace,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: teal,
          foregroundColor: deepSpace,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cardElevated,
        selectedColor: teal.withValues(alpha: 0.28),
        checkmarkColor: cream,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        labelPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        labelStyle: const TextStyle(
          color: cream,
          fontSize: 12.5,
          height: 1.3,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: const TextStyle(
          color: cream,
          fontSize: 12.5,
          height: 1.3,
          fontWeight: FontWeight.w700,
        ),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: midnight.withValues(alpha: 0.88),
        indicatorColor: teal.withValues(alpha: 0.22),
        labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: cardElevated,
        contentTextStyle: const TextStyle(
          color: cream,
          fontSize: 13.5,
          height: 1.45,
        ),
        actionTextColor: teal,
        closeIconColor: mutedText,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
        ),
      ),
    );
  }
}
