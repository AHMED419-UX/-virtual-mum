import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Adaptive palette supporting both the airy Aurora Pastel light look
/// and the Cosmic Night dark theme.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  final bool isDark;
  final Color canvasBg;
  final Color surfaceElevated;
  final Color cardSurface;
  final Color cardElevated;
  final Color textPrimary;
  final Color textMuted;
  final Color borderSubtle;
  final Color borderStrong;
  final Color primary;
  final Color onPrimary;
  final Color ctaPill;
  final Color onCtaPill;
  final Color userBubbleBg;
  final Color userBubbleText;
  final Color aiBubbleBg;
  final Color aiBubbleText;
  final Color coral;
  final Color violet;
  final Color teal;
  final Color amberGlow;
  final Color danger;
  final Color shadowColor;

  const AppPalette({
    required this.isDark,
    required this.canvasBg,
    required this.surfaceElevated,
    required this.cardSurface,
    required this.cardElevated,
    required this.textPrimary,
    required this.textMuted,
    required this.borderSubtle,
    required this.borderStrong,
    required this.primary,
    required this.onPrimary,
    required this.ctaPill,
    required this.onCtaPill,
    required this.userBubbleBg,
    required this.userBubbleText,
    required this.aiBubbleBg,
    required this.aiBubbleText,
    required this.coral,
    required this.violet,
    required this.teal,
    required this.amberGlow,
    required this.danger,
    required this.shadowColor,
  });

  static const AppPalette light = AppPalette(
    isDark: false,
    canvasBg: Color(0xFFF5F2FF),
    surfaceElevated: Color(0xFFFFFFFF),
    cardSurface: Color(0xEBFFFFFF),
    cardElevated: Color(0xFFF0ECFE),
    textPrimary: Color(0xFF18142E),
    textMuted: Color(0xFF635F82),
    borderSubtle: Color(0x1F5B46F6),
    borderStrong: Color(0x385B46F6),
    primary: Color(0xFF5B46F6),
    onPrimary: Color(0xFFFFFFFF),
    ctaPill: Color(0xFF161329),
    onCtaPill: Color(0xFFFFFFFF),
    userBubbleBg: Color(0xFF5B46F6),
    userBubbleText: Color(0xFFFFFFFF),
    aiBubbleBg: Color(0xFFFFFFFF),
    aiBubbleText: Color(0xFF18142E),
    coral: Color(0xFFE9644C),
    violet: Color(0xFF7C3AED),
    teal: Color(0xFF0D9488),
    amberGlow: Color(0xFFD97706),
    danger: Color(0xFFDC2626),
    shadowColor: Color(0x145B46F6),
  );

  static const AppPalette dark = AppPalette(
    isDark: true,
    canvasBg: Color(0xFF050817),
    surfaceElevated: Color(0xFF0B112B),
    cardSurface: Color(0xCC162040),
    cardElevated: Color(0xD91F2C54),
    textPrimary: Color(0xFFF8F0E6),
    textMuted: Color(0xFFA5B4CE),
    borderSubtle: Color(0x1FFFFFFF),
    borderStrong: Color(0x33FFFFFF),
    primary: Color(0xFF6366F1),
    onPrimary: Color(0xFFFFFFFF),
    ctaPill: Color(0xFF2DD4BF),
    onCtaPill: Color(0xFF050817),
    userBubbleBg: Color(0xFF5B46F6),
    userBubbleText: Color(0xFFFFFFFF),
    aiBubbleBg: Color(0xEB162040),
    aiBubbleText: Color(0xFFF8F0E6),
    coral: Color(0xFFFA8871),
    violet: Color(0xFF8B5CF6),
    teal: Color(0xFF2DD4BF),
    amberGlow: Color(0xFFF59E0B),
    danger: Color(0xFFEF4444),
    shadowColor: Color(0x40000000),
  );

  @override
  AppPalette copyWith({
    bool? isDark,
    Color? canvasBg,
    Color? surfaceElevated,
    Color? cardSurface,
    Color? cardElevated,
    Color? textPrimary,
    Color? textMuted,
    Color? borderSubtle,
    Color? borderStrong,
    Color? primary,
    Color? onPrimary,
    Color? ctaPill,
    Color? onCtaPill,
    Color? userBubbleBg,
    Color? userBubbleText,
    Color? aiBubbleBg,
    Color? aiBubbleText,
    Color? coral,
    Color? violet,
    Color? teal,
    Color? amberGlow,
    Color? danger,
    Color? shadowColor,
  }) {
    return AppPalette(
      isDark: isDark ?? this.isDark,
      canvasBg: canvasBg ?? this.canvasBg,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      cardSurface: cardSurface ?? this.cardSurface,
      cardElevated: cardElevated ?? this.cardElevated,
      textPrimary: textPrimary ?? this.textPrimary,
      textMuted: textMuted ?? this.textMuted,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderStrong: borderStrong ?? this.borderStrong,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      ctaPill: ctaPill ?? this.ctaPill,
      onCtaPill: onCtaPill ?? this.onCtaPill,
      userBubbleBg: userBubbleBg ?? this.userBubbleBg,
      userBubbleText: userBubbleText ?? this.userBubbleText,
      aiBubbleBg: aiBubbleBg ?? this.aiBubbleBg,
      aiBubbleText: aiBubbleText ?? this.aiBubbleText,
      coral: coral ?? this.coral,
      violet: violet ?? this.violet,
      teal: teal ?? this.teal,
      amberGlow: amberGlow ?? this.amberGlow,
      danger: danger ?? this.danger,
      shadowColor: shadowColor ?? this.shadowColor,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return t < 0.5 ? this : other;
  }
}

/// Manages light/dark preference persistence cleanly without side effects in tests.
class ThemeModeController extends ValueNotifier<ThemeMode> {
  static const _prefKey = 'vm_theme_mode';

  ThemeModeController([super.initial = ThemeMode.light]);

  void loadFromPrefs(SharedPreferences prefs) {
    final saved = prefs.getString(_prefKey);
    if (saved == 'dark') {
      value = ThemeMode.dark;
    } else if (saved == 'light') {
      value = ThemeMode.light;
    }
  }

  Future<void> toggle() async {
    final next = value == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, next == ThemeMode.dark ? 'dark' : 'light');
    } catch (_) {}
  }
}

class ThemeModeScope extends InheritedNotifier<ThemeModeController> {
  const ThemeModeScope({
    super.key,
    required ThemeModeController controller,
    required super.child,
  }) : super(notifier: controller);

  static ThemeModeController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThemeModeScope>()?.notifier;
}

class ThemeToggleButton extends StatelessWidget {
  final bool compact;

  const ThemeToggleButton({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final controller = ThemeModeScope.maybeOf(context);
    final p = AppTheme.of(context);
    final isDark = p.isDark;
    if (controller == null) return const SizedBox.shrink();

    if (compact) {
      return IconButton(
        tooltip: isDark ? 'التبديل للوضع الفاتح' : 'التبديل للوضع الليلي',
        onPressed: controller.toggle,
        icon: Icon(
          isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
          color: isDark ? p.amberGlow : p.primary,
          size: 20,
        ),
      );
    }

    return TextButton.icon(
      onPressed: controller.toggle,
      style: TextButton.styleFrom(
        foregroundColor: p.textPrimary,
        backgroundColor: p.cardSurface,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
          side: BorderSide(color: p.borderSubtle),
        ),
      ),
      icon: Icon(
        isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
        size: 16,
        color: isDark ? p.amberGlow : p.primary,
      ),
      label: Text(
        isDark ? 'نهاري' : 'ليلي',
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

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
  static const Color indigo = Color(0xFF5B46F6);

  static AppPalette of(BuildContext context) {
    final ext = Theme.of(context).extension<AppPalette>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
  }

  static ThemeData lightTheme() {
    const p = AppPalette.light;
    final scheme = ColorScheme.light(
      primary: p.primary,
      secondary: p.teal,
      tertiary: p.violet,
      surface: p.surfaceElevated,
      error: p.danger,
      onPrimary: p.onPrimary,
      onSecondary: Colors.white,
      onSurface: p.textPrimary,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      visualDensity: VisualDensity.adaptivePlatformDensity,
      splashFactory: InkRipple.splashFactory,
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.transparent,
      extensions: const [p],
      appBarTheme: AppBarTheme(
        backgroundColor: p.surfaceElevated.withValues(alpha: 0.78),
        foregroundColor: p.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: p.cardSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: p.borderSubtle),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surfaceElevated,
        hintStyle: TextStyle(color: p.textMuted),
        labelStyle: TextStyle(color: p.textMuted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.primary, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.ctaPill,
          foregroundColor: p.onCtaPill,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: p.onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.textPrimary,
          side: BorderSide(color: p.borderStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.surfaceElevated,
        selectedColor: p.primary.withValues(alpha: 0.14),
        checkmarkColor: p.primary,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        labelPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        labelStyle: TextStyle(
          color: p.textPrimary,
          fontSize: 12.5,
          height: 1.3,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: TextStyle(
          color: p.primary,
          fontSize: 12.5,
          height: 1.3,
          fontWeight: FontWeight.w700,
        ),
        side: BorderSide(color: p.borderSubtle),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.surfaceElevated.withValues(alpha: 0.94),
        indicatorColor: p.primary.withValues(alpha: 0.14),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: p.primary);
          }
          return IconThemeData(color: p.textMuted);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          return TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w800
                : FontWeight.w600,
            color: states.contains(WidgetState.selected)
                ? p.primary
                : p.textMuted,
          );
        }),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.ctaPill,
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 13.5,
          height: 1.45,
        ),
        actionTextColor: const Color(0xFFA5F3FC),
        closeIconColor: Colors.white70,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }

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
      brightness: Brightness.dark,
      visualDensity: VisualDensity.adaptivePlatformDensity,
      splashFactory: InkRipple.splashFactory,
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.transparent,
      extensions: const [AppPalette.dark],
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
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.13)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: midnight,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: midnight,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cardElevated,
        hintStyle: const TextStyle(color: mutedText),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: teal, width: 1.4),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: teal,
          foregroundColor: deepSpace,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: teal,
          foregroundColor: deepSpace,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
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
