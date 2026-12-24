import 'package:flutter/material.dart';

/// JARVIS design system — an Obsidian & Arc Cyan HUD theme with frosted
/// glass surfaces, in both dark (default) and crisp light variants.
class AppTheme {
  AppTheme._();

  // Obsidian / Slate palette
  static const slate50 = Color(0xFFF4FBFD);
  static const slate100 = Color(0xFFE6F4F8);
  static const slate200 = Color(0xFFCDE5EE);
  static const slate300 = Color(0xFFA7CBD8);
  static const slate400 = Color(0xFF7CA3B3);
  static const slate500 = Color(0xFF567988);
  static const slate600 = Color(0xFF3A5766);
  static const slate700 = Color(0xFF1B3042);
  static const slate800 = Color(0xFF0E1B28);
  static const slate900 = Color(0xFF071018);
  static const slate950 = Color(0xFF02060C);

  // Arc Cyan & status accents
  static const arcCyan = Color(0xFF00E5FF);
  static const arcCyanDim = Color(0xFF00B8D4);
  static const arcCyanDeep = Color(0xFF00838F);
  static const success = Color(0xFF00E676);
  static const danger = Color(0xFFFF1744);
  static const warning = Color(0xFFFFB300);

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: arcCyan,
      brightness: Brightness.dark,
      surface: slate900,
    ).copyWith(
      primary: arcCyan,
      onPrimary: slate950,
      secondary: arcCyanDim,
      onSecondary: slate950,
      surface: slate900,
      surfaceContainerHighest: slate800,
      onSurface: slate100,
      onSurfaceVariant: slate400,
      outline: slate700,
    );
    return _base(scheme).copyWith(
      scaffoldBackgroundColor: slate950,
      cardColor: slate900,
    );
  }

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: arcCyanDim,
      brightness: Brightness.light,
      surface: slate50,
    ).copyWith(
      primary: const Color(0xFF007A8C),
      onPrimary: Colors.white,
      secondary: arcCyanDeep,
      surface: slate50,
      surfaceContainerHighest: Colors.white,
      onSurface: slate900,
      onSurfaceVariant: slate600,
      outline: slate300,
    );
    return _base(scheme).copyWith(
      scaffoldBackgroundColor: slate50,
      cardColor: Colors.white,
    );
  }

  static ThemeData _base(ColorScheme scheme) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outline.withValues(alpha: 0.4)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outline.withValues(alpha: 0.5)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        side: BorderSide(color: scheme.outline.withValues(alpha: 0.5)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outline.withValues(alpha: 0.4),
        thickness: 1,
      ),
    );
  }
}
