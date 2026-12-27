import 'package:flutter/material.dart';

/// Shared design tokens for dark (Nothing OS) and light modes.
///
/// Using a [ThemeExtension] keeps UI revamps centralized and guarantees every
/// screen/dialog resolves consistent colors from the active theme.
@immutable
class LedgerColors extends ThemeExtension<LedgerColors> {
  final Color accent;
  final Color positive;

  /// Foreground for text/icons placed on a [positive] fill.
  final Color onPositive;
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
    required this.onPositive,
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
    this.monoFontFamily = 'monospace',
  });

  static const Color nothingRed = Color(0xFFD71921);

  static const LedgerColors dark = LedgerColors(
    accent: nothingRed,
    positive: Color(0xFF3DD68C),
    onPositive: Colors.black,
    negative: Color(0xFFFF5A5F),
    warning: Color(0xFFFFB020),
    surface: Colors.black,
    surfaceElevated: Color(0xFF121212),
    surfaceSubtle: Color(0xFF1E1E1E),
    border: Color(0x1FFFFFFF),
    textPrimary: Colors.white,
    textSecondary: Color(0xFFA3A3A3),
    selectedTile: Color(0xFF14291F),
    inputFill: Color(0xFF1E1E1E),
  );

  static const LedgerColors light = LedgerColors(
    accent: nothingRed,
    positive: Color(0xFF15803D),
    onPositive: Colors.white,
    negative: Color(0xFFC4161D),
    warning: Color(0xFFB45309),
    surface: Color(0xFFF5F5F4),
    surfaceElevated: Colors.white,
    surfaceSubtle: Color(0xFFECECEA),
    border: Color(0x14000000),
    textPrimary: Color(0xFF111111),
    textSecondary: Color(0xFF63635F),
    selectedTile: Color(0xFFE0F2E6),
    inputFill: Color(0xFFF0F0EE),
  );

  @override
  LedgerColors copyWith({
    Color? accent,
    Color? positive,
    Color? onPositive,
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
      onPositive: onPositive ?? this.onPositive,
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
      onPositive: Color.lerp(onPositive, other.onPositive, t) ?? onPositive,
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
  static ThemeData dark() => _build(LedgerColors.dark, Brightness.dark);

  static ThemeData light() => _build(LedgerColors.light, Brightness.light);

  static ThemeData _build(LedgerColors colors, Brightness brightness) {
    OutlineInputBorder inputBorder([BorderSide side = BorderSide.none]) =>
        OutlineInputBorder(
          borderSide: side,
          borderRadius: BorderRadius.circular(12),
        );

    const buttonTextStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.bold,
      letterSpacing: 0.8,
    );

    return ThemeData(
      brightness: brightness,
      scaffoldBackgroundColor: colors.surface,
      primaryColor: colors.surface,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: colors.accent,
            brightness: brightness,
          ).copyWith(
            primary: colors.accent,
            onPrimary: Colors.white,
            secondary: colors.textPrimary,
            onSecondary: colors.surface,
            surface: colors.surface,
            onSurface: colors.textPrimary,
            onSurfaceVariant: colors.textSecondary,
            error: colors.negative,
            outline: colors.border,
            surfaceTint: Colors.transparent,
          ),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.surface,
        foregroundColor: colors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: colors.textPrimary,
          fontWeight: FontWeight.bold,
          fontSize: 18,
          letterSpacing: 1.5,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colors.accent,
        foregroundColor: Colors.white,
        elevation: 2,
        highlightElevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        isDense: true,
        fillColor: colors.inputFill,
        border: inputBorder(),
        enabledBorder: inputBorder(),
        focusedBorder: inputBorder(
          BorderSide(color: colors.textPrimary, width: 1.5),
        ),
        errorBorder: inputBorder(BorderSide(color: colors.negative)),
        focusedErrorBorder: inputBorder(
          BorderSide(color: colors.negative, width: 1.5),
        ),
        labelStyle: TextStyle(color: colors.textSecondary),
        hintStyle: TextStyle(color: colors.textSecondary),
        prefixIconColor: colors.textSecondary,
        suffixIconColor: colors.textSecondary,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surfaceElevated,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        titleTextStyle: TextStyle(
          color: colors.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.0,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: colors.border),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surfaceElevated,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.border),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: colors.accent,
          elevation: 0,
          minimumSize: const Size(64, 40),
          shape: const StadiumBorder(),
          textStyle: buttonTextStyle,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.textSecondary,
          minimumSize: const Size(48, 44),
          textStyle: buttonTextStyle,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.white
              : colors.textSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.accent
              : colors.surfaceSubtle,
        ),
        trackOutlineColor: WidgetStatePropertyAll(colors.border),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF262626),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
        actionTextColor: LedgerColors.dark.negative,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: colors.textPrimary,
        textColor: colors.textPrimary,
      ),
      dividerTheme: DividerThemeData(color: colors.border, thickness: 1),
      extensions: <ThemeExtension<dynamic>>[colors],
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
