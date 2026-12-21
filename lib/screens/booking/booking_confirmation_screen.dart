import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../core/app_localizations.dart';
import '../../core/app_state_controller.dart';
import '../../core/currency_formatter.dart';
import '../../models/booking_model.dart';
import '../../models/parking_slot_model.dart';
import '../../services/booking_service.dart';
import '../../services/parking_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/cad_floorplan_widgets.dart';

/// Result returned when exiting the booking flow back to [SlotMapScreen].
class BookingFlowResult {
  /// The created or updated booking record.
  final BookingModel booking;

  /// Whether the reservation was cancelled before returning.
  final bool isCancelled;

  /// Creates a [BookingFlowResult].
  const BookingFlowResult({
    required this.booking,
    this.isCancelled = false,
  });
}

/// Displays the confirmed parking reservation summary, digital gate pass,
/// active booking details sheet, and return navigation to [SlotMapScreen].
class BookingConfirmationScreen extends StatefulWidget {
  /// Confirmed booking model returned from [BookingScreen].
  final BookingModel booking;

  /// Selected booking duration in hours.
  final int durationHours;

  /// Normalized vehicle license plate entered by the driver.
  final String plateNumber;

  /// Optional display name of the parking facility.
  final String? lotName;

  /// Physical category of the booked slot.
  final SlotType slotType;

  /// Optional driver notes submitted with the booking.
  final String? notes;

  /// Whether the booking was saved to Cloud Firestore via [BookingService].
  final bool persistedInFirestore;

  /// Optional injected [BookingService] for cancellation or testing.
  final BookingService? bookingService;

  /// Optional injected [ParkingService] for RTDB release or testing.
  final ParkingService? parkingService;

  /// Whether Firebase is initialized and available on this device.
  final bool firebaseAvailable;

  /// Optional callback invoked when booking confirmation or cancellation changes slot state.
  final ValueChanged<SlotStatus>? onSlotStatusChanged;

  /// Creates a [BookingConfirmationScreen].
  const BookingConfirmationScreen({
    super.key,
    required this.booking,
    required this.durationHours,
    required this.plateNumber,
    this.lotName,
    this.slotType = SlotType.standard,
    this.notes,
    this.persistedInFirestore = false,
    this.bookingService,
    this.parkingService,
    this.firebaseAvailable = true,
    this.onSlotStatusChanged,
  });

  @override
  State<BookingConfirmationScreen> createState() =>
      _BookingConfirmationScreenState();
}

class _BookingConfirmationScreenState extends State<BookingConfirmationScreen> {
  late BookingModel _booking;
  bool _isCancelled = false;
  bool _isCancelling = false;

  String get _rtdbLotId => ParkingService.resolveRtdbLotId(_booking.lotId);

  String get _facilityTitle => (widget.lotName != null && widget.lotName!.trim().isNotEmpty)
      ? widget.lotName!.trim()
      : 'Central Plaza Smart Garage';

  @override
  void initState() {
    super.initState();
    _booking = widget.booking;
    _isCancelled = _booking.bookingStatus == BookingStatus.cancelled;
  }

  void _returnToSlots() {
    Navigator.of(context).pop(
      BookingFlowResult(booking: _booking, isCancelled: _isCancelled),
    );
  }

  String _slotTypeLabel(SlotType type, AppLocalizations l10n) {
    switch (type) {
      case SlotType.standard:
        return l10n.t('slotTypeStandardBay');
      case SlotType.evCharging:
        return l10n.t('slotTypeEvBay');
      case SlotType.disabled:
        return l10n.t('slotTypeAdaBay');
    }
  }

  Future<void> _cancelReservation(BuildContext sheetContext) async {
    if (_isCancelling || _isCancelled) {
      return;
    }

    setState(() {
      _isCancelling = true;
    });

    try {
      BookingModel updated = _booking.copyWith(
        bookingStatus: BookingStatus.cancelled,
        paymentStatus: _booking.paymentStatus == PaymentStatus.paid
            ? PaymentStatus.refunded
            : _booking.paymentStatus,
      );

      final hasLiveFirebase = widget.firebaseAvailable && Firebase.apps.isNotEmpty;

      if (widget.persistedInFirestore &&
          (widget.bookingService != null || hasLiveFirebase)) {
        final bs = widget.bookingService ?? BookingService();
        try {
          updated = await bs
              .cancelBooking(_booking.bookingId)
              .timeout(const Duration(seconds: 6));
        } on FirebaseException {
          await _releaseRtdbSlot();
        } on TimeoutException {
          await _releaseRtdbSlot();
        }
      } else if (widget.parkingService != null || hasLiveFirebase) {
        await _releaseRtdbSlot();
      }

      if (!mounted) {
        return;
      }

      setState(() {
        _booking = updated;
        _isCancelled = true;
        _isCancelling = false;
      });
      AppStateScope.maybeOf(context)?.markBookingCancelled(_booking.bookingId);
      widget.onSlotStatusChanged?.call(SlotStatus.available);

      if (sheetContext.mounted && Navigator.of(sheetContext).canPop()) {
        Navigator.of(sheetContext).pop();
      }

      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.bookingCancelledMessage(_booking.slotId)),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isCancelling = false;
      });
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.cancelBookingError(error)),
        ),
      );
    }
  }

  Future<void> _releaseRtdbSlot() async {
    final ps = widget.parkingService ?? ParkingService();
    try {
      await ps
          .updateSlotStatus(
            lotId: _rtdbLotId,
            slotId: _booking.slotId,
            status: SlotStatus.available,
          )
          .timeout(const Duration(seconds: 5));
    } on FirebaseException catch (error) {
      if (error.code != 'no-app') {
        rethrow;
      }
    }
  }

  void _showActiveBookingSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: CadColors.panelBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        final l10n = AppLocalizations.of(sheetContext);
        final isGraceExpired = _booking.isGracePeriodExpired();
        final statusColor =
            _isCancelled ? CadColors.occupied : CadColors.vacant;
        final maxHeight = MediaQuery.of(sheetContext).size.height * 0.85;

        return Theme(
          data: AppTheme.darkTheme.copyWith(
            scaffoldBackgroundColor: CadColors.scaffoldBg,
          ),
          child: SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: CadColors.borderBright,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(
                          Icons.confirmation_number_outlined,
                          color: CadColors.cyan,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            l10n.t('activeBookingPassTitle'),
                            style: const TextStyle(
                              color: CadColors.textStrong,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withAlpha(32),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: statusColor.withAlpha(140)),
                          ),
                          child: Text(
                            l10n.bookingStatusLabel(
                              _booking.bookingStatus.value,
                            ),
                            style: TextStyle(
                              color: statusColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: l10n.t('close'),
                          onPressed: () => Navigator.of(sheetContext).pop(),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: CadColors.textStrong,
                            size: 20,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: CadColors.panelInset,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: CadColors.borderSubtle),
                          ),
                          child: Column(
                            children: [
                              _SummaryDetailRow(
                                label: l10n.t('bookingIdFieldLabel'),
                                value: _booking.bookingId,
                                monospace: true,
                              ),
                              const Divider(
                                height: 14,
                                color: CadColors.borderSubtle,
                              ),
                              _SummaryDetailRow(
                                label: l10n.t('facilityAndBayLabel'),
                                value: '$_facilityTitle • ${_booking.slotId}',
                              ),
                              const Divider(
                                height: 14,
                                color: CadColors.borderSubtle,
                              ),
                              _SummaryDetailRow(
                                label: l10n.t('arrivalWindowLabel'),
                                value:
                                    '${l10n.formatDateTime(_booking.startTime)} – ${l10n.formatDateTime(_booking.endTime)}',
                              ),
                              const Divider(
                                height: 14,
                                color: CadColors.borderSubtle,
                              ),
                              _SummaryDetailRow(
                                label: l10n.t('gracePeriodLabel'),
                                value: _isCancelled
                                    ? l10n.t('cancelledStatusWord')
                                    : (isGraceExpired
                                        ? l10n.t('graceExpiredLabel')
                                        : l10n.t('graceActiveLabel')),
                                valueColor: _isCancelled
                                    ? CadColors.occupied
                                    : (isGraceExpired
                                        ? CadColors.reserved
                                        : CadColors.vacant),
                              ),
                              const Divider(
                                height: 14,
                                color: CadColors.borderSubtle,
                              ),
                              _SummaryDetailRow(
                                label: l10n.t('gateTokenLabel'),
                                value: _booking.qrCode,
                                monospace: true,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (!_isCancelled) ...[
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _isCancelling
                                  ? null
                                  : () => _cancelReservation(sheetContext),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: CadColors.occupied.withAlpha(24),
                                foregroundColor: CadColors.occupied,
                                side: const BorderSide(color: CadColors.occupied),
                                minimumSize: const Size(0, 46),
                              ),
                              icon: const Icon(Icons.cancel_outlined, size: 18),
                              label: Text(
                                _isCancelling
                                    ? l10n.t('cancelling')
                                    : l10n.t('cancelReservationButton'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: OutlinedButton(
                            key: const Key('active_booking_close_button'),
                            onPressed: () => Navigator.of(sheetContext).pop(),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: const Color(0xFF1E2430),
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Color(0xFF3A4558)),
                              minimumSize: const Size(0, 46),
                            ),
                            child: Text(l10n.t('close')),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final accentColor = _isCancelled ? CadColors.occupied : CadColors.vacant;
    final durationLabel = l10n.hoursFullLabel(widget.durationHours);
    final statusLabel = l10n.bookingStatusLabel(_booking.bookingStatus.value);
    final isDemoPayment = _booking.hasDemoPaymentMetadata;
    final paymentLabel = isDemoPayment
        ? l10n.maskedCardPaymentStatus(
            cardLast4: _booking.cardLast4,
            isDemoPaid: true,
          )
        : l10n.paymentStatusText(_booking.paymentStatus.value).toUpperCase();
    final trimmedNotes = widget.notes?.trim() ?? '';

    return Theme(
      data: AppTheme.darkTheme.copyWith(
        scaffoldBackgroundColor: CadColors.scaffoldBg,
        appBarTheme: AppTheme.darkTheme.appBarTheme.copyWith(
          backgroundColor: CadColors.panelBg,
          foregroundColor: CadColors.textStrong,
          titleTextStyle: AppTheme.darkTheme.appBarTheme.titleTextStyle
              ?.copyWith(
            color: CadColors.textStrong,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        colorScheme: AppTheme.darkTheme.colorScheme.copyWith(
          primary: CadColors.vacant,
          onPrimary: CadColors.scaffoldBg,
          surface: CadColors.panelBg,
          onSurface: CadColors.textStrong,
          onSurfaceVariant: CadColors.textMuted,
        ),
      ),
      child: PopScope<BookingFlowResult>(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) {
            _returnToSlots();
          }
        },
        child: Scaffold(
          backgroundColor: CadColors.scaffoldBg,
          appBar: AppBar(
            backgroundColor: CadColors.panelBg,
            foregroundColor: CadColors.textStrong,
            iconTheme: const IconThemeData(color: CadColors.textStrong),
            elevation: 0,
            leading: IconButton(
              tooltip: l10n.t('backToSlotsTooltip'),
              onPressed: _returnToSlots,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            title: Text(
              _isCancelled
                  ? l10n.t('bookingCancelledTitle')
                  : l10n.t('bookingConfirmationTitle'),
              style: const TextStyle(
                color: CadColors.textStrong,
                fontWeight: FontWeight.w700,
                fontSize: 18,
              ),
            ),
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Confirmation Hero Banner
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: CadColors.panelBg,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: accentColor.withAlpha(110),
                                ),
                              ),
                              child: Column(
                                children: [
                                  Container(
                                    width: 64,
                                    height: 64,
                                    decoration: BoxDecoration(
                                      color: accentColor.withAlpha(32),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: accentColor.withAlpha(140),
                                      ),
                                    ),
                                    child: Icon(
                                      _isCancelled
                                          ? Icons.event_busy_rounded
                                          : Icons.check_circle_rounded,
                                      size: 34,
                                      color: accentColor,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    _isCancelled
                                        ? l10n.t('bookingCancelledTitle')
                                        : l10n.t('bookingConfirmedTitle'),
                                    style: const TextStyle(
                                      color: CadColors.textStrong,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _isCancelled
                                        ? l10n.slotCancelledSubtitle(
                                            _booking.slotId,
                                          )
                                        : l10n.slotReservedSubtitle(
                                            _booking.slotId,
                                          ),
                                    style: const TextStyle(
                                      color: CadColors.textMuted,
                                      fontSize: 13.5,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 14),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      _StatusBadge(
                                        label: statusLabel,
                                        color: accentColor,
                                      ),
                                      _StatusBadge(
                                        label: paymentLabel,
                                        color: CadColors.cyan,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Reservation Details Card
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: CadColors.panelBg,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: CadColors.borderSubtle,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    l10n.t('reservationSummarySection'),
                                    style: const TextStyle(
                                      color: CadColors.cyan,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  _SummaryDetailRow(
                                    label: l10n.t('bookingIdFieldLabel'),
                                    value: _booking.bookingId,
                                    monospace: true,
                                  ),
                                  const Divider(
                                    height: 20,
                                    color: CadColors.borderSubtle,
                                  ),
                                  _SummaryDetailRow(
                                    label: l10n.t('facilityLabel'),
                                    value: _facilityTitle,
                                  ),
                                  const Divider(
                                    height: 20,
                                    color: CadColors.borderSubtle,
                                  ),
                                  _SummaryDetailRow(
                                    label: l10n.t('lotIdFieldLabel'),
                                    value: _booking.lotId,
                                    monospace: true,
                                  ),
                                  const Divider(
                                    height: 20,
                                    color: CadColors.borderSubtle,
                                  ),
                                  _SummaryDetailRow(
                                    label: l10n.t('spotIdLabel'),
                                    value: _booking.slotId,
                                    monospace: true,
                                    valueColor: CadColors.cyan,
                                  ),
                                  const Divider(
                                    height: 20,
                                    color: CadColors.borderSubtle,
                                  ),
                                  _SummaryDetailRow(
                                    label: l10n.t('slotTypeFieldLabel'),
                                    value: _slotTypeLabel(widget.slotType, l10n),
                                    icon: AppTheme.slotTypeIcon(
                                      widget.slotType,
                                    ),
                                  ),
                                  const Divider(
                                    height: 20,
                                    color: CadColors.borderSubtle,
                                  ),
                                  _SummaryDetailRow(
                                    label: l10n.t('vehiclePlateLabel'),
                                    value: widget.plateNumber,
                                    monospace: true,
                                  ),
                                  if (trimmedNotes.isNotEmpty) ...[
                                    const Divider(
                                      height: 20,
                                      color: CadColors.borderSubtle,
                                    ),
                                    _SummaryDetailRow(
                                      label: l10n.t('notesFieldLabel'),
                                      value: trimmedNotes,
                                    ),
                                  ],
                                  const Divider(
                                    height: 20,
                                    color: CadColors.borderSubtle,
                                  ),
                                  _SummaryDetailRow(
                                    label: l10n.t('durationLabel'),
                                    value: durationLabel,
                                  ),
                                  const Divider(
                                    height: 20,
                                    color: CadColors.borderSubtle,
                                  ),
                                  _SummaryDetailRow(
                                    label: l10n.t('timeWindowLabel'),
                                    value:
                                        '${l10n.formatDateTime(_booking.startTime)} – ${l10n.formatDateTime(_booking.endTime)}',
                                  ),
                                  const Divider(
                                    height: 20,
                                    color: CadColors.borderSubtle,
                                  ),
                                  _SummaryDetailRow(
                                    label: l10n.t('paymentStatusLabel'),
                                    value: isDemoPayment
                                        ? l10n.maskedCardPaymentStatus(
                                            cardLast4: _booking.cardLast4,
                                            isDemoPaid: true,
                                          )
                                        : l10n.paymentStatusText(
                                            _booking.paymentStatus.value,
                                          ),
                                    icon: Icons.credit_card_rounded,
                                  ),
                                  const Divider(
                                    height: 20,
                                    color: CadColors.borderSubtle,
                                  ),
                                  _SummaryDetailRow(
                                    label: l10n.t('totalPriceLabel'),
                                    value: CurrencyFormatter.format(
                                      _booking.totalPrice,
                                    ),
                                    valueColor: accentColor,
                                    emphasizeValue: true,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Digital Gate Entry Pass Card
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: CadColors.panelInset,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: CadColors.borderBright,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 64,
                                    height: 64,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Icon(
                                      Icons.qr_code_2_rounded,
                                      size: 48,
                                      color: CadColors.scaffoldBg,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          l10n.t('digitalGatePassSection'),
                                          style: const TextStyle(
                                            color: CadColors.textStrong,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.7,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          _booking.qrCode,
                                          style: const TextStyle(
                                            color: CadColors.cyan,
                                            fontSize: 11.5,
                                            fontFamily: 'monospace',
                                            fontWeight: FontWeight.w600,
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          l10n.t('scanAtGateHint'),
                                          style: const TextStyle(
                                            color: CadColors.textMuted,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Pinned Footer Actions
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      decoration: const BoxDecoration(
                        color: CadColors.panelBg,
                        border: Border(
                          top: BorderSide(color: CadColors.borderSubtle),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          OutlinedButton.icon(
                            key: const Key('view_active_booking_button'),
                            onPressed: _showActiveBookingSheet,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: CadColors.cyan,
                              side: const BorderSide(color: CadColors.cyan),
                            ),
                            icon: const Icon(Icons.receipt_long_rounded),
                            label: Text(l10n.t('viewActiveBookingButton')),
                          ),
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            key: const Key('return_to_slots_button'),
                            onPressed: _returnToSlots,
                            style: FilledButton.styleFrom(
                              backgroundColor: CadColors.vacant,
                              foregroundColor: CadColors.scaffoldBg,
                            ),
                            icon: const Icon(Icons.grid_view_rounded),
                            label: Text(l10n.t('returnToSlotsButton')),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String label;
  final Color color;

  const _StatusBadge({
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: color.withAlpha(28),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withAlpha(130)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.7,
        ),
      ),
    );
  }
}

class _SummaryDetailRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData? icon;
  final Color? valueColor;
  final bool monospace;
  final bool emphasizeValue;

  const _SummaryDetailRow({
    required this.label,
    required this.value,
    this.icon,
    this.valueColor,
    this.monospace = false,
    this.emphasizeValue = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: const TextStyle(
              color: CadColors.textMuted,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 3,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: CadColors.cyan),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: valueColor ?? CadColors.textStrong,
                    fontSize: emphasizeValue ? 17 : 13.5,
                    fontWeight:
                        emphasizeValue ? FontWeight.w800 : FontWeight.w600,
                    fontFamily: monospace ? 'monospace' : null,
                    fontFeatures: AppTheme.tabularFigures,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
