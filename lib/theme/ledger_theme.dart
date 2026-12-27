import 'package:flutter/material.dart';

/// Shared design tokens for dark (Nothing OS) and light modes.
///
/// Using a [ThemeExtension] keeps UI revamps centralized and guarantees every
/// screen/dialog resolves consistent colors from the active theme.
@immutable
class LedgerColors extends ThemeExtension<LedgerColors> {
  final Color accent;
  final Color positive;
  final Color negative;
  final Color warning;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceSubtle;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color selectedTile;
  final Color inputFill;
  final String monoFontFamily;

  const LedgerColors({
    required this.accent,
    required this.positive,
    required this.negative,
    required this.warning,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceSubtle,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.selectedTile,
    required this.inputFill,
    this.monoFontFamily = 'Courier',
  });

  static const Color nothingRed = Color(0xFFD71921);

  static const LedgerColors dark = LedgerColors(
    accent: nothingRed,
    positive: Colors.green,
    negative: nothingRed,
    warning: Colors.orange,
    surface: Colors.black,
    surfaceElevated: Color(0xFF111111),
    surfaceSubtle: Color(0xFF1A1A1A),
    border: Color(0x1FFFFFFF),
    textPrimary: Colors.white,
    textSecondary: Colors.grey,
    selectedTile: Color(0xFF1B3B2B),
    inputFill: Color(0xFF1A1A1A),
  );

  static const LedgerColors light = LedgerColors(
    accent: nothingRed,
    positive: Colors.green,
    negative: Colors.red,
    warning: Colors.orange,
    surface: Colors.white,
    surfaceElevated: Colors.white,
    surfaceSubtle: Color(0xFFEEEEEE),
    border: Color(0x1A000000),
    textPrimary: Colors.black,
    textSecondary: Colors.black54,
    selectedTile: Color(0x264CAF50),
    inputFill: Colors.white,
  );

  @override
  LedgerColors copyWith({
    Color? accent,
    Color? positive,
    Color? negative,
    Color? warning,
    Color? surface,
    Color? surfaceElevated,
    Color? surfaceSubtle,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? selectedTile,
    Color? inputFill,
    String? monoFontFamily,
  }) {
    return LedgerColors(
      accent: accent ?? this.accent,
      positive: positive ?? this.positive,
      negative: negative ?? this.negative,
      warning: warning ?? this.warning,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      selectedTile: selectedTile ?? this.selectedTile,
      inputFill: inputFill ?? this.inputFill,
      monoFontFamily: monoFontFamily ?? this.monoFontFamily,
    );
  }

  @override
  LedgerColors lerp(covariant ThemeExtension<LedgerColors>? other, double t) {
    if (other is! LedgerColors) return this;
    return LedgerColors(
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      positive: Color.lerp(positive, other.positive, t) ?? positive,
      negative: Color.lerp(negative, other.negative, t) ?? negative,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      surface: Color.lerp(surface, other.surface, t) ?? surface,
      surfaceElevated:
          Color.lerp(surfaceElevated, other.surfaceElevated, t) ??
          surfaceElevated,
      surfaceSubtle:
          Color.lerp(surfaceSubtle, other.surfaceSubtle, t) ?? surfaceSubtle,
      border: Color.lerp(border, other.border, t) ?? border,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t) ?? textPrimary,
      textSecondary:
          Color.lerp(textSecondary, other.textSecondary, t) ?? textSecondary,
      selectedTile:
          Color.lerp(selectedTile, other.selectedTile, t) ?? selectedTile,
      inputFill: Color.lerp(inputFill, other.inputFill, t) ?? inputFill,
      monoFontFamily: t < 0.5 ? monoFontFamily : other.monoFontFamily,
    );
  }
}

class LedgerTheme {
  static ThemeData dark() {
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: Colors.black,
      primaryColor: Colors.black,
      colorScheme: const ColorScheme.dark(
        primary: LedgerColors.nothingRed,
        surface: Colors.black,
        onSurface: Colors.white,
        secondary: Colors.white,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 24,
          letterSpacing: 1.5,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: LedgerColors.nothingRed,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF1A1A1A),
        border: OutlineInputBorder(
          borderSide: BorderSide.none,
          borderRadius: BorderRadius.circular(8),
        ),
        focusedBorder: const OutlineInputBorder(
          borderSide: BorderSide(color: LedgerColors.nothingRed, width: 2),
        ),
        labelStyle: const TextStyle(color: Colors.grey),
      ),
      dividerTheme: const DividerThemeData(color: Colors.white24, thickness: 1),
      extensions: const <ThemeExtension<dynamic>>[LedgerColors.dark],
    );
  }

  static ThemeData light() {
    return ThemeData.light().copyWith(
      extensions: const <ThemeExtension<dynamic>>[LedgerColors.light],
    );
  }

  static LedgerColors fallbackFor({required bool isDark}) =>
      isDark ? LedgerColors.dark : LedgerColors.light;
}

extension LedgerThemeContext on BuildContext {
  LedgerColors get ledgerColors {
    final ext = Theme.of(this).extension<LedgerColors>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? LedgerColors.dark
        : LedgerColors.light;
  }
}
