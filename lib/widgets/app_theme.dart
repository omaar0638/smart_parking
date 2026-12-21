import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/parking_slot_model.dart';

/// Unified Carbon Black dark utilitarian & clean warm-light design system for **Parq**.
///
/// Uses `Inter` for Turkish/English (`TR`/`EN`), `IBM Plex Sans Arabic` for Arabic (`AR`),
/// and `JetBrains Mono` with tabular figures (`tnum`) for bay codes, counts, prices, and timers.
class AppTheme {
  AppTheme._();

  // ---------------------------------------------------------------------------
  // Obsidian-Carbon Dark Mode Palette (#060A0B / #12181A / #1F2A2C)
  // ---------------------------------------------------------------------------

  /// Deep obsidian-carbon dark canvas (`#060A0B`).
  static const Color darkBackground = Color(0xFF060A0B);

  /// Elevated dark surface / sheet / input (`#12181A`).
  static const Color darkSurface = Color(0xFF12181A);

  /// Subtle recessed dark tonal surface (`#171E20`).
  static const Color darkElevatedCard = Color(0xFF171E20);

  /// Obsidian Dark hairline border (`#1F2A2C`, 1px).
  static const Color darkHairline = Color(0xFF1F2A2C);

  /// Sensor Emerald primary accent (`#10B981`).
  static const Color darkPrimaryAccent = Color(0xFF10B981);

  /// Luminous neon mint-green accent matching the Parq opening screens (`#1FE080`).
  static const Color neonAccent = Color(0xFF1FE080);

  /// Dark canvas shared by the Splash, Onboarding, and Sign-In opening flow.
  static const Color openingCanvas = darkBackground;

  /// Dark blue-gray rounded input fill matching the Sign-In concept (`#171E28`).
  static const Color authFieldFill = Color(0xFF171E28);

  /// Subtle hairline border for dark blue-gray auth inputs (`#26303E`).
  static const Color authFieldBorder = Color(0xFF26303E);

  /// Primary high-contrast dark text (`#F5F5F5`).
  static const Color darkTextPrimary = Color(0xFFF5F5F5);

  /// Secondary muted dark text (`#94A3B8`).
  static const Color darkTextSecondary = Color(0xFF94A3B8);

  // ---------------------------------------------------------------------------
  // Warm Light Mode Palette (#F7F7F5 / #FFFFFF / #E4E4E7)
  // ---------------------------------------------------------------------------

  /// Crisp warm paper light background (`#F7F7F5`).
  static const Color lightBackground = Color(0xFFF7F7F5);

  /// Pure white primary light surface (`#FFFFFF`).
  static const Color lightSurface = Color(0xFFFFFFFF);

  /// Subtle recessed light tonal surface (`#EFEFEA`).
  static const Color lightElevatedCard = Color(0xFFEFEFEA);

  /// Light mode 1px hairline border (`#E4E4E7`).
  static const Color lightHairline = Color(0xFFE4E4E7);

  /// Brand emerald accent (`#10B981`).
  static const Color lightPrimaryAccent = Color(0xFF10B981);

  /// Primary near-black light text (`#0A0A0A`).
  static const Color lightTextPrimary = Color(0xFF0A0A0A);

  /// Secondary muted light text (`#52525B`).
  static const Color lightTextSecondary = Color(0xFF52525B);

  /// Brand seed color aligned with Parq sensor emerald (`#10B981`).
  static const Color seedColor = Color(0xFF10B981);

  // ---------------------------------------------------------------------------
  // Inverted Monochrome Primary Action Tokens
  // ---------------------------------------------------------------------------

  /// Subtle emerald glow shadow applied to primary hero neon-green CTAs.
  static const List<BoxShadow> emeraldCtaGlow = <BoxShadow>[
    BoxShadow(
      color: Color(0x4A1FE080),
      blurRadius: 18,
      offset: Offset(0, 6),
    ),
  ];

  /// Inverted monochrome primary button fill (`#F5F5F5` dark / `#0A0A0A` light).
  static Color primaryCtaBackground(Brightness brightness) =>
      brightness == Brightness.dark ? darkTextPrimary : lightTextPrimary;

  /// Inverted monochrome primary button foreground (`#060A0B` dark / `#FFFFFF` light).
  static Color primaryCtaForeground(Brightness brightness) =>
      brightness == Brightness.dark ? darkBackground : lightSurface;

  /// Selected chip / pill active fill (`#F5F5F5` dark / `#0A0A0A` light).
  static Color chipSelectedBackground(Brightness brightness) =>
      brightness == Brightness.dark ? darkTextPrimary : lightTextPrimary;

  /// Selected chip / pill active text & icon (`#0A0A0A` dark / `#FFFFFF` light).
  static Color chipSelectedForeground(Brightness brightness) =>
      brightness == Brightness.dark ? const Color(0xFF0A0A0A) : Colors.white;

  /// Theme-aware canvas background (`#0A0A0A` dark / `#F7F7F5` light).
  static Color canvasColor(Brightness brightness) =>
      brightness == Brightness.dark ? darkBackground : lightBackground;

  /// Theme-aware elevated surface (`#141416` dark / `#FFFFFF` light).
  static Color surfaceColor(Brightness brightness) =>
      brightness == Brightness.dark ? darkSurface : lightSurface;

  /// Theme-aware 1px hairline border (`#232326` dark / `#E4E4E7` light).
  static Color hairlineColor(Brightness brightness) =>
      brightness == Brightness.dark ? darkHairline : lightHairline;

  // ---------------------------------------------------------------------------
  // Semantic Status Tokens
  // ---------------------------------------------------------------------------

  /// Emerald green sensor / vacant / allowed indicator (`#10B981`).
  static const Color availableColor = Color(0xFF10B981);

  /// Soft translucent vacant tint.
  static const Color availableBackground = Color(0x1F10B981);

  /// Subtle vacant border accent.
  static const Color availableBorder = Color(0x5510B981);

  /// Coral red occupied / expired / denied indicator (`#EF4444`).
  static const Color occupiedColor = Color(0xFFEF4444);

  /// Soft translucent occupied tint.
  static const Color occupiedBackground = Color(0x1FEF4444);

  /// Subtle occupied border accent.
  static const Color occupiedBorder = Color(0x55EF4444);

  /// Amber held / reserved indicator (`#F59E0B`).
  static const Color reservedColor = Color(0xFFF59E0B);

  /// Semantic badge accent for reserved slots (`#F59E0B`).
  static const Color reservedBadgeColor = Color(0xFFF59E0B);

  /// Soft translucent reserved tint.
  static const Color reservedBackground = Color(0x1FF59E0B);

  /// Subtle reserved border accent.
  static const Color reservedBorder = Color(0x55F59E0B);

  /// Neutral slate maintenance indicator (`#94A3B8`).
  static const Color maintenanceColor = Color(0xFF94A3B8);

  /// Soft translucent maintenance tint.
  static const Color maintenanceBackground = Color(0x1F94A3B8);

  /// Subtle maintenance border accent.
  static const Color maintenanceBorder = Color(0x5594A3B8);

  /// Parq Dark Mode scaffold background (`#0A0A0A`).
  static const Color parqDarkBackground = darkBackground;

  /// Parq Dark Mode surface (`#141416`).
  static const Color parqDarkSurface = darkSurface;

  /// Parq Dark Mode elevated card surface (`#1B1B1F`).
  static const Color parqDarkElevated = darkElevatedCard;

  /// Parq Light Mode scaffold background (`#F7F7F5`).
  static const Color parqLightBackground = lightBackground;

  /// Parq Light Mode surface (`#FFFFFF`).
  static const Color parqLightSurface = lightSurface;

  /// Parq Light Mode elevated card surface (`#EFEFEA`).
  static const Color parqLightElevated = lightElevatedCard;

  /// Parq semantic status color for Vacant bays (`#10B981`).
  static const Color parqVacantColor = availableColor;

  /// Parq semantic status color for Occupied bays (`#EF4444`).
  static const Color parqOccupiedColor = occupiedColor;

  /// Parq semantic status color for Reserved bays (`#F59E0B`).
  static const Color parqReservedColor = reservedColor;

  /// Parq semantic status color for Maintenance bays (`#94A3B8`).
  static const Color parqMaintenanceColor = maintenanceColor;

  /// Primary UI font family for Latin/Turkish (`Inter`).
  static const String parqFontFamily = 'Inter';

  /// Arabic UI font family (`IBM Plex Sans Arabic`).
  static const String parqArabicFontFamily = 'IBM Plex Sans Arabic';

  /// Monospace font family (`JetBrains Mono`) for bay IDs, timers, and QR codes.
  static const String parqMonoFontFamily = 'JetBrains Mono';

  /// Tabular numeric OpenType feature (`tnum`) for bay numbers, prices, and timers.
  static const List<FontFeature> tabularFigures = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  /// Returns a `JetBrains Mono` [TextStyle] enforcing [tabularFigures].
  static TextStyle monoStyle({
    double fontSize = 13,
    FontWeight fontWeight = FontWeight.w600,
    Color? color,
    double? letterSpacing,
  }) {
    return GoogleFonts.jetBrainsMono(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
    ).copyWith(fontFeatures: tabularFigures);
  }

  /// Resolves the localized body/display [TextTheme] (`IBM Plex Sans Arabic` for `ar`,
  /// `Inter` for `tr`/`en`).
  static TextTheme _localizedTextTheme(
    TextTheme base,
    String languageCode, {
    required Color primary,
  }) {
    final themed = languageCode == 'ar'
        ? GoogleFonts.ibmPlexSansArabicTextTheme(base)
        : GoogleFonts.interTextTheme(base);
    return themed.apply(
      bodyColor: primary,
      displayColor: primary,
    );
  }

  /// Returns the Material 3 theme tuned for [brightness] and [languageCode].
  static ThemeData themeFor(
    Brightness brightness, {
    String languageCode = 'en',
  }) =>
      _buildTheme(brightness, languageCode: languageCode);

  /// Light Material 3 theme configuration for **Parq**.
  static ThemeData get lightTheme => _buildTheme(Brightness.light);

  /// Dark Material 3 theme configuration for **Parq**.
  static ThemeData get darkTheme => _buildTheme(Brightness.dark);

  static ThemeData _buildTheme(
    Brightness brightness, {
    String languageCode = 'en',
  }) {
    final isDark = brightness == Brightness.dark;
    final scaffoldBg = isDark ? darkBackground : lightBackground;
    final primarySurface = isDark ? darkSurface : lightSurface;
    final elevatedSurface = isDark ? darkElevatedCard : lightElevatedCard;
    final hairline = isDark ? darkHairline : lightHairline;
    final textPrimary = isDark ? darkTextPrimary : lightTextPrimary;
    final textSecondary = isDark ? darkTextSecondary : lightTextSecondary;

    final baseScheme = ColorScheme.fromSeed(
      seedColor: availableColor,
      brightness: brightness,
    );
    final colorScheme = baseScheme.copyWith(
      primary: availableColor,
      onPrimary: isDark ? darkBackground : Colors.white,
      primaryContainer:
          isDark ? availableColor.withAlpha(34) : const Color(0xFFD1FAE5),
      onPrimaryContainer:
          isDark ? const Color(0xFF6EE7B7) : const Color(0xFF065F46),
      secondary: isDark ? darkTextPrimary : lightTextPrimary,
      onSecondary: isDark ? darkBackground : lightSurface,
      secondaryContainer:
          isDark ? const Color(0xFF171E20) : const Color(0xFFE7E7E2),
      onSecondaryContainer: textPrimary,
      error: occupiedColor,
      surface: primarySurface,
      surfaceContainerLow: primarySurface,
      surfaceContainer: elevatedSurface,
      surfaceContainerHigh: elevatedSurface,
      surfaceContainerHighest: elevatedSurface,
      onSurface: textPrimary,
      onSurfaceVariant: textSecondary,
      outline: hairline,
      outlineVariant: hairline,
    );

    final baseTheme = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
    );

    final textTheme = _localizedTextTheme(
      baseTheme.textTheme,
      languageCode,
      primary: textPrimary,
    );

    TextStyle fontStyle({
      double? fontSize,
      FontWeight? fontWeight,
      Color? color,
      double? letterSpacing,
    }) {
      return languageCode == 'ar'
          ? GoogleFonts.ibmPlexSansArabic(
              fontSize: fontSize,
              fontWeight: fontWeight,
              color: color,
              letterSpacing: letterSpacing,
            )
          : GoogleFonts.inter(
              fontSize: fontSize,
              fontWeight: fontWeight,
              color: color,
              letterSpacing: letterSpacing,
            );
    }

    return baseTheme.copyWith(
      scaffoldBackgroundColor: scaffoldBg,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        backgroundColor: scaffoldBg,
        foregroundColor: textPrimary,
        shape: Border(bottom: BorderSide(color: hairline, width: 1)),
        titleTextStyle: fontStyle(
          color: textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        color: primarySurface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: hairline, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: hairline,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: primarySurface,
        hintStyle: fontStyle(color: textSecondary, fontSize: 14),
        labelStyle: fontStyle(color: textSecondary, fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: hairline, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: hairline, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
            color: isDark ? const Color(0xFF52525B) : lightTextPrimary,
            width: 1.4,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: occupiedColor, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: occupiedColor, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          backgroundColor: availableColor,
          foregroundColor: darkBackground,
          disabledBackgroundColor: hairline,
          disabledForegroundColor: textSecondary,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: fontStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          backgroundColor: primarySurface,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          side: BorderSide(color: hairline, width: 1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: fontStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: textPrimary,
          textStyle: fontStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: primarySurface,
        selectedColor: chipSelectedBackground(brightness),
        secondarySelectedColor: chipSelectedBackground(brightness),
        checkmarkColor: chipSelectedForeground(brightness),
        color: WidgetStateProperty.resolveWith<Color>(
          (states) {
            if (states.contains(WidgetState.disabled)) {
              return elevatedSurface.withValues(alpha: 0.6);
            }
            if (states.contains(WidgetState.selected)) {
              return chipSelectedBackground(brightness);
            }
            return primarySurface;
          },
        ),
        side: BorderSide(color: hairline, width: 1),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
        labelStyle: WidgetStateTextStyle.resolveWith(
          (states) => fontStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: states.contains(WidgetState.disabled)
                ? textSecondary.withValues(alpha: 0.6)
                : (states.contains(WidgetState.selected)
                    ? chipSelectedForeground(brightness)
                    : textPrimary),
          ),
        ),
        secondaryLabelStyle: fontStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: chipSelectedForeground(brightness),
        ),
        iconTheme: IconThemeData(color: textPrimary, size: 17),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: primarySurface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: hairline, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: primarySurface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          side: BorderSide(color: hairline, width: 1),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        elevation: 0,
        backgroundColor: isDark ? const Color(0xFF0B0C12) : lightSurface,
        indicatorColor: availableColor.withValues(alpha: isDark ? 0.16 : 0.14),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        surfaceTintColor: Colors.transparent,
        iconTheme: WidgetStateProperty.resolveWith<IconThemeData>(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? (isDark ? const Color(0xFF34D399) : const Color(0xFF059669))
                : (isDark ? const Color(0xFF8E95A5) : textSecondary),
            size: 23,
          ),
        ),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>(
          (states) => fontStyle(
            fontSize: 11.5,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? (isDark ? const Color(0xFF34D399) : const Color(0xFF059669))
                : (isDark ? const Color(0xFF8E95A5) : textSecondary),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        backgroundColor: isDark ? const Color(0xFF1F1F23) : lightTextPrimary,
        contentTextStyle: fontStyle(
          color: darkTextPrimary,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: isDark ? darkHairline : Colors.transparent,
            width: 1,
          ),
        ),
      ),
    );
  }

  /// Returns the primary foreground color associated with [status].
  static Color statusForeground(SlotStatus status) {
    switch (status) {
      case SlotStatus.available:
        return availableColor;
      case SlotStatus.occupied:
        return occupiedColor;
      case SlotStatus.reserved:
        return reservedColor;
      case SlotStatus.maintenance:
        return maintenanceColor;
    }
  }

  /// Returns the soft surface fill color associated with [status].
  static Color statusBackground(SlotStatus status) {
    switch (status) {
      case SlotStatus.available:
        return availableBackground;
      case SlotStatus.occupied:
        return occupiedBackground;
      case SlotStatus.reserved:
        return reservedBackground;
      case SlotStatus.maintenance:
        return maintenanceBackground;
    }
  }

  /// Returns the border color associated with [status].
  static Color statusBorder(SlotStatus status) {
    switch (status) {
      case SlotStatus.available:
        return availableBorder;
      case SlotStatus.occupied:
        return occupiedBorder;
      case SlotStatus.reserved:
        return reservedBorder;
      case SlotStatus.maintenance:
        return maintenanceBorder;
    }
  }

  /// Returns a user-facing English label for [status].
  static String statusLabel(SlotStatus status) {
    switch (status) {
      case SlotStatus.available:
        return 'Available';
      case SlotStatus.occupied:
        return 'Occupied';
      case SlotStatus.reserved:
        return 'Reserved';
      case SlotStatus.maintenance:
        return 'Maintenance';
    }
  }

  /// Returns a localized label for [status] (`en` / `ar` / `tr`).
  static String statusLabelLocalized(
    SlotStatus status, {
    bool isArabic = false,
    String? languageCode,
  }) {
    final code = languageCode ?? (isArabic ? 'ar' : 'en');
    switch (status) {
      case SlotStatus.available:
        if (code == 'ar') return 'متاح';
        if (code == 'tr') return 'Müsait';
        return 'Available';
      case SlotStatus.occupied:
        if (code == 'ar') return 'مشغول';
        if (code == 'tr') return 'Dolu';
        return 'Occupied';
      case SlotStatus.reserved:
        if (code == 'ar') return 'محجوز';
        if (code == 'tr') return 'Rezerve';
        return 'Reserved';
      case SlotStatus.maintenance:
        if (code == 'ar') return 'صيانة';
        if (code == 'tr') return 'Bakım';
        return 'Maintenance';
    }
  }

  /// Returns a localized user-facing label for [type] (`en` / `ar` / `tr`).
  static String slotTypeLabelLocalized(
    SlotType type, {
    String languageCode = 'en',
  }) {
    switch (type) {
      case SlotType.standard:
        if (languageCode == 'ar') return 'عادي';
        if (languageCode == 'tr') return 'Standart';
        return 'Standard';
      case SlotType.disabled:
        if (languageCode == 'ar') return 'ذوو الإعاقة';
        if (languageCode == 'tr') return 'Engelli';
        return 'Disabled';
      case SlotType.evCharging:
        if (languageCode == 'ar') return 'شحن كهربائي';
        if (languageCode == 'tr') return 'EV Şarj';
        return 'EV Charging';
    }
  }

  /// Returns a user-facing English label for [type].
  static String slotTypeLabel(SlotType type) {
    switch (type) {
      case SlotType.standard:
        return 'Standard';
      case SlotType.disabled:
        return 'Disabled';
      case SlotType.evCharging:
        return 'EV Charging';
    }
  }

  /// Returns the semantic icon representing [type].
  static IconData slotTypeIcon(SlotType type) {
    switch (type) {
      case SlotType.standard:
        return Icons.directions_car_filled_outlined;
      case SlotType.disabled:
        return Icons.accessible_forward_rounded;
      case SlotType.evCharging:
        return Icons.ev_station_rounded;
    }
  }
}

/// Renders clipped 45-degree diagonal hatching wrapped in [RepaintBoundary]
/// for Maintenance (`MAINT`) bays and hatched zones.
class DiagonalHatchOverlay extends StatelessWidget {
  /// Stroke color of the diagonal lines.
  final Color color;

  /// Spacing between adjacent diagonal hatch lines in logical pixels.
  final double step;

  /// Stroke width of each hatch line.
  final double strokeWidth;

  /// Optional corner radius clipping applied to the hatch layer.
  final double borderRadius;

  /// Creates a [DiagonalHatchOverlay].
  const DiagonalHatchOverlay({
    super.key,
    this.color = AppTheme.maintenanceColor,
    this.step = 9.0,
    this.strokeWidth = 1.1,
    this.borderRadius = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: CustomPaint(
          painter: _DiagonalHatchPainter(
            color: color,
            step: step,
            strokeWidth: strokeWidth,
          ),
        ),
      ),
    );
  }
}

class _DiagonalHatchPainter extends CustomPainter {
  final Color color;
  final double step;
  final double strokeWidth;

  const _DiagonalHatchPainter({
    required this.color,
    required this.step,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final maxExtent = size.width + size.height + step;
    final count = math.max(1, (maxExtent / step).ceil());
    for (var i = -2; i <= count; i++) {
      final startX = (i * step) - size.height;
      canvas.drawLine(
        Offset(startX, size.height),
        Offset(startX + size.height, 0),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DiagonalHatchPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.step != step ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
