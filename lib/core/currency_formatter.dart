/// Shared Turkish Lira (`TRY` / `₺`) currency constants and formatting helpers.
///
/// Uses linear hourly billing (`hourlyRate * hours`) with 2026 Turkish market
/// reference tiers:
/// - Economy / outer / Park-and-Ride: `₺70.00–₺80.00/hr`
/// - Standard city lots (including `lot_01`): `₺100.00/hr`
/// - Central high-demand / EV / VIP / premium: `₺140.00–₺175.00/hr`
class CurrencyFormatter {
  CurrencyFormatter._();

  /// ISO-4217 currency code stored in booking records.
  static const String code = 'TRY';

  /// Turkish Lira display symbol.
  static const String symbol = '₺';

  /// Default hourly rate for standard city lots (e.g., `lot_01`).
  static const double standardHourlyRate = 100.0;

  /// Default hourly rate for economy / outer / surface lots.
  static const double economyHourlyRate = 75.0;

  /// Default hourly rate for accessible / express lots (`₺70–₺80` tier).
  static const double accessibleHourlyRate = 80.0;

  /// Default hourly rate for EV charging / central high-demand decks (`₺140–₺175` tier).
  static const double evHourlyRate = 150.0;

  /// Formats a numeric amount in Turkish Lira (e.g., `₺100.00`, `₺4200.00`).
  static String format(double amount) {
    final safe = amount.isFinite ? amount : 0.0;
    return '$symbol${safe.toStringAsFixed(2)}';
  }

  /// Formats an hourly rate in Turkish Lira (e.g., `₺100.00/hr`).
  static String formatHourly(double rate) {
    return '${format(rate)}/hr';
  }
}
