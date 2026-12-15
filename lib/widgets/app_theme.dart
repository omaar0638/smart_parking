import 'package:flutter/material.dart';

import '../models/parking_slot_model.dart';

/// Centralized Material 3 theme and semantic color tokens for the Smart Parking app.
class AppTheme {
  AppTheme._();

  /// Primary brand seed color.
  static const Color seedColor = Color(0xFF00796B);

  /// Semantic foreground color for available parking slots (Green).
  static const Color availableColor = Color(0xFF2E7D32);

  /// Semantic background tint for available parking slots.
  static const Color availableBackground = Color(0xFFE8F5E9);

  /// Semantic border color for available parking slots.
  static const Color availableBorder = Color(0xFF66BB6A);

  /// Semantic foreground color for occupied parking slots (Red).
  static const Color occupiedColor = Color(0xFFC62828);

  /// Semantic background tint for occupied parking slots.
  static const Color occupiedBackground = Color(0xFFFFEBEE);

  /// Semantic border color for occupied parking slots.
  static const Color occupiedBorder = Color(0xFFEF5350);

  /// Semantic foreground color for reserved parking slots (Yellow / Amber).
  static const Color reservedColor = Color(0xFF9E6B00);

  /// Semantic badge accent color for reserved parking slots (Yellow).
  static const Color reservedBadgeColor = Color(0xFFF9A825);

  /// Semantic background tint for reserved parking slots.
  static const Color reservedBackground = Color(0xFFFFF8E1);

  /// Semantic border color for reserved parking slots.
  static const Color reservedBorder = Color(0xFFFFCA28);

  /// Light Material 3 theme configuration.
  static ThemeData get lightTheme => _buildTheme(Brightness.light);

  /// Dark Material 3 theme configuration.
  static ThemeData get darkTheme => _buildTheme(Brightness.dark);

  static ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
    );
    final scaffoldBackground =
        isDark ? const Color(0xFF0B111E) : const Color(0xFFF6F9F8);
    final surfaceColor =
        isDark ? const Color(0xFF111827) : colorScheme.surface;
    final borderColor =
        isDark ? const Color(0xFF1E293B) : colorScheme.outlineVariant.withAlpha(140);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBackground,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: surfaceColor,
        foregroundColor: colorScheme.onSurface,
        titleTextStyle: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 19,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: surfaceColor,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: borderColor),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF0C1118) : colorScheme.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colorScheme.error),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surfaceColor,
        indicatorColor: colorScheme.primaryContainer,
        surfaceTintColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>(
          (states) => TextStyle(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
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
