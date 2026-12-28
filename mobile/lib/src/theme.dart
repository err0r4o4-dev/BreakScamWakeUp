import 'package:material_ui/material_ui.dart';

/// Color tokens from docs/DESIGN_SYSTEM.md.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors._({
    required this.background,
    required this.surface,
    required this.border,
    required this.outline,
    required this.text,
    required this.textMuted,
    required this.action,
    required this.primary,
    required this.onPrimary,
    required this.hangUp,
    required this.onHangUp,
    required this.info,
    required this.medium,
    required this.mediumFill,
    required this.safe,
    required this.safeFill,
    required this.high,
    required this.highFill,
    required this.critical,
    required this.criticalFill,
  });

  /// Borders of a warning and solid destructive button fill, the same in both themes.
  static const highBorder = Color(0xFFEA580C),
      criticalBorder = Color(0xFFC52F43),
      dangerFill = Color(0xFFC52F43);

  static const light = AppColors._(
    background: Color(0xFFF7F9FC),
    surface: Color(0xFFFFFFFF),
    border: Color(0xFFDCE4ED),
    outline: Color(0xFF7F8FA3),
    text: Color(0xFF172033),
    textMuted: Color(0xFF526176),
    action: Color(0xFF066D78),
    primary: Color(0xFF087782),
    onPrimary: Color(0xFFFFFFFF),
    hangUp: Color(0xFF202D43),
    onHangUp: Color(0xFFFFFFFF),
    info: Color(0xFFE1F4F4),
    medium: Color(0xFF8C4907),
    mediumFill: Color(0xFFFFF3DE),
    safe: Color(0xFF107344),
    safeFill: Color(0xFFE5F8ED),
    high: Color(0xFFA33D0A),
    highFill: Color(0xFFFFF0E5),
    critical: Color(0xFFBB263A),
    criticalFill: Color(0xFFFFE8EB),
  );

  static const dark = AppColors._(
    background: Color(0xFF101827),
    surface: Color(0xFF1B273B),
    border: Color(0xFF304056),
    outline: Color(0xFF62768F),
    text: Color(0xFFF4F7FD),
    textMuted: Color(0xFFB4C4D8),
    action: Color(0xFF69E0E3),
    primary: Color(0xFF63DCE1),
    onPrimary: Color(0xFF102330),
    hangUp: Color(0xFFE5EDF8),
    onHangUp: Color(0xFF172033),
    info: Color(0xFF173940),
    medium: Color(0xFFFFC56C),
    mediumFill: Color(0xFF392E24),
    safe: Color(0xFF65E2A0),
    safeFill: Color(0xFF12392F),
    high: Color(0xFFFFB080),
    highFill: Color(0xFF412B23),
    critical: Color(0xFFFF8692),
    criticalFill: Color(0xFF422332),
  );

  final Color background,
      surface,
      border,
      outline,
      text,
      textMuted,
      action,
      primary,
      onPrimary,
      hangUp,
      onHangUp,
      info;
  final Color medium, mediumFill, safe, safeFill, high, highFill, critical, criticalFill;

  static AppColors of(BuildContext context) => Theme.of(context).extension<AppColors>()!;

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) => t < 0.5 || other == null ? this : other;
}

ThemeData appTheme(Brightness brightness) {
  final colors = brightness == Brightness.light ? AppColors.light : AppColors.dark;
  TextStyle style(double size, FontWeight weight, [Color? color]) => TextStyle(
    fontFamily: 'Inter',
    fontFamilyFallback: const ['Noto Sans Thai'],
    fontSize: size,
    height: 1.4,
    fontWeight: weight,
    fontVariations: [FontVariation('wght', weight.value.toDouble())],
    color: color ?? colors.text,
  );
  return ThemeData(
    brightness: brightness,
    fontFamily: 'Inter',
    fontFamilyFallback: const ['Noto Sans Thai'],
    scaffoldBackgroundColor: colors.background,
    colorScheme: ColorScheme.fromSeed(
      seedColor: colors.primary,
      brightness: brightness,
      primary: colors.primary,
      onPrimary: colors.onPrimary,
      surface: colors.surface,
      onSurface: colors.text,
      error: colors.critical,
      onError: colors.onPrimary,
    ),
    navigationBarTheme: NavigationBarThemeData(
      iconTheme: WidgetStateProperty.resolveWith(
        (states) =>
            IconThemeData(color: states.contains(WidgetState.selected) ? colors.action : colors.textMuted),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => style(
          14,
          FontWeight.w600,
          states.contains(WidgetState.selected) ? colors.action : colors.textMuted,
        ),
      ),
    ),
    textTheme: TextTheme(
      displayLarge: style(36, FontWeight.w600),
      displayMedium: style(32, FontWeight.w600),
      displaySmall: style(28, FontWeight.w600),
      headlineLarge: style(31, FontWeight.w600),
      headlineMedium: style(26, FontWeight.w600),
      headlineSmall: style(22, FontWeight.w600),
      titleLarge: style(20.5, FontWeight.w600),
      titleMedium: style(18, FontWeight.w600),
      titleSmall: style(16, FontWeight.w600),
      bodyLarge: style(18, FontWeight.w400),
      bodyMedium: style(18, FontWeight.w400, colors.textMuted),
      bodySmall: style(14, FontWeight.w400, colors.textMuted),
      labelLarge: style(19, FontWeight.w600),
      labelMedium: style(14, FontWeight.w600),
      labelSmall: style(12, FontWeight.w400, colors.textMuted),
    ),
    extensions: [colors],
  );
}
