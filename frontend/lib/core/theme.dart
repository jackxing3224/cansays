import 'package:flutter/material.dart';

const String kBrandFont = 'CansaysSans';
const List<String> kFontFallback = [
  'CansaysKorean',
  'CansaysDevanagari',
  'Segoe UI',
  'SF Pro Text',
  'PingFang SC',
  'Microsoft YaHei',
  'Noto Sans CJK SC',
  'Noto Sans',
  'sans-serif',
];

const LinearGradient kBrandGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF4F46E5), Color(0xFF7C3AED), Color(0xFF06B6D4)],
  stops: [0.0, 0.52, 1.0],
);

const LinearGradient kBrandGradientSoft = LinearGradient(
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
  colors: [Color(0xFF6366F1), Color(0xFF0EA5E9)],
);

@immutable
class CansaysPalette extends ThemeExtension<CansaysPalette> {
  const CansaysPalette({
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.surfaceRaised,
    required this.border,
    required this.ink,
    required this.inkSoft,
    required this.inkFaint,
    required this.primary,
    required this.primarySoft,
    required this.secondary,
    required this.success,
    required this.warning,
    required this.danger,
    required this.shadow,
    required this.isDark,
  });

  final Brightness brightness;
  final Color bg;
  final Color surface;
  final Color surfaceAlt;
  final Color surfaceRaised;
  final Color border;
  final Color ink;
  final Color inkSoft;
  final Color inkFaint;
  final Color primary;
  final Color primarySoft;
  final Color secondary;
  final Color success;
  final Color warning;
  final Color danger;
  final Color shadow;
  final bool isDark;

  static const light = CansaysPalette(
    brightness: Brightness.light,
    bg: Color(0xFFF4F6FC),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEEF1FA),
    surfaceRaised: Color(0xFFFFFFFF),
    border: Color(0xFFE2E7F3),
    ink: Color(0xFF0E1433),
    inkSoft: Color(0xFF5A6482),
    inkFaint: Color(0xFF8A93AD),
    primary: Color(0xFF4F46E5),
    primarySoft: Color(0xFFECEBFF),
    secondary: Color(0xFF06B6D4),
    success: Color(0xFF0EA371),
    warning: Color(0xFFE59409),
    danger: Color(0xFFE5484D),
    shadow: Color(0x14141C46),
    isDark: false,
  );

  static const dark = CansaysPalette(
    brightness: Brightness.dark,
    bg: Color(0xFF070B1A),
    surface: Color(0xFF10172E),
    surfaceAlt: Color(0xFF19213C),
    surfaceRaised: Color(0xFF151D37),
    border: Color(0xFF263150),
    ink: Color(0xFFF2F5FF),
    inkSoft: Color(0xFFA8B2CF),
    inkFaint: Color(0xFF7682A3),
    primary: Color(0xFF8B95FF),
    primarySoft: Color(0xFF222A55),
    secondary: Color(0xFF22D3EE),
    success: Color(0xFF34D399),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFF87171),
    shadow: Color(0x66000000),
    isDark: true,
  );

  @override
  CansaysPalette copyWith({
    Color? bg,
    Color? surface,
    Color? surfaceAlt,
    Color? surfaceRaised,
    Color? border,
    Color? ink,
    Color? inkSoft,
    Color? inkFaint,
    Color? primary,
    Color? primarySoft,
    Color? secondary,
    Color? success,
    Color? warning,
    Color? danger,
    Color? shadow,
  }) {
    return CansaysPalette(
      brightness: brightness,
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      border: border ?? this.border,
      ink: ink ?? this.ink,
      inkSoft: inkSoft ?? this.inkSoft,
      inkFaint: inkFaint ?? this.inkFaint,
      primary: primary ?? this.primary,
      primarySoft: primarySoft ?? this.primarySoft,
      secondary: secondary ?? this.secondary,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      shadow: shadow ?? this.shadow,
      isDark: isDark,
    );
  }

  @override
  CansaysPalette lerp(ThemeExtension<CansaysPalette>? other, double t) {
    if (other is! CansaysPalette) return this;
    return CansaysPalette(
      brightness: t < 0.5 ? brightness : other.brightness,
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      border: Color.lerp(border, other.border, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkSoft: Color.lerp(inkSoft, other.inkSoft, t)!,
      inkFaint: Color.lerp(inkFaint, other.inkFaint, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primarySoft: Color.lerp(primarySoft, other.primarySoft, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

extension PaletteContext on BuildContext {
  CansaysPalette get palette =>
      Theme.of(this).extension<CansaysPalette>() ?? CansaysPalette.light;
}

class AppTheme {
  static ThemeData light() => _build(CansaysPalette.light);
  static ThemeData dark() => _build(CansaysPalette.dark);

  static ThemeData _build(CansaysPalette p) {
    final brightness = p.brightness;
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF4F46E5), brightness: brightness)
        .copyWith(
      primary: p.primary,
      onPrimary: Colors.white,
      secondary: p.secondary,
      onSecondary: const Color(0xFF04202B),
      surface: p.surface,
      onSurface: p.ink,
      error: p.danger,
      onError: Colors.white,
      outline: p.border,
      outlineVariant: p.border,
      surfaceContainerHighest: p.surfaceAlt,
      onSurfaceVariant: p.inkSoft,
      primaryContainer: p.primarySoft,
      onPrimaryContainer: p.ink,
    );
    final base = ThemeData(brightness: brightness, useMaterial3: true).textTheme;
    final textTheme = base
        .apply(bodyColor: p.ink, displayColor: p.ink)
        .copyWith(
      displayLarge: TextStyle(fontSize: 60, fontWeight: FontWeight.w800, letterSpacing: -2.2, height: 1.04, color: p.ink),
      displayMedium: TextStyle(fontSize: 46, fontWeight: FontWeight.w800, letterSpacing: -1.8, height: 1.06, color: p.ink),
      headlineLarge: TextStyle(fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: -1.2, height: 1.12, color: p.ink),
      headlineMedium: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.8, height: 1.16, color: p.ink),
      headlineSmall: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -0.4, height: 1.2, color: p.ink),
      titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.3, height: 1.25, color: p.ink),
      titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -0.1, height: 1.3, color: p.ink),
      titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0, height: 1.3, color: p.ink),
      bodyLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.w400, height: 1.55, color: p.ink),
      bodyMedium: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w400, height: 1.5, color: p.inkSoft),
      bodySmall: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w400, height: 1.4, color: p.inkFaint),
      labelLarge: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0, color: p.ink),
      labelMedium: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, letterSpacing: 0.1, color: p.inkSoft),
      labelSmall: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: p.inkFaint),
    ).apply(fontFamily: kBrandFont, fontFamilyFallback: kFontFallback);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.bg,
      canvasColor: p.bg,
      fontFamily: kBrandFont,
      fontFamilyFallback: kFontFallback,
      textTheme: textTheme,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
      extensions: [p],
      dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
      iconTheme: IconThemeData(color: p.inkSoft, size: 22),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: p.ink,
        centerTitle: false,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surfaceAlt,
        isDense: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
        hintStyle: TextStyle(color: p.inkFaint, fontSize: 15, fontWeight: FontWeight.w400),
        labelStyle: TextStyle(color: p.inkSoft, fontSize: 15),
        floatingLabelStyle: TextStyle(color: p.primary, fontSize: 14, fontWeight: FontWeight.w600),
        prefixIconColor: p.inkFaint,
        suffixIconColor: p.inkSoft,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.danger, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.danger, width: 1.6),
        ),
        errorStyle: TextStyle(color: p.danger, fontSize: 12.5, fontWeight: FontWeight.w500),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: p.inkFaint.withValues(alpha: 0.28),
          disabledForegroundColor: Colors.white.withValues(alpha: 0.8),
          minimumSize: const Size(64, 52),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0, fontFamily: kBrandFont, fontFamilyFallback: kFontFallback),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.ink,
          minimumSize: const Size(64, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          side: BorderSide(color: p.border, width: 1.2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0, fontFamily: kBrandFont, fontFamilyFallback: kFontFallback),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.primary,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, fontFamily: kBrandFont, fontFamilyFallback: kFontFallback),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: p.inkSoft,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.isDark ? p.surfaceAlt : const Color(0xFF141A36),
        contentTextStyle: TextStyle(color: p.isDark ? p.ink : Colors.white, fontSize: 14.5, fontWeight: FontWeight.w600, fontFamily: kBrandFont, fontFamilyFallback: kFontFallback),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 8,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.primary.withValues(alpha: p.isDark ? 0.24 : 0.12),
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? p.primary : p.inkFaint,
            fontFamily: kBrandFont,
            fontFamilyFallback: kFontFallback,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(color: selected ? p.primary : p.inkFaint, size: 24);
        }),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shadowColor: p.shadow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: p.border),
        ),
        textStyle: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: p.ink, fontFamily: kBrandFont, fontFamilyFallback: kFontFallback),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        modalBackgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        showDragHandle: true,
        dragHandleColor: p.border,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.ink, fontFamily: kBrandFont, fontFamilyFallback: kFontFallback),
        contentTextStyle: TextStyle(fontSize: 14.5, height: 1.5, color: p.inkSoft, fontFamily: kBrandFont, fontFamilyFallback: kFontFallback),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: p.isDark ? p.surfaceAlt : const Color(0xFF141A36),
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600, fontFamily: kBrandFont, fontFamilyFallback: kFontFallback),
        waitDuration: const Duration(milliseconds: 400),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: p.primary,
        inactiveTrackColor: p.border,
        thumbColor: Colors.white,
        overlayColor: p.primary.withValues(alpha: 0.18),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(p.inkFaint.withValues(alpha: 0.4)),
        radius: const Radius.circular(8),
        thickness: const WidgetStatePropertyAll(6),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.primary,
        linearTrackColor: p.border,
      ),
    );
  }
}
