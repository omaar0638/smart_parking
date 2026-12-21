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

/// Filter options for viewing active and past parking reservations.
enum BookingsFilter {
  all,
  active,
  past,
}

/// Displays active and past parking reservations with gate pass inspection
/// and safe cancellation using frontend state + optional live Firebase sync.
class MyBookingsScreen extends StatefulWidget {
  /// Callback to return to the Map / Parking tab when browsing for a slot.
  final VoidCallback? onBrowseParking;

  /// Optional injected [BookingService] for cancelling Firestore reservations.
  final BookingService? bookingService;

  /// Optional injected [ParkingService] for releasing RTDB bay status.
  final ParkingService? parkingService;

  /// Whether Firebase is initialized and available on this device.
  final bool firebaseAvailable;

  /// Creates a [MyBookingsScreen].
  const MyBookingsScreen({
    super.key,
    this.onBrowseParking,
    this.bookingService,
    this.parkingService,
    this.firebaseAvailable = true,
  });

  @override
  State<MyBookingsScreen> createState() => _MyBookingsScreenState();
}

class _MyBookingsScreenState extends State<MyBookingsScreen> {
  BookingsFilter _filter = BookingsFilter.all;
  String? _cancellingBookingId;

  String _resolveRtdbLotId(String lotId) =>
      (lotId.startsWith('osm_') || lotId.startsWith('fallback_'))
          ? 'lot_01'
          : lotId;

  String _slotTypeLabel(SlotType type) {
    switch (type) {
      case SlotType.standard:
        return 'Standard Bay';
      case SlotType.evCharging:
        return 'EV 22kW';
      case SlotType.disabled:
        return 'ADA Accessible';
    }
  }

  String _formatWindow(DateTime start, DateTime end) {
    String fmt(DateTime dt) {
      final local = dt.toLocal();
      const months = <String>[
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      final m = months[local.month - 1];
      final d = local.day.toString().padLeft(2, '0');
      final hh = local.hour.toString().padLeft(2, '0');
      final mm = local.minute.toString().padLeft(2, '0');
      return '$m $d, $hh:$mm';
    }

    return '${fmt(start)} -> ${fmt(end)}';
  }

  Future<void> _releaseSlotIfNeeded(LocalBookingRecord record) async {
    final hasLiveFirebase = widget.firebaseAvailable && Firebase.apps.isNotEmpty;
    final rtdbLotId = _resolveRtdbLotId(record.booking.lotId);

    if (record.persistedInFirestore &&
        (widget.bookingService != null || hasLiveFirebase)) {
      final bs = widget.bookingService ?? BookingService();
      try {
        await bs
            .cancelBooking(record.booking.bookingId)
            .timeout(const Duration(seconds: 6));
        return;
      } on FirebaseException {
        // Fall through to RTDB status release.
      } on TimeoutException {
        // Fall through to RTDB status release.
      }
    }

    if (widget.parkingService != null || hasLiveFirebase) {
      final ps = widget.parkingService ?? ParkingService();
      try {
        await ps
            .updateSlotStatus(
              lotId: rtdbLotId,
              slotId: record.booking.slotId,
              status: SlotStatus.available,
            )
            .timeout(const Duration(seconds: 5));
      } on FirebaseException catch (error) {
        if (error.code != 'no-app') {
          rethrow;
        }
      }
    }
  }

  Future<void> _confirmCancelBooking(LocalBookingRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancel Reservation?'),
        content: Text(
          'Release bay ${record.booking.slotId} at ${record.facilityName}? Any paid amount will be marked refunded.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.occupiedColor,
              foregroundColor: Colors.white,
            ),
            child: const Text('Cancel Booking'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) {
      return;
    }

    final appState = AppStateScope.of(context);
    setState(() {
      _cancellingBookingId = record.booking.bookingId;
    });

    try {
      await _releaseSlotIfNeeded(record);
      if (!mounted) {
        return;
      }
      appState.markBookingCancelled(record.booking.bookingId);
      setState(() {
        _cancellingBookingId = null;
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Reservation for bay ${record.booking.slotId} has been cancelled.',
            ),
          ),
        );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _cancellingBookingId = null;
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Could not cancel reservation: $error'),
          ),
        );
    }
  }

  void _showGatePassSheet(LocalBookingRecord record) {
    final colorScheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Digital Gate Pass • ${record.booking.slotId}',
                  style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  record.facilityName,
                  style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest.withAlpha(110),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.qr_code_2_rounded,
                        size: 76,
                      ),
                      const SizedBox(height: 10),
                      SelectableText(
                        record.booking.qrCode,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Scan at GATE IN (SEC-NW) • 15-min arrival grace period',
                        textAlign: TextAlign.center,
                        style: Theme.of(sheetContext)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: Text(AppLocalizations.of(sheetContext).t('close')),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final l10n = AppLocalizations.of(context);
    final active = appState.activeBookings;
    final past = appState.pastBookings;
    final colorScheme = Theme.of(context).colorScheme;

    final showActive =
        _filter == BookingsFilter.all || _filter == BookingsFilter.active;
    final showPast =
        _filter == BookingsFilter.all || _filter == BookingsFilter.past;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('bookingsTitle')),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  l10n.activeCountBadge(active.length),
                  style: TextStyle(
                    color: colorScheme.onPrimaryContainer,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                // Filter chips row
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      key: const Key('bookings_filter_all'),
                      label: Text(l10n.allCountChip(active.length + past.length)),
                      selected: _filter == BookingsFilter.all,
                      onSelected: (_) =>
                          setState(() => _filter = BookingsFilter.all),
                    ),
                    ChoiceChip(
                      key: const Key('bookings_filter_active'),
                      label: Text(l10n.activeCountChip(active.length)),
                      selected: _filter == BookingsFilter.active,
                      onSelected: (_) =>
                          setState(() => _filter = BookingsFilter.active),
                    ),
                    ChoiceChip(
                      key: const Key('bookings_filter_past'),
                      label: Text(l10n.pastCountChip(past.length)),
                      selected: _filter == BookingsFilter.past,
                      onSelected: (_) =>
                          setState(() => _filter = BookingsFilter.past),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                if (showActive) ...[
                  Text(
                    l10n.t('activeReservations'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 10),
                  if (active.isEmpty)
                    _EmptyBookingsCard(
                      icon: Icons.local_parking_rounded,
                      title: l10n.t('noActive'),
                      subtitle: l10n.t('noActiveSubtitle'),
                      actionLabel: widget.onBrowseParking != null
                          ? l10n.t('findParkingSlot')
                          : null,
                      onAction: widget.onBrowseParking,
                    )
                  else
                    ...active.map(
                      (record) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _BookingCard(
                          record: record,
                          slotTypeLabel: _slotTypeLabel(record.slotType),
                          windowLabel: _formatWindow(
                            record.booking.startTime,
                            record.booking.endTime,
                          ),
                          isCancelling:
                              _cancellingBookingId == record.booking.bookingId,
                          onShowGatePass: () => _showGatePassSheet(record),
                          onCancel: () => _confirmCancelBooking(record),
                        ),
                      ),
                    ),
                ],

                if (showActive && showPast) const SizedBox(height: 14),

                if (showPast) ...[
                  Text(
                    l10n.t('pastReservations'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 10),
                  if (past.isEmpty)
                    _EmptyBookingsCard(
                      icon: Icons.history_rounded,
                      title: l10n.t('noPast'),
                      subtitle: l10n.t('noPastSubtitle'),
                    )
                  else
                    ...past.map(
                      (record) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _BookingCard(
                          record: record,
                          slotTypeLabel: _slotTypeLabel(record.slotType),
                          windowLabel: _formatWindow(
                            record.booking.startTime,
                            record.booking.endTime,
                          ),
                          isCancelling: false,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyBookingsCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _EmptyBookingsCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(icon, size: 36, color: colorScheme.primary),
            const SizedBox(height: 10),
            Text(
              title,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
              textAlign: TextAlign.center,
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 14),
              FilledButton.icon(
                key: const Key('browse_parking_from_bookings_button'),
                onPressed: onAction,
                icon: const Icon(Icons.map_outlined),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BookingCard extends StatelessWidget {
  final LocalBookingRecord record;
  final String slotTypeLabel;
  final String windowLabel;
  final bool isCancelling;
  final VoidCallback? onShowGatePass;
  final VoidCallback? onCancel;

  const _BookingCard({
    required this.record,
    required this.slotTypeLabel,
    required this.windowLabel,
    required this.isCancelling,
    this.onShowGatePass,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final booking = record.booking;
    final colorScheme = Theme.of(context).colorScheme;
    final isActive = booking.bookingStatus == BookingStatus.active;
    final isCancelled = booking.bookingStatus == BookingStatus.cancelled;

    final statusColor = isActive
        ? AppTheme.availableColor
        : (isCancelled ? AppTheme.occupiedColor : colorScheme.primary);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: statusColor.withAlpha(24),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: statusColor.withAlpha(130)),
                  ),
                  child: Center(
                    child: Text(
                      booking.slotId,
                      style: TextStyle(
                        color: statusColor,
                        fontFamily: 'monospace',
                        fontFeatures: AppTheme.tabularFigures,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        record.facilityName,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${booking.bookingId} • $slotTypeLabel',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontFamily: 'monospace',
                            ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withAlpha(26),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: statusColor.withAlpha(120)),
                      ),
                      child: Text(
                        booking.bookingStatus.value.toUpperCase(),
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        CurrencyFormatter.format(booking.totalPrice),
                        maxLines: 1,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              fontFamily: 'monospace',
                              fontFeatures: AppTheme.tabularFigures,
                            ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                _MetaTag(
                  icon: Icons.directions_car_outlined,
                  label: record.plateNumber,
                ),
                _MetaTag(
                  icon: Icons.schedule_rounded,
                  label:
                      '${record.durationHours} ${record.durationHours == 1 ? 'hr' : 'hrs'} • $windowLabel',
                ),
                if (record.paymentMethodLabel.trim().isNotEmpty ||
                    booking.hasDemoPaymentMetadata)
                  _MetaTag(
                    icon: Icons.credit_card_rounded,
                    label: booking.hasDemoPaymentMetadata
                        ? AppLocalizations.of(context).maskedCardPaymentStatus(
                            cardLast4: booking.cardLast4,
                            isDemoPaid: true,
                          )
                        : record.paymentMethodLabel,
                  ),
              ],
            ),
            if (isActive) ...[
              const SizedBox(height: 14),
              Builder(
                builder: (context) {
                  final l10n = AppLocalizations.of(context);
                  return Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: isCancelling ? null : onShowGatePass,
                          icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                          label: Text(l10n.t('gatePass')),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: Key('cancel_booking_${booking.bookingId}'),
                          onPressed: isCancelling ? null : onCancel,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.occupiedColor,
                            side:
                                const BorderSide(color: AppTheme.occupiedColor),
                          ),
                          icon: const Icon(Icons.cancel_outlined, size: 18),
                          label: Text(
                            isCancelling
                                ? l10n.t('cancelling')
                                : l10n.t('cancel'),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MetaTag extends StatelessWidget {
  final IconData icon;
  final String label;

  const _MetaTag({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: colorScheme.onSurfaceVariant),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
          ),
        ),
      ],
    );
  }
}
