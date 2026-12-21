import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state_controller.dart';
import '../core/currency_formatter.dart';
import '../models/parking_lot_model.dart';
import '../models/parking_slot_model.dart';
import '../screens/payment_screen.dart';
import '../services/booking_service.dart';
import '../services/parking_service.dart';
import 'app_theme.dart';

/// Normalized spot metadata extracted from a [ParkingSlotModel], [ParkingLotModel],
/// [Map], or custom spot object passed into [BookingBottomSheet.show].
class SpotBookingDetails {
  /// Identifier of the parking spot (for example, `A01`).
  final String spotId;

  /// Human-readable display name of the parking spot.
  final String spotName;

  /// Identifier of the parent parking lot (defaults to `lot_01`).
  final String lotId;

  /// Zone label shown in the booking summary (for example, `Zone A`).
  final String zoneLabel;

  /// Physical type label (for example, `Standard`, `EV Charging`).
  final String typeLabel;

  /// Parsed physical [SlotType] category.
  final SlotType slotType;

  /// Hourly parking fee for this spot.
  final double hourlyRate;

  /// Creates a [SpotBookingDetails] instance.
  const SpotBookingDetails({
    required this.spotId,
    required this.spotName,
    required this.lotId,
    required this.zoneLabel,
    required this.typeLabel,
    this.slotType = SlotType.standard,
    required this.hourlyRate,
  });

  /// Combined zone and type subtitle for cards and summaries.
  String get zoneAndType => '$zoneLabel • $typeLabel';

  /// Extracts [SpotBookingDetails] safely from any dynamic [spot] object.
  factory SpotBookingDetails.fromDynamic(
    dynamic spot, {
    String? lotIdOverride,
    double? hourlyRateOverride,
  }) {
    if (spot is ParkingSlotModel) {
      final typeLabel = _formatSlotType(spot.type);
      final resolvedRate =
          hourlyRateOverride ?? _defaultRateForSlotType(spot.type);
      final zone = _deriveZoneFromSpotId(spot.slotId);
      return SpotBookingDetails(
        spotId: spot.slotId,
        spotName: 'Spot ${spot.slotId}',
        lotId: (lotIdOverride != null && lotIdOverride.isNotEmpty)
            ? lotIdOverride
            : 'lot_01',
        zoneLabel: zone,
        typeLabel: typeLabel,
        slotType: spot.type,
        hourlyRate: resolvedRate,
      );
    }

    if (spot is ParkingLotModel) {
      return SpotBookingDetails(
        spotId: spot.id.isNotEmpty ? spot.id : 'A01',
        spotName: spot.name.isNotEmpty ? spot.name : 'Spot ${spot.id}',
        lotId: (lotIdOverride != null && lotIdOverride.isNotEmpty)
            ? lotIdOverride
            : (spot.id.isNotEmpty ? spot.id : 'lot_01'),
        zoneLabel: spot.address.isNotEmpty ? spot.address : 'Main Zone',
        typeLabel: 'Standard',
        slotType: SlotType.standard,
        hourlyRate: hourlyRateOverride ??
            (spot.pricePerHour > 0
                ? spot.pricePerHour
                : CurrencyFormatter.standardHourlyRate),
      );
    }

    if (spot is Map) {
      final rawId =
          spot['slotId'] ?? spot['slot_id'] ?? spot['spotId'] ?? spot['id'];
      final spotId = _nonEmptyOr(rawId?.toString(), 'A01');
      final rawName = spot['name'] ?? spot['spotName'] ?? spot['title'];
      final spotName = _nonEmptyOr(rawName?.toString(), 'Spot $spotId');
      final rawLot = spot['lotId'] ?? spot['lot_id'];
      final lotId = _nonEmptyOr(
        lotIdOverride ?? rawLot?.toString(),
        'lot_01',
      );
      final slotType = SlotType.fromString(spot['type']?.toString());
      final typeLabel = _formatSlotType(slotType);
      final rawZone = spot['zone'] ?? spot['zoneName'];
      final zoneLabel = _nonEmptyOr(
        rawZone?.toString(),
        _deriveZoneFromSpotId(spotId),
      );
      final rawRate = spot['hourlyRate'] ??
          spot['pricePerHour'] ??
          spot['price_per_hour'] ??
          spot['rate'];
      final parsedRate = _parseRate(rawRate);
      final hourlyRate =
          hourlyRateOverride ?? (parsedRate ?? _defaultRateForSlotType(slotType));

      return SpotBookingDetails(
        spotId: spotId,
        spotName: spotName,
        lotId: lotId,
        zoneLabel: zoneLabel,
        typeLabel: typeLabel,
        slotType: slotType,
        hourlyRate: hourlyRate,
      );
    }

    final dynamic dyn = spot;
    final spotId = _tryReadDynamicString(
          [() => dyn.slotId, () => dyn.spotId, () => dyn.id],
        ) ??
        'A01';
    final spotName = _tryReadDynamicString(
          [() => dyn.name, () => dyn.spotName, () => dyn.title],
        ) ??
        'Spot $spotId';
    final lotId = _nonEmptyOr(
      lotIdOverride ?? _tryReadDynamicString([() => dyn.lotId]),
      'lot_01',
    );
    final rawType = _tryReadDynamicValue([() => dyn.type]);
    final slotType = rawType is SlotType
        ? rawType
        : SlotType.fromString(rawType?.toString());
    final zoneLabel = _tryReadDynamicString(
          [() => dyn.zone, () => dyn.zoneLabel],
        ) ??
        _deriveZoneFromSpotId(spotId);
    final dynamicRate = _parseRate(
      _tryReadDynamicValue(
        [() => dyn.hourlyRate, () => dyn.pricePerHour, () => dyn.rate],
      ),
    );
    final hourlyRate =
        hourlyRateOverride ?? (dynamicRate ?? _defaultRateForSlotType(slotType));

    return SpotBookingDetails(
      spotId: spotId,
      spotName: spotName,
      lotId: lotId,
      zoneLabel: zoneLabel,
      typeLabel: _formatSlotType(slotType),
      slotType: slotType,
      hourlyRate: hourlyRate,
    );
  }

  static String _formatSlotType(SlotType type) {
    switch (type) {
      case SlotType.standard:
        return 'Standard';
      case SlotType.disabled:
        return 'Accessible / Disabled';
      case SlotType.evCharging:
        return 'EV Charging';
    }
  }

  static double _defaultRateForSlotType(SlotType type) {
    switch (type) {
      case SlotType.standard:
        return CurrencyFormatter.standardHourlyRate;
      case SlotType.disabled:
        return CurrencyFormatter.accessibleHourlyRate;
      case SlotType.evCharging:
        return CurrencyFormatter.evHourlyRate;
    }
  }

  static String _deriveZoneFromSpotId(String spotId) {
    final trimmed = spotId.trim().toUpperCase();
    if (trimmed.isNotEmpty && RegExp(r'^[A-Z]').hasMatch(trimmed)) {
      return 'Zone ${trimmed[0]}';
    }
    return 'Main Zone';
  }

  static String _nonEmptyOr(String? value, String fallback) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return fallback;
    }
    return trimmed;
  }

  static double? _parseRate(dynamic value) {
    if (value is num && value > 0) return value.toDouble();
    if (value is String) {
      final parsed = double.tryParse(value);
      if (parsed != null && parsed > 0) return parsed;
    }
    return null;
  }

  static String? _tryReadDynamicString(List<dynamic Function()> readers) {
    final val = _tryReadDynamicValue(readers);
    final trimmed = val?.toString().trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    return trimmed;
  }

  static dynamic _tryReadDynamicValue(List<dynamic Function()> readers) {
    for (final reader in readers) {
      try {
        final value = reader();
        if (value != null) {
          return value;
        }
      } catch (_) {
        // Ignore missing getters on dynamic objects.
      }
    }
    return null;
  }
}

/// Modal bottom sheet allowing a driver to enter a license plate, pick a
/// parking duration, review the calculated total, and continue to checkout.
class BookingBottomSheet extends StatefulWidget {
  /// Normalized details of the selected parking spot.
  final SpotBookingDetails details;

  /// Optional facility name shown in checkout and booking history.
  final String? lotName;

  /// Optional injected [BookingService] forwarded to [PaymentScreen].
  final BookingService? bookingService;

  /// Optional injected [ParkingService] forwarded to [PaymentScreen].
  final ParkingService? parkingService;

  /// Whether Firebase is initialized and available on this device.
  final bool firebaseAvailable;

  /// Optional callback invoked when checkout succeeds.
  final VoidCallback? onReservationCompleted;

  /// Creates a [BookingBottomSheet] for [details].
  const BookingBottomSheet({
    super.key,
    required this.details,
    this.lotName,
    this.bookingService,
    this.parkingService,
    this.firebaseAvailable = true,
    this.onReservationCompleted,
  });

  /// Opens the reusable booking modal sheet for any [spot] object.
  static Future<void> show(
    BuildContext context,
    dynamic spot, {
    String? lotId,
    String? lotName,
    double? hourlyRate,
    BookingService? bookingService,
    ParkingService? parkingService,
    bool firebaseAvailable = true,
    VoidCallback? onReservationCompleted,
  }) {
    final details = SpotBookingDetails.fromDynamic(
      spot,
      lotIdOverride: lotId,
      hourlyRateOverride: hourlyRate,
    );

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => BookingBottomSheet(
        details: details,
        lotName: lotName,
        bookingService: bookingService,
        parkingService: parkingService,
        firebaseAvailable: firebaseAvailable,
        onReservationCompleted: onReservationCompleted,
      ),
    );
  }

  @override
  State<BookingBottomSheet> createState() => _BookingBottomSheetState();
}

class _BookingBottomSheetState extends State<BookingBottomSheet> {
  static const List<int> _durationOptions = <int>[1, 2, 3, 4];

  final _formKey = GlobalKey<FormState>();
  final _plateController = TextEditingController();
  int _selectedHours = 1;
  bool _seededPlateFromScope = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_seededPlateFromScope) {
      return;
    }
    _seededPlateFromScope = true;
    final scopePlate = AppStateScope.maybeOf(context)?.defaultPlateNumber;
    if (scopePlate != null &&
        scopePlate.trim().isNotEmpty &&
        _plateController.text.isEmpty) {
      _plateController.text = scopePlate.trim().toUpperCase();
    }
  }

  @override
  void dispose() {
    _plateController.dispose();
    super.dispose();
  }

  double get _totalPrice =>
      double.parse((_selectedHours * widget.details.hourlyRate).toStringAsFixed(2));

  String? _validatePlate(String? rawValue) {
    final normalized = (rawValue ?? '').trim().toUpperCase();
    if (normalized.isEmpty) {
      return 'Please enter your vehicle license plate.';
    }
    if (normalized.length < 5 || normalized.length > 12) {
      return 'License plate must be 5–12 characters (e.g., 38 ABC 123).';
    }
    final formatPattern = RegExp(r'^[A-Z0-9]+([ -][A-Z0-9]+)*$');
    final hasLetters = RegExp(r'[A-Z]').hasMatch(normalized);
    final digitCount = RegExp(r'[0-9]').allMatches(normalized).length;
    if (!formatPattern.hasMatch(normalized) || !hasLetters || digitCount < 2) {
      return 'Enter a valid license plate (e.g., 38 ABC 123).';
    }
    return null;
  }

  void _proceedToPayment() {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final plateNumber = _plateController.text.trim().toUpperCase();
    final navigator = Navigator.of(context);
    final details = widget.details;
    final durationHours = _selectedHours;
    final totalAmount = _totalPrice;

    navigator.pop();
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => PaymentScreen(
          spotId: details.spotId,
          spotName: details.spotName,
          lotId: details.lotId,
          lotName: widget.lotName,
          zoneAndType: details.zoneAndType,
          slotType: details.slotType,
          plateNumber: plateNumber,
          durationHours: durationHours,
          hourlyRate: details.hourlyRate,
          totalAmount: totalAmount,
          bookingService: widget.bookingService,
          parkingService: widget.parkingService,
          firebaseAvailable: widget.firebaseAvailable,
          onReservationCompleted: widget.onReservationCompleted,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, bottomInset + 24),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      widget.details.spotId,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.details.spotName,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            _InfoPill(
                              icon: Icons.location_on_outlined,
                              label: widget.details.zoneLabel,
                            ),
                            _InfoPill(
                              icon: _typeIcon(widget.details.typeLabel),
                              label: widget.details.typeLabel,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        CurrencyFormatter.format(widget.details.hourlyRate),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: colorScheme.primary,
                          fontFeatures: AppTheme.tabularFigures,
                        ),
                      ),
                      Text(
                        'per hour',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                'Vehicle License Plate',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _plateController,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [
                  _UpperCaseTextFormatter(),
                  LengthLimitingTextInputFormatter(12),
                ],
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: 'e.g., 38 ABC 123',
                  prefixIcon: const Icon(Icons.directions_car_outlined),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  filled: true,
                ),
                validator: _validatePlate,
              ),
              const SizedBox(height: 20),
              Text(
                'Parking Duration',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _durationOptions.map((hours) {
                  final label = hours == 1 ? '1 Hour' : '$hours Hours';
                  final isSelected = _selectedHours == hours;
                  final brightness = theme.brightness;
                  final selectedBg = AppTheme.chipSelectedBackground(brightness);
                  final selectedFg = AppTheme.chipSelectedForeground(brightness);
                  return ChoiceChip(
                    backgroundColor: colorScheme.surfaceContainer,
                    selectedColor: selectedBg,
                    checkmarkColor: selectedFg,
                    side: BorderSide(
                      color: isSelected ? selectedBg : colorScheme.outlineVariant,
                    ),
                    label: Text(
                      label,
                      style: TextStyle(
                        color: isSelected ? selectedFg : colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    selected: isSelected,
                    onSelected: (_) {
                      setState(() {
                        _selectedHours = hours;
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),
              Card(
                elevation: 0,
                color: colorScheme.secondaryContainer.withValues(alpha: 0.55),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: colorScheme.outlineVariant,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Total Price',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$_selectedHours ${_selectedHours == 1 ? 'hr' : 'hrs'} × ${CurrencyFormatter.formatHourly(widget.details.hourlyRate)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontFeatures: AppTheme.tabularFigures,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            CurrencyFormatter.format(_totalPrice),
                            maxLines: 1,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: colorScheme.primary,
                              fontFeatures: AppTheme.tabularFigures,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _proceedToPayment,
                icon: const Icon(Icons.payment),
                label: const Text('Proceed to Payment'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _typeIcon(String typeLabel) {
    final lower = typeLabel.toLowerCase();
    if (lower.contains('ev')) return Icons.ev_station;
    if (lower.contains('disabled') || lower.contains('accessible')) {
      return Icons.accessible;
    }
    return Icons.local_parking;
  }
}

class _InfoPill extends StatelessWidget {
  final IconData icon;
  final String label;

  const _InfoPill({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }
}

class _UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}
