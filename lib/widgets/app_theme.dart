import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/parking_slot_model.dart';

/// Human-crafted Material 3 theme, layered tonal surfaces, and `IBM Plex Sans Arabic`
/// typography for **Parq**.
class AppTheme {
  AppTheme._();

  // ---------------------------------------------------------------------------
  // Dark Mode Palette
  // ---------------------------------------------------------------------------

  /// Matte obsidian dark background (`#090D16`).
  static const Color darkBackground = Color(0xFF090D16);

  /// Primary dark surface (`#111827`).
  static const Color darkSurface = Color(0xFF111827);

  /// Elevated dark tonal card (`#1E293B`).
  static const Color darkElevatedCard = Color(0xFF1E293B);

  /// Primary dark accent blue (`#3B82F6`).
  static const Color darkPrimaryAccent = Color(0xFF3B82F6);

  /// Primary high-contrast dark text (`#F8FAFC`).
  static const Color darkTextPrimary = Color(0xFFF8FAFC);

  /// Secondary muted dark text (`#94A3B8`).
  static const Color darkTextSecondary = Color(0xFF94A3B8);

  // ---------------------------------------------------------------------------
  // Light Mode Palette
  // ---------------------------------------------------------------------------

  /// Crisp slate-white light background (`#F8FAFC`).
  static const Color lightBackground = Color(0xFFF8FAFC);

  /// Pure white primary light surface (`#FFFFFF`).
  static const Color lightSurface = Color(0xFFFFFFFF);

  /// Elevated light tonal surface (`#F1F5F9`).
  static const Color lightElevatedCard = Color(0xFFF1F5F9);

  /// Primary light accent blue (`#2563EB`).
  static const Color lightPrimaryAccent = Color(0xFF2563EB);

  /// Primary deep-slate light text (`#0F172A`).
  static const Color lightTextPrimary = Color(0xFF0F172A);

  /// Secondary muted slate light text (`#64748B`).
  static const Color lightTextSecondary = Color(0xFF64748B);

  /// Brand seed color aligned with Parq cobalt accent.
  static const Color seedColor = lightPrimaryAccent;

  // ---------------------------------------------------------------------------
  // Semantic Status Tokens
  // ---------------------------------------------------------------------------

  /// Emerald green vacant indicator (`#10B981`).
  static const Color availableColor = Color(0xFF10B981);

  /// Soft translucent vacant tint.
  static const Color availableBackground = Color(0x1F10B981);

  /// Subtle vacant ring accent.
  static const Color availableBorder = Color(0x6610B981);

  /// Coral red occupied indicator (`#EF4444`).
  static const Color occupiedColor = Color(0xFFEF4444);

  /// Soft translucent occupied tint.
  static const Color occupiedBackground = Color(0x1FEF4444);

  /// Subtle occupied ring accent.
  static const Color occupiedBorder = Color(0x66EF4444);

  /// Amber yellow reserved indicator (`#F59E0B`).
  static const Color reservedColor = Color(0xFFF59E0B);

  /// Semantic badge accent for reserved slots (`#F59E0B`).
  static const Color reservedBadgeColor = Color(0xFFF59E0B);

  /// Soft translucent reserved tint.
  static const Color reservedBackground = Color(0x1FF59E0B);

  /// Subtle reserved ring accent.
  static const Color reservedBorder = Color(0x66F59E0B);

  /// Muted slate/gray maintenance indicator (`#64748B`).
  static const Color maintenanceColor = Color(0xFF64748B);

  /// Soft translucent maintenance tint.
  static const Color maintenanceBackground = Color(0x1F64748B);

  /// Subtle maintenance ring accent.
  static const Color maintenanceBorder = Color(0x6664748B);

  /// Parq Dark Mode scaffold background (`#090D16`).
  static const Color parqDarkBackground = darkBackground;

  /// Parq Dark Mode surface (`#111827`).
  static const Color parqDarkSurface = darkSurface;

  /// Parq Dark Mode elevated card surface (`#1E293B`).
  static const Color parqDarkElevated = darkElevatedCard;

  /// Parq Light Mode scaffold background (`#F8FAFC`).
  static const Color parqLightBackground = lightBackground;

  /// Parq Light Mode surface (`#FFFFFF`).
  static const Color parqLightSurface = lightSurface;

  /// Parq Light Mode elevated card surface (`#F1F5F9`).
  static const Color parqLightElevated = lightElevatedCard;

  /// Parq semantic status color for Vacant bays (`#10B981`).
  static const Color parqVacantColor = availableColor;

  /// Parq semantic status color for Occupied bays (`#EF4444`).
  static const Color parqOccupiedColor = occupiedColor;

  /// Parq semantic status color for Reserved bays (`#F59E0B`).
  static const Color parqReservedColor = reservedColor;

  /// Parq semantic status color for Maintenance bays (`#64748B`).
  static const Color parqMaintenanceColor = maintenanceColor;

  /// Parq brand typography family (`IBM Plex Sans Arabic`).
  static const String parqFontFamily = 'IBM Plex Sans Arabic';

  /// Tabular numeric OpenType feature (`tnum`) for bay numbers, prices, and timers.
  static const List<FontFeature> tabularFigures = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  /// Light Material 3 theme configuration for **Parq**.
  static ThemeData get lightTheme => _buildTheme(Brightness.light);

  /// Dark Material 3 theme configuration for **Parq**.
  static ThemeData get darkTheme => _buildTheme(Brightness.dark);

  static ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final primaryAccent = isDark ? darkPrimaryAccent : lightPrimaryAccent;
    final scaffoldBg = isDark ? darkBackground : lightBackground;
    final primarySurface = isDark ? darkSurface : lightSurface;
    final elevatedSurface = isDark ? darkElevatedCard : lightElevatedCard;
    final textPrimary = isDark ? darkTextPrimary : lightTextPrimary;
    final textSecondary = isDark ? darkTextSecondary : lightTextSecondary;

    final baseScheme = ColorScheme.fromSeed(
      seedColor: primaryAccent,
      brightness: brightness,
    );
    final colorScheme = baseScheme.copyWith(
      primary: primaryAccent,
      onPrimary: Colors.white,
      primaryContainer:
          isDark ? primaryAccent.withAlpha(42) : const Color(0xFFDBEAFE),
      onPrimaryContainer:
          isDark ? const Color(0xFF93C5FD) : const Color(0xFF1E3A8A),
      secondary: availableColor,
      secondaryContainer:
          isDark ? availableColor.withAlpha(36) : const Color(0xFFD1FAE5),
      onSecondaryContainer:
          isDark ? const Color(0xFF6EE7B7) : const Color(0xFF065F46),
      error: occupiedColor,
      surface: primarySurface,
      onSurface: textPrimary,
      onSurfaceVariant: textSecondary,
      surfaceContainerHighest: elevatedSurface,
      outlineVariant:
          isDark ? Colors.white.withAlpha(18) : const Color(0xFFE2E8F0),
    );

    final baseTheme = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
    );

    final textTheme = GoogleFonts.ibmPlexSansArabicTextTheme(
      baseTheme.textTheme,
    ).apply(
      bodyColor: textPrimary,
      displayColor: textPrimary,
    );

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
        titleTextStyle: GoogleFonts.ibmPlexSansArabic(
          color: textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        color: isDark ? darkSurface : lightSurface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide.none,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: isDark ? Colors.white.withAlpha(16) : const Color(0xFFF1F5F9),
        thickness: 1,
        space: 20,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: elevatedSurface,
        hintStyle: TextStyle(color: textSecondary),
        labelStyle: TextStyle(color: textSecondary),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 15,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: primaryAccent, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: occupiedColor, width: 1.4),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: occupiedColor, width: 1.8),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          backgroundColor: primaryAccent,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: GoogleFonts.ibmPlexSansArabic(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          side: BorderSide(
            color: isDark ? Colors.white.withAlpha(26) : const Color(0xFFCBD5E1),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: GoogleFonts.ibmPlexSansArabic(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: elevatedSurface,
        selectedColor: colorScheme.primaryContainer,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        labelStyle: GoogleFonts.ibmPlexSansArabic(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: textPrimary,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark ? darkSurface : lightSurface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: isDark ? darkSurface : lightSurface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 70,
        elevation: 0,
        backgroundColor: primarySurface,
        indicatorColor: colorScheme.primaryContainer,
        surfaceTintColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>(
          (states) => GoogleFonts.ibmPlexSansArabic(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? primaryAccent
                : textSecondary,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        backgroundColor: isDark ? darkElevatedCard : lightTextPrimary,
        contentTextStyle: GoogleFonts.ibmPlexSansArabic(
          color: Colors.white,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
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
        if (code == 'tr') return 'Bakımda';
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
