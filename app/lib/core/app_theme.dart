import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

/// OmdaShare design system — warm neutral surfaces, teal brand accent,
/// Cairo typeface and soft 16–20px radii. Supports Light and Dark themes.
class AppTheme {
  // ── Brand Token (App icon background only) ──────────────────────
  static const Color brandColor = Color(0xFF1D9E75);

  // ── Light Theme Tokens ──────────────────────────────────────────
  static const Color bgLight = Color(0xFFF5F5F4);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color cardLight = Color(0xFFFFFFFF);
  static const Color surfaceVariantLight = Color(0xFFEFEFEC);
  static const Color borderLight = Color(0xFFDEDED9);
  static const Color dividerLight = Color(0xFFE5E5E0);
  static const Color chipLight = surfaceVariantLight;
  static const Color textLight = Color(0xFF1A1A1A);
  static const Color mutedLight = Color(0xFF5F6368);
  static const Color inputBorderLight = borderLight;
  static const Color primaryColor = Color(0xFF0F7B5C);
  static const Color onPrimaryLight = Color(0xFFFFFFFF);
  static const Color primaryContainerLight = Color(0xFFD7F2E8);
  static const Color onPrimaryContainerLight = Color(0xFF08523D);
  static const Color progressTrackLight = Color(0xFFE3E3DF);
  static const Color errorColor = Color(0xFFD92D20);
  static const Color errorContainerLight = Color(0xFFFDECEA);
  static const Color successColor = Color(0xFF0F7B5C);
  static const Color warningColor = Color(0xFFD97706);

  // ── Dark Theme Tokens ───────────────────────────────────────────
  static const Color darkBackground = Color(0xFF111312);
  static const Color darkSurface = Color(0xFF1B1E1D);
  static const Color darkCard = darkSurface;
  static const Color darkSurfaceVariant = Color(0xFF262A28);
  static const Color darkBorder = Color(0xFF2E3331);
  static const Color darkDivider = Color(0xFF262A28);
  static const Color darkMuted = Color(0xFF9AA39F);
  static const Color darkText = Color(0xFFF2F4F3);
  static const Color darkPrimary = Color(0xFF2BB88A);
  static const Color darkOnPrimary = Color(0xFF04201A);
  static const Color darkPrimaryContainer = Color(0xFF0F3D2E);
  static const Color darkOnPrimaryContainer = Color(0xFF8FE3C4);
  static const Color darkProgressTrack = Color(0xFF2A2F2D);
  static const Color darkError = Color(0xFFF87171);
  static const Color darkErrorContainer = Color(0xFF3A1616);
  static const Color darkSuccess = Color(0xFF2BB88A);

  // Backwards-compatible aliases
  static const Color primaryLight = darkPrimary;
  static const Color primaryDark = Color(0xFF08523D);
  static const Color accentColor = primaryColor;
  static const Color accentLight = darkPrimary;
  static const Color lightBackground = bgLight;
  static const Color lightSurface = surfaceLight;
  static const Color lightCard = cardLight;

  // ── Theme-aware token helpers ───────────────────────────────────
  static bool _isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color backgroundOf(BuildContext context) =>
      _isDark(context) ? darkBackground : bgLight;
  static Color surfaceOf(BuildContext context) =>
      _isDark(context) ? darkSurface : surfaceLight;
  static Color surfaceVariantOf(BuildContext context) =>
      _isDark(context) ? darkSurfaceVariant : surfaceVariantLight;
  static Color borderOf(BuildContext context) =>
      _isDark(context) ? darkBorder : borderLight;
  static Color textPrimaryOf(BuildContext context) =>
      _isDark(context) ? darkText : textLight;
  static Color textSecondaryOf(BuildContext context) =>
      _isDark(context) ? darkMuted : mutedLight;
  static Color primaryOf(BuildContext context) =>
      _isDark(context) ? darkPrimary : primaryColor;
  static Color onPrimaryOf(BuildContext context) =>
      _isDark(context) ? darkOnPrimary : onPrimaryLight;
  static Color primaryContainerOf(BuildContext context) =>
      _isDark(context) ? darkPrimaryContainer : primaryContainerLight;
  static Color onPrimaryContainerOf(BuildContext context) =>
      _isDark(context) ? darkOnPrimaryContainer : onPrimaryContainerLight;
  static Color progressTrackOf(BuildContext context) =>
      _isDark(context) ? darkProgressTrack : progressTrackLight;
  static Color errorOf(BuildContext context) =>
      _isDark(context) ? darkError : errorColor;
  static Color errorContainerOf(BuildContext context) =>
      _isDark(context) ? darkErrorContainer : errorContainerLight;
  static Color successOf(BuildContext context) =>
      _isDark(context) ? darkSuccess : successColor;

  static SystemUiOverlayStyle overlayStyleFor(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final bg = isDark ? darkBackground : bgLight;
    return SystemUiOverlayStyle(
      statusBarColor: bg,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: bg,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
    );
  }

  // ── Radius / spacing tokens ─────────────────────────────────────
  static const double radiusCard = 16;
  static const double radiusLarge = 20;
  static const double radiusButton = 14;
  static const double pagePadding = 24;

  // ── Gradient helpers ────────────────────────────────────────────
  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [primaryColor, primaryDark],
  );

  static const LinearGradient accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [primaryColor, primaryDark],
  );

  static ThemeData get lightTheme => _build(Brightness.light);
  static ThemeData get darkTheme => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final background = isDark ? darkBackground : bgLight;
    final surface = isDark ? darkSurface : surfaceLight;
    final surfaceVariant = isDark ? darkSurfaceVariant : surfaceVariantLight;
    final border = isDark ? darkBorder : borderLight;
    final divider = isDark ? darkDivider : dividerLight;
    final text = isDark ? darkText : textLight;
    final muted = isDark ? darkMuted : mutedLight;
    final primary = isDark ? darkPrimary : primaryColor;
    final onPrimary = isDark ? darkOnPrimary : onPrimaryLight;
    final primaryContainer =
        isDark ? darkPrimaryContainer : primaryContainerLight;
    final onPrimaryContainer =
        isDark ? darkOnPrimaryContainer : onPrimaryContainerLight;
    final error = isDark ? darkError : errorColor;
    final errorContainer = isDark ? darkErrorContainer : errorContainerLight;
    final progressTrack = isDark ? darkProgressTrack : progressTrackLight;

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      primaryColor: primary,
      scaffoldBackgroundColor: background,
      splashFactory: InkSparkle.splashFactory,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: primary,
        onPrimary: onPrimary,
        primaryContainer: primaryContainer,
        onPrimaryContainer: onPrimaryContainer,
        secondary: primary,
        onSecondary: onPrimary,
        error: error,
        onError: isDark ? darkOnPrimary : Colors.white,
        errorContainer: errorContainer,
        onErrorContainer: error,
        surface: surface,
        onSurface: text,
        surfaceContainerHighest: surfaceVariant,
        onSurfaceVariant: muted,
        outline: border,
        outlineVariant: divider,
        shadow: Colors.black,
        scrim: Colors.black,
        inverseSurface: isDark ? darkText : const Color(0xFF1B1E1D),
        onInverseSurface: isDark ? darkBackground : Colors.white,
        inversePrimary: isDark ? primaryColor : darkPrimary,
        surfaceTint: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusCard),
          side: BorderSide(color: border, width: 1),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: overlayStyleFor(brightness),
        iconTheme: IconThemeData(color: text, size: 22),
        titleTextStyle: GoogleFonts.cairo(
          fontWeight: FontWeight.w700,
          fontSize: 19,
          color: text,
        ),
      ),
      dividerTheme: DividerThemeData(color: divider, thickness: 1, space: 1),
      dividerColor: divider,
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          disabledBackgroundColor: primary.withValues(alpha: 0.35),
          disabledForegroundColor: onPrimary.withValues(alpha: 0.7),
          elevation: 0,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusButton),
          ),
          textStyle: GoogleFonts.cairo(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          backgroundColor: surface,
          side: BorderSide(color: border),
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusButton),
          ),
          textStyle: GoogleFonts.cairo(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          textStyle: GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: text),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        hintStyle: GoogleFonts.cairo(fontSize: 14, color: muted),
        labelStyle: GoogleFonts.cairo(fontSize: 14, color: muted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: error, width: 1.6),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: GoogleFonts.cairo(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: text,
        ),
        contentTextStyle: GoogleFonts.cairo(fontSize: 14, color: text),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? darkSurfaceVariant : const Color(0xFF1A1A1A),
        contentTextStyle: GoogleFonts.cairo(fontSize: 13, color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surfaceVariant,
        selectedColor: primaryContainer,
        side: BorderSide(color: border),
        labelStyle: GoogleFonts.cairo(fontSize: 13, fontWeight: FontWeight.w500, color: text),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? onPrimary : muted,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primary
              : surfaceVariant,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor: progressTrack,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: muted,
        textColor: text,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      ),
      textSelectionTheme: TextSelectionThemeData(cursorColor: primary),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        textStyle: GoogleFonts.cairo(fontSize: 12, color: Colors.white),
        decoration: BoxDecoration(
          color: const Color(0xE61B1E1D),
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );

    final fallback = const ['Cairo', 'Segoe UI', 'Tahoma', 'Noto Sans Arabic', 'Arial'];

    final textTheme = GoogleFonts.cairoTextTheme(base.textTheme).apply(
      bodyColor: text,
      displayColor: text,
      fontFamilyFallback: fallback,
    );

    return base.copyWith(
      textTheme: textTheme.copyWith(
        headlineLarge: GoogleFonts.cairo(
          fontWeight: FontWeight.w700,
          fontSize: 30,
          height: 1.3,
          color: text,
        ).copyWith(fontFamilyFallback: fallback),
        headlineMedium: GoogleFonts.cairo(
          fontWeight: FontWeight.w700,
          fontSize: 24,
          height: 1.32,
          color: text,
        ).copyWith(fontFamilyFallback: fallback),
        headlineSmall: GoogleFonts.cairo(
          fontWeight: FontWeight.w700,
          fontSize: 20,
          height: 1.35,
          color: text,
        ).copyWith(fontFamilyFallback: fallback),
        titleLarge: GoogleFonts.cairo(
          fontWeight: FontWeight.w700,
          fontSize: 18,
          height: 1.35,
          color: text,
        ).copyWith(fontFamilyFallback: fallback),
        titleMedium: GoogleFonts.cairo(
          fontWeight: FontWeight.w600,
          fontSize: 16,
          height: 1.4,
          color: text,
        ).copyWith(fontFamilyFallback: fallback),
        titleSmall: GoogleFonts.cairo(
          fontWeight: FontWeight.w600,
          fontSize: 14,
          height: 1.4,
          color: text,
        ).copyWith(fontFamilyFallback: fallback),
        bodyLarge: GoogleFonts.cairo(fontSize: 15, color: text, height: 1.5)
            .copyWith(fontFamilyFallback: fallback),
        bodyMedium: GoogleFonts.cairo(fontSize: 14, color: text, height: 1.5)
            .copyWith(fontFamilyFallback: fallback),
        bodySmall: GoogleFonts.cairo(fontSize: 12.5, color: muted, height: 1.5)
            .copyWith(fontFamilyFallback: fallback),
        labelLarge: GoogleFonts.cairo(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          height: 1.35,
          color: text,
        ).copyWith(fontFamilyFallback: fallback),
        labelMedium: GoogleFonts.cairo(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          height: 1.35,
          color: muted,
        ).copyWith(fontFamilyFallback: fallback),
        labelSmall: GoogleFonts.cairo(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          height: 1.35,
          color: muted,
        ).copyWith(fontFamilyFallback: fallback),
      ),
    );
  }
}
