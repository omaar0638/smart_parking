import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../core/app_state_controller.dart';
import '../models/booking_model.dart';
import '../models/parking_slot_model.dart';
import '../services/booking_service.dart';
import '../services/parking_service.dart';
import '../services/user_session_helper.dart';

/// Displays active **Smart Entry/Exit QR Pass** cards and completed booking
/// history streamed in real time from Firebase.
class MyBookingsScreen extends StatefulWidget {
  /// When `true`, omits the outer [Scaffold] and [AppBar] for tab embedding.
  final bool embeddedInTab;

  /// Optional pre-resolved user ID (for example, passed from [PaymentScreen]).
  final String? initialUserId;

  /// Optional [BookingService] override for testing.
  final BookingService? bookingService;

  /// Optional booking stream override for widget tests without Firebase.
  final Stream<List<BookingModel>>? bookingsStreamOverride;

  /// Optional [ParkingService] override for live bay sensor status streaming.
  final ParkingService? parkingService;

  /// Optional slot stream builder override for widget tests without Firebase.
  final Stream<ParkingSlotModel?> Function(String lotId, String slotId)?
      slotStreamBuilder;

  /// Optional clock override for deterministic countdown widget tests.
  final DateTime Function()? nowProvider;

  /// Whether Firebase is initialized and available on this device.
  final bool firebaseAvailable;

  /// Optional callback to return to the Map / Parking tab when browsing spots.
  final VoidCallback? onBrowseParking;

  /// Optional newly created booking forwarded when [PaymentScreen] pushes directly.
  final BookingModel? initialBooking;

  /// Creates a [MyBookingsScreen].
  const MyBookingsScreen({
    super.key,
    this.embeddedInTab = false,
    this.initialUserId,
    this.bookingService,
    this.bookingsStreamOverride,
    this.parkingService,
    this.slotStreamBuilder,
    this.nowProvider,
    this.firebaseAvailable = true,
    this.onBrowseParking,
    this.initialBooking,
  });

  @override
  State<MyBookingsScreen> createState() => _MyBookingsScreenState();
}

class _MyBookingsScreenState extends State<MyBookingsScreen> {
  String? _resolvedUserId;
  bool _resolvingUser = true;
  final Set<String> _releasingBookingIds = <String>{};
  final List<BookingModel> _standaloneBookings = <BookingModel>[];

  @override
  void initState() {
    super.initState();
    if (widget.initialBooking != null) {
      _standaloneBookings.add(widget.initialBooking!);
    }
    _initUserSession();
  }

  Future<void> _initUserSession() async {
    if (widget.initialUserId != null && widget.initialUserId!.isNotEmpty) {
      _resolvedUserId = widget.initialUserId;
      _resolvingUser = false;
      return;
    }

    if (widget.bookingsStreamOverride != null || !widget.firebaseAvailable) {
      _resolvedUserId = UserSessionHelper.fallbackDemoUid;
      _resolvingUser = false;
      return;
    }

    final uid = await UserSessionHelper.ensureUserId();
    if (!mounted) {
      return;
    }
    setState(() {
      _resolvedUserId = uid;
      _resolvingUser = false;
    });
  }

  String _resolveRtdbLotId(String lotId) =>
      (lotId.startsWith('osm_') || lotId.startsWith('fallback_'))
          ? ParkingService.defaultLotId
          : lotId;

  Future<void> _endParkingAndReleaseSpot(BookingModel booking) async {
    if (_releasingBookingIds.contains(booking.bookingId)) {
      return;
    }

    setState(() {
      _releasingBookingIds.add(booking.bookingId);
    });

    final hasLiveFirebase = widget.firebaseAvailable && Firebase.apps.isNotEmpty;
    final rtdbLotId = _resolveRtdbLotId(booking.lotId);

    try {
      var releasedRemotely = false;
      if (widget.bookingService != null || hasLiveFirebase) {
        final service = widget.bookingService ?? BookingService();
        try {
          await service
              .completeBooking(booking.bookingId)
              .timeout(const Duration(seconds: 6));
          releasedRemotely = true;
        } on StateError {
          // Local/RTDB-only booking: fall through to RTDB release below.
        } on FirebaseException {
          // Fall through to RTDB release below.
        } on TimeoutException {
          // Fall through to RTDB release below.
        }
      }

      if (!releasedRemotely &&
          (widget.parkingService != null || hasLiveFirebase)) {
        final ps = widget.parkingService ?? ParkingService();
        try {
          await ps
              .updateSlotStatus(
                lotId: rtdbLotId,
                slotId: booking.slotId,
                status: SlotStatus.available,
              )
              .timeout(const Duration(seconds: 5));
        } on FirebaseException catch (error) {
          if (error.code != 'no-app') {
            rethrow;
          }
        }
      }

      if (!mounted) {
        return;
      }

      AppStateScope.maybeOf(context)?.markBookingCompleted(booking.bookingId);
      for (var i = 0; i < _standaloneBookings.length; i++) {
        if (_standaloneBookings[i].bookingId == booking.bookingId) {
          _standaloneBookings[i] = _standaloneBookings[i].copyWith(
            bookingStatus: BookingStatus.completed,
            paymentStatus: PaymentStatus.paid,
          );
        }
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Parking ended. Spot ${booking.slotId} is now available.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not release spot: $error'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _releasingBookingIds.remove(booking.bookingId);
        });
      }
    }
  }

  Stream<List<BookingModel>>? _buildBookingsStream() {
    if (widget.bookingsStreamOverride != null) {
      return widget.bookingsStreamOverride;
    }
    final uid = _resolvedUserId;
    if (uid == null || uid.isEmpty) {
      return null;
    }
    if (widget.bookingService == null &&
        (!widget.firebaseAvailable || Firebase.apps.isEmpty)) {
      return null;
    }
    final service = widget.bookingService ?? BookingService();
    return service.streamUserBookings(uid);
  }

  List<BookingModel> _mergeWithLocalBookings(
    List<BookingModel> remoteBookings,
    AppStateController? appState,
  ) {
    if (widget.bookingsStreamOverride != null) {
      return remoteBookings;
    }

    final byId = <String, BookingModel>{
      for (final b in remoteBookings) b.bookingId: b,
    };

    for (final standalone in _standaloneBookings) {
      byId.putIfAbsent(standalone.bookingId, () => standalone);
    }

    if (appState != null) {
      for (final record in appState.allBookings) {
        final local = record.booking.plateNumber.isNotEmpty
            ? record.booking
            : record.booking.copyWith(plateNumber: record.plateNumber);
        byId.putIfAbsent(local.bookingId, () => local);
      }
    }

    final merged = byId.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return merged;
  }

  @override
  Widget build(BuildContext context) {
    final content = _buildBody(context);
    if (widget.embeddedInTab) {
      return content;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Bookings'),
      ),
      body: content,
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_resolvingUser) {
      return const Center(child: CircularProgressIndicator());
    }

    final appState = AppStateScope.maybeOf(context);
    final stream = _buildBookingsStream();
    if (stream == null) {
      if (appState != null || _standaloneBookings.isNotEmpty) {
        final localBookings = _mergeWithLocalBookings(
          const <BookingModel>[],
          appState,
        );
        return _buildBookingsList(context, localBookings);
      }
      return const _EmptyBookingsView(
        title: 'Firebase Not Connected',
        subtitle:
            'Connect Firebase configuration to stream live bookings and QR passes.',
      );
    }

    return StreamBuilder<List<BookingModel>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          if (appState != null) {
            final localBookings = _mergeWithLocalBookings(
              const <BookingModel>[],
              appState,
            );
            return _buildBookingsList(context, localBookings);
          }
          return _EmptyBookingsView(
            title: 'Unable to Load Bookings',
            subtitle: snapshot.error.toString(),
          );
        }

        final allBookings = _mergeWithLocalBookings(
          snapshot.data ?? const <BookingModel>[],
          appState,
        );
        return _buildBookingsList(context, allBookings);
      },
    );
  }

  Widget _buildBookingsList(
    BuildContext context,
    List<BookingModel> allBookings,
  ) {
    if (allBookings.isEmpty) {
      return _EmptyBookingsView(
        title: 'No Bookings Yet',
        subtitle:
            'Reserve an available parking spot to generate your Smart Entry/Exit QR Pass.',
        actionLabel:
            widget.onBrowseParking != null ? 'Find Parking Spot' : null,
        onAction: widget.onBrowseParking,
      );
    }

    final activeBookings = allBookings
        .where((b) => b.bookingStatus == BookingStatus.active)
        .toList();
    final pastBookings = allBookings
        .where((b) => b.bookingStatus != BookingStatus.active)
        .toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _SectionHeader(
          title: 'Active Passes (${activeBookings.length})',
          icon: Icons.qr_code_2,
        ),
        const SizedBox(height: 10),
        if (activeBookings.isEmpty)
          Card(
            elevation: 0,
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Icon(
                    Icons.local_parking_rounded,
                    size: 36,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'No active reservations',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Select an available parking spot to generate your Smart Entry/Exit QR Pass.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  if (widget.onBrowseParking != null) ...[
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      key: const Key('browse_parking_from_bookings_button'),
                      onPressed: widget.onBrowseParking,
                      icon: const Icon(Icons.map_outlined),
                      label: const Text('Find Parking Spot'),
                    ),
                  ],
                ],
              ),
            ),
          )
        else
          ...activeBookings.map(
            (booking) => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _ActiveQrPassCard(
                key: ValueKey<String>(booking.bookingId),
                booking: booking,
                isReleasing:
                    _releasingBookingIds.contains(booking.bookingId),
                onReleasePressed: () => _endParkingAndReleaseSpot(booking),
                parkingService: widget.parkingService,
                slotStreamBuilder: widget.slotStreamBuilder,
                nowProvider: widget.nowProvider,
                firebaseAvailable: widget.firebaseAvailable,
              ),
            ),
          ),
        if (pastBookings.isNotEmpty) ...[
          const SizedBox(height: 8),
          _SectionHeader(
            title: 'Completed & Past (${pastBookings.length})',
            icon: Icons.history,
          ),
          const SizedBox(height: 10),
          ...pastBookings.map(
            (booking) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _PastBookingTile(booking: booking),
            ),
          ),
        ],
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final IconData icon;

  const _SectionHeader({
    required this.title,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 20, color: theme.colorScheme.primary),
        const SizedBox(width: 8),
        Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

class _ActiveQrPassCard extends StatefulWidget {
  final BookingModel booking;
  final bool isReleasing;
  final VoidCallback onReleasePressed;
  final ParkingService? parkingService;
  final Stream<ParkingSlotModel?> Function(String lotId, String slotId)?
      slotStreamBuilder;
  final DateTime Function()? nowProvider;
  final bool firebaseAvailable;

  const _ActiveQrPassCard({
    super.key,
    required this.booking,
    required this.isReleasing,
    required this.onReleasePressed,
    this.parkingService,
    this.slotStreamBuilder,
    this.nowProvider,
    this.firebaseAvailable = true,
  });

  @override
  State<_ActiveQrPassCard> createState() => _ActiveQrPassCardState();
}

class _ActiveQrPassCardState extends State<_ActiveQrPassCard> {
  Timer? _countdownTimer;
  late DateTime _now;
  Stream<ParkingSlotModel?>? _slotStream;

  @override
  void initState() {
    super.initState();
    _now = (widget.nowProvider ?? DateTime.now)();
    _slotStream = _createSlotStream();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _now = (widget.nowProvider ?? DateTime.now)();
      });
    });
  }

  @override
  void didUpdateWidget(covariant _ActiveQrPassCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.booking.lotId != widget.booking.lotId ||
        oldWidget.booking.slotId != widget.booking.slotId ||
        oldWidget.parkingService != widget.parkingService ||
        oldWidget.slotStreamBuilder != widget.slotStreamBuilder) {
      _slotStream = _createSlotStream();
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  Stream<ParkingSlotModel?>? _createSlotStream() {
    if (widget.slotStreamBuilder != null) {
      return widget.slotStreamBuilder!(
        widget.booking.lotId,
        widget.booking.slotId,
      );
    }
    if (widget.parkingService != null ||
        (widget.firebaseAvailable && Firebase.apps.isNotEmpty)) {
      final service = widget.parkingService ?? ParkingService();
      return service.streamSlot(
        lotId: widget.booking.lotId,
        slotId: widget.booking.slotId,
      );
    }
    return null;
  }

  String _formatRemainingCountdown(DateTime endTimeUtc) {
    final remaining = endTimeUtc.toUtc().difference(_now.toUtc());
    if (remaining.isNegative || remaining == Duration.zero) {
      return '00:00:00';
    }
    final hours = remaining.inHours.toString().padLeft(2, '0');
    final minutes = (remaining.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (remaining.inSeconds % 60).toString().padLeft(2, '0');
    return '$hours:$minutes:$seconds';
  }

  Widget _buildBayStatusPill(BuildContext context, ParkingSlotModel? slot) {
    final Color pillColor;
    final IconData pillIcon;
    final String pillText;

    if (slot?.status == SlotStatus.occupied) {
      pillColor = Colors.teal.shade700;
      pillIcon = Icons.sensors;
      pillText = 'Parked • Sensor Active';
    } else if (slot?.status == SlotStatus.available) {
      pillColor = Colors.blueGrey.shade700;
      pillIcon = Icons.local_parking;
      pillText = 'Vacant • Awaiting Vehicle';
    } else {
      pillColor = Colors.amber.shade800;
      pillIcon = Icons.schedule;
      pillText = 'Reserved • Awaiting Arrival';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: pillColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: pillColor.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(pillIcon, size: 16, color: pillColor),
          const SizedBox(width: 6),
          Text(
            pillText,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: pillColor,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final booking = widget.booking;
    final isReleasing = widget.isReleasing;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final qrSeed =
        booking.qrCode.isNotEmpty ? booking.qrCode : booking.bookingId;
    final plateDisplay =
        booking.plateNumber.isNotEmpty ? booking.plateNumber : '—';
    final countdownText = _formatRemainingCountdown(booking.endTime);
    final isExpired = booking.endTime.toUtc().isBefore(_now.toUtc());

    return Card(
      elevation: 2,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(
          color: colorScheme.primary.withValues(alpha: 0.4),
          width: 1.4,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            color: colorScheme.primary,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      color: colorScheme.onPrimary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Smart Entry/Exit QR Pass',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: colorScheme.onPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.green.shade600,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'ACTIVE',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                if (_slotStream != null)
                  StreamBuilder<ParkingSlotModel?>(
                    stream: _slotStream,
                    builder: (context, slotSnapshot) {
                      return _buildBayStatusPill(context, slotSnapshot.data);
                    },
                  )
                else
                  _buildBayStatusPill(context, null),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: CustomPaint(
                    size: const Size.square(176),
                    painter: DeterministicQrPainter(data: qrSeed),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Booking ID: ${booking.bookingId}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isExpired
                        ? colorScheme.errorContainer.withValues(alpha: 0.55)
                        : colorScheme.primaryContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.timer_outlined,
                            size: 18,
                            color: isExpired
                                ? colorScheme.error
                                : colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            isExpired ? 'Time Expired' : 'Time Remaining',
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        countdownText,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: isExpired
                              ? colorScheme.error
                              : colorScheme.primary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _PassMetric(
                              label: 'Spot ID',
                              value: '${booking.slotId} (${booking.lotId})',
                            ),
                          ),
                          Expanded(
                            child: _PassMetric(
                              label: 'License Plate',
                              value: plateDisplay,
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: _PassMetric(
                              label: 'Expiry Time',
                              value: _formatLocalDateTime(booking.endTime),
                            ),
                          ),
                          Expanded(
                            child: _PassMetric(
                              label: 'Paid Amount',
                              value: '₺${booking.totalPrice.toStringAsFixed(2)}',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.tonalIcon(
                  onPressed: isReleasing ? null : widget.onReleasePressed,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: colorScheme.errorContainer,
                    foregroundColor: colorScheme.onErrorContainer,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: isReleasing
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: colorScheme.onErrorContainer,
                          ),
                        )
                      : const Icon(Icons.exit_to_app),
                  label: Text(
                    isReleasing
                        ? 'Releasing Spot...'
                        : 'End Parking & Release Spot',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PassMetric extends StatelessWidget {
  final String label;
  final String value;

  const _PassMetric({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _PastBookingTile extends StatelessWidget {
  final BookingModel booking;

  const _PastBookingTile({required this.booking});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final statusLabel = booking.bookingStatus.value.toUpperCase();
    final platePart = booking.plateNumber.isNotEmpty
        ? ' • ${booking.plateNumber}'
        : '';

    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: colorScheme.surfaceContainerHighest,
          child: Text(
            booking.slotId,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        title: Text(
          'Spot ${booking.slotId}$platePart',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text(
          'Ended ${_formatLocalDateTime(booking.endTime)} • $statusLabel',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: Text(
          '₺${booking.totalPrice.toStringAsFixed(2)}',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
            color: colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

class _EmptyBookingsView extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _EmptyBookingsView({
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.qr_code_2,
              size: 64,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 14),
            Text(
              title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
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

/// Draws a crisp, deterministic 21×21 QR-style matrix derived from [data]
/// using Flutter's [CustomPaint] with zero external package dependencies.
class DeterministicQrPainter extends CustomPainter {
  /// Seed payload (booking ID or QR payload string) encoded into the matrix.
  final String data;

  /// Creates a [DeterministicQrPainter] for [data].
  const DeterministicQrPainter({required this.data});

  static const int _gridSize = 21;

  @override
  void paint(Canvas canvas, Size size) {
    final backgroundPaint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, backgroundPaint);

    final moduleSize = size.width / _gridSize;
    final darkPaint = Paint()..color = const Color(0xFF111827);
    final matrix = _buildMatrix(data);

    for (var row = 0; row < _gridSize; row++) {
      for (var col = 0; col < _gridSize; col++) {
        if (matrix[row][col]) {
          final rect = Rect.fromLTWH(
            col * moduleSize,
            row * moduleSize,
            moduleSize + 0.35,
            moduleSize + 0.35,
          );
          canvas.drawRect(rect, darkPaint);
        }
      }
    }
  }

  List<List<bool>> _buildMatrix(String seed) {
    final grid = List<List<bool>>.generate(
      _gridSize,
      (_) => List<bool>.filled(_gridSize, false),
    );
    final reserved = List<List<bool>>.generate(
      _gridSize,
      (_) => List<bool>.filled(_gridSize, false),
    );

    void placeFinder(int startRow, int startCol) {
      for (var r = -1; r <= 7; r++) {
        for (var c = -1; c <= 7; c++) {
          final rr = startRow + r;
          final cc = startCol + c;
          if (rr < 0 || rr >= _gridSize || cc < 0 || cc >= _gridSize) {
            continue;
          }
          reserved[rr][cc] = true;
          if (r < 0 || r > 6 || c < 0 || c > 6) {
            grid[rr][cc] = false;
            continue;
          }
          final isBorder = r == 0 || r == 6 || c == 0 || c == 6;
          final isCenter = r >= 2 && r <= 4 && c >= 2 && c <= 4;
          grid[rr][cc] = isBorder || isCenter;
        }
      }
    }

    placeFinder(0, 0);
    placeFinder(0, _gridSize - 7);
    placeFinder(_gridSize - 7, 0);

    // Standard QR timing lines on row 6 and col 6.
    for (var i = 8; i < _gridSize - 8; i++) {
      reserved[6][i] = true;
      grid[6][i] = i.isEven;
      reserved[i][6] = true;
      grid[i][6] = i.isEven;
    }

    // Dark alignment anchor module.
    reserved[_gridSize - 8][8] = true;
    grid[_gridSize - 8][8] = true;

    // Deterministic FNV-1a + LCG bit stream seeded from the booking string.
    var hash = 0x811c9dc5;
    final bytes = seed.isEmpty ? [42] : seed.codeUnits;
    for (final byte in bytes) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }

    var state = hash == 0 ? 0x5A17C3 : hash;
    for (var row = 0; row < _gridSize; row++) {
      for (var col = 0; col < _gridSize; col++) {
        if (reserved[row][col]) {
          continue;
        }
        state = (state * 1664525 + 1013904223) & 0xFFFFFFFF;
        final mix = (state >> 16) ^ (row * 31 + col * 17);
        grid[row][col] = (mix & 1) == 1;
      }
    }

    return grid;
  }

  @override
  bool shouldRepaint(covariant DeterministicQrPainter oldDelegate) {
    return oldDelegate.data != data;
  }
}

String _formatLocalDateTime(DateTime dt) {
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
  final month = months[local.month - 1];
  final day = local.day.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$day $month ${local.year}, $hour:$minute';
}
