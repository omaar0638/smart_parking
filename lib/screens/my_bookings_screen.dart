import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_localizations.dart';
import '../core/app_state_controller.dart';
import '../core/currency_formatter.dart';
import '../models/booking_model.dart';
import '../models/parking_slot_model.dart';
import '../services/booking_service.dart';
import '../services/parking_service.dart';
import '../services/user_session_helper.dart';
import '../widgets/app_theme.dart';
import '../widgets/parking_seed_data.dart';
import 'parking/slot_map_screen.dart';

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

  /// Optional callback invoked when the user taps **Book Again** on a past receipt.
  final void Function(BookingModel booking)? onRebook;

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
    this.onRebook,
  });

  @override
  State<MyBookingsScreen> createState() => _MyBookingsScreenState();
}

class _MyBookingsScreenState extends State<MyBookingsScreen> {
  String? _resolvedUserId;
  bool _resolvingUser = true;
  int _streamRetryAttempt = 0;
  final Set<String> _releasingBookingIds = <String>{};
  final Set<String> _cancellingBookingIds = <String>{};
  final List<BookingModel> _standaloneBookings = <BookingModel>[];
  bool _isSelectionMode = false;
  bool _isArchiving = false;
  final Set<String> _selectedPastIds = <String>{};
  final Set<String> _localHiddenIds = <String>{};
  final Set<String> _localCancelledIds = <String>{};
  final Map<String, String> _localNotesById = <String, String>{};
  Timer? _undoSnackBarTimer;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>?
      _activeSnackBarController;
  ScaffoldMessengerState? _scaffoldMessenger;

  @override
  void initState() {
    super.initState();
    if (widget.initialBooking != null) {
      _standaloneBookings.add(widget.initialBooking!);
    }
    _initUserSession();
  }

  @override
  void didUpdateWidget(covariant MyBookingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialUserId != widget.initialUserId ||
        oldWidget.firebaseAvailable != widget.firebaseAvailable ||
        oldWidget.bookingsStreamOverride != widget.bookingsStreamOverride) {
      _initUserSession();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scaffoldMessenger = ScaffoldMessenger.maybeOf(context);
  }

  @override
  void dispose() {
    _undoSnackBarTimer?.cancel();
    _undoSnackBarTimer = null;
    final controller = _activeSnackBarController;
    final messenger = _scaffoldMessenger;
    _activeSnackBarController = null;
    _scaffoldMessenger = null;
    if (controller != null && messenger != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (messenger.mounted) {
          try {
            controller.close();
          } catch (_) {}
        }
      });
    }
    super.dispose();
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

    // Never trigger silent Firebase Anonymous Sign-In from MyBookingsScreen.
    // Guest users stay strictly local-only; signed-in users already carry a uid.
    String? currentUid;
    try {
      if (Firebase.apps.isNotEmpty) {
        currentUid = FirebaseAuth.instance.currentUser?.uid;
      }
    } catch (_) {
      currentUid = null;
    }
    _resolvedUserId = currentUid;
    _resolvingUser = false;
  }

  String _resolveRtdbLotId(String lotId) =>
      ParkingService.resolveRtdbLotId(lotId);

  Future<List<ParkingSlotModel>> _loadSlotsForModify(String rtdbLotId) async {
    final hasLiveFirebase = widget.firebaseAvailable && Firebase.apps.isNotEmpty;
    if (widget.parkingService != null || hasLiveFirebase) {
      final ps = widget.parkingService ?? ParkingService();
      try {
        final remoteSlots = await ps
            .fetchSlotsOnce(rtdbLotId)
            .timeout(const Duration(seconds: 3));
        if (remoteSlots.isNotEmpty) {
          return remoteSlots;
        }
      } catch (_) {
        // Fall back to deterministic local 24-bay catalog when RTDB is unreachable.
      }
    }
    return ParkingSeedData.slotsForLot(rtdbLotId);
  }

  Future<BookingModel> _executeModifyBooking({
    required BookingModel booking,
    required DateTime newEndTimeUtc,
    required String newSlotId,
    required double newTotalPrice,
    SlotType? updatedSlotType,
  }) async {
    final hasLiveFirebase = widget.firebaseAvailable && Firebase.apps.isNotEmpty;
    final rtdbLotId = _resolveRtdbLotId(booking.lotId);
    final targetSlot = newSlotId.trim().toUpperCase();
    final previousSlot = booking.slotId.trim().toUpperCase();
    final slotChanged = targetSlot != previousSlot;

    BookingModel updated;
    if (widget.bookingService != null || hasLiveFirebase) {
      final service = widget.bookingService ?? BookingService();
      try {
        updated = await service
            .modifyBooking(
              bookingId: booking.bookingId,
              newEndTime: newEndTimeUtc,
              newSlotId: slotChanged ? targetSlot : null,
              newTotalPrice: newTotalPrice,
            )
            .timeout(const Duration(seconds: 6));
      } on StateError {
        rethrow;
      } on ArgumentError {
        rethrow;
      } on FirebaseException {
        if (slotChanged && (widget.parkingService != null || hasLiveFirebase)) {
          await _swapRtdbSlotFallback(
            rtdbLotId: rtdbLotId,
            oldSlotId: previousSlot,
            newSlotId: targetSlot,
          );
        }
        updated = booking.copyWith(
          slotId: targetSlot,
          endTime: newEndTimeUtc,
          totalPrice: newTotalPrice,
          qrCode:
              'SPMS|${booking.bookingId}|$rtdbLotId|$targetSlot|${booking.startTime.toUtc().millisecondsSinceEpoch}',
        );
      } on TimeoutException {
        if (slotChanged && (widget.parkingService != null || hasLiveFirebase)) {
          await _swapRtdbSlotFallback(
            rtdbLotId: rtdbLotId,
            oldSlotId: previousSlot,
            newSlotId: targetSlot,
          );
        }
        updated = booking.copyWith(
          slotId: targetSlot,
          endTime: newEndTimeUtc,
          totalPrice: newTotalPrice,
          qrCode:
              'SPMS|${booking.bookingId}|$rtdbLotId|$targetSlot|${booking.startTime.toUtc().millisecondsSinceEpoch}',
        );
      }
    } else {
      updated = booking.copyWith(
        slotId: targetSlot,
        endTime: newEndTimeUtc,
        totalPrice: newTotalPrice,
        qrCode:
            'SPMS|${booking.bookingId}|$rtdbLotId|$targetSlot|${booking.startTime.toUtc().millisecondsSinceEpoch}',
      );
    }

    if (!mounted) {
      return updated;
    }

    AppStateScope.maybeOf(context)?.updateBookingRecord(
      updated,
      previousSlotId: previousSlot,
      updatedSlotType: updatedSlotType,
    );
    setState(() {
      for (var i = 0; i < _standaloneBookings.length; i++) {
        if (_standaloneBookings[i].bookingId == updated.bookingId) {
          _standaloneBookings[i] = updated;
        }
      }
    });

    return updated;
  }

  Future<void> _swapRtdbSlotFallback({
    required String rtdbLotId,
    required String oldSlotId,
    required String newSlotId,
  }) async {
    final ps = widget.parkingService ?? ParkingService();
    try {
      await ps
          .updateSlotStatus(
            lotId: rtdbLotId,
            slotId: oldSlotId,
            status: SlotStatus.available,
          )
          .timeout(const Duration(seconds: 5));
      await ps
          .updateSlotStatus(
            lotId: rtdbLotId,
            slotId: newSlotId,
            status: SlotStatus.reserved,
          )
          .timeout(const Duration(seconds: 5));
    } on FirebaseException catch (error) {
      if (error.code != 'no-app') {
        rethrow;
      }
    }
  }

  Future<void> _openModifyBookingSheet(BookingModel booking) async {
    final rtdbLotId = _resolveRtdbLotId(booking.lotId);
    final slots = await _loadSlotsForModify(rtdbLotId);
    if (!mounted) {
      return;
    }

    final result = await showModalBottomSheet<BookingModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _ModifyBookingSheet(
        booking: booking,
        knownSlots: slots,
        nowProvider: widget.nowProvider,
        onSubmit: ({
          required DateTime newEndTimeUtc,
          required String newSlotId,
          required double newTotalPrice,
          SlotType? updatedSlotType,
        }) {
          return _executeModifyBooking(
            booking: booking,
            newEndTimeUtc: newEndTimeUtc,
            newSlotId: newSlotId,
            newTotalPrice: newTotalPrice,
            updatedSlotType: updatedSlotType,
          );
        },
      ),
    );

    if (!mounted || result == null) {
      return;
    }

    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '${l10n.t('bookingModifiedSuccess')} (${result.slotId})',
          ),
        ),
      );
  }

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

      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.spotReleasedMessage(booking.slotId)),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.releaseSpotError(error)),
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

  Future<void> _confirmAndCancelBooking(BookingModel booking) async {
    if (_cancellingBookingIds.contains(booking.bookingId) ||
        _releasingBookingIds.contains(booking.bookingId) ||
        booking.bookingStatus != BookingStatus.active) {
      return;
    }

    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return Directionality(
          textDirection: l10n.textDirection,
          child: AlertDialog(
            title: Text(l10n.t('cancelBookingConfirmTitle')),
            content: Text(l10n.t('cancelBookingConfirmBody')),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l10n.t('keepBookingButton')),
              ),
              FilledButton(
                key: const Key('confirm_cancel_booking_dialog_button'),
                style: FilledButton.styleFrom(
                  backgroundColor: colorScheme.error,
                  foregroundColor: colorScheme.onError,
                ),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.t('cancelReservationButton')),
              ),
            ],
          ),
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    setState(() {
      _cancellingBookingIds.add(booking.bookingId);
    });

    final hasLiveFirebase = widget.firebaseAvailable && Firebase.apps.isNotEmpty;
    final rtdbLotId = _resolveRtdbLotId(booking.lotId);

    try {
      var cancelledRemotely = false;
      if (widget.bookingService != null || hasLiveFirebase) {
        final service = widget.bookingService ?? BookingService();
        try {
          await service
              .cancelBooking(booking.bookingId)
              .timeout(const Duration(seconds: 6));
          cancelledRemotely = true;
        } on StateError {
          // Local/RTDB-only booking: fall through to RTDB release below.
        } on FirebaseException {
          // Fall through to RTDB release below.
        } on TimeoutException {
          // Fall through to RTDB release below.
        }
      }

      if (!cancelledRemotely &&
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

      AppStateScope.maybeOf(context)?.markBookingCancelled(booking.bookingId);
      for (var i = 0; i < _standaloneBookings.length; i++) {
        if (_standaloneBookings[i].bookingId == booking.bookingId) {
          final current = _standaloneBookings[i];
          _standaloneBookings[i] = current.copyWith(
            bookingStatus: BookingStatus.cancelled,
            paymentStatus: current.paymentStatus == PaymentStatus.paid
                ? PaymentStatus.refunded
                : current.paymentStatus,
          );
        }
      }
      if (widget.bookingsStreamOverride != null) {
        _localCancelledIds.add(booking.bookingId);
      }

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.bookingCancelledMessage(booking.slotId)),
          ),
        );
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.cancelBookingError(error)),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
    } finally {
      if (mounted) {
        setState(() {
          _cancellingBookingIds.remove(booking.bookingId);
        });
      }
    }
  }

  Stream<List<BookingModel>>? _buildBookingsStream() {
    if (widget.bookingsStreamOverride != null) {
      return widget.bookingsStreamOverride;
    }
    if (AppStateScope.maybeOf(context)?.isGuest == true) {
      return null;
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

    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('bookingsTitle')),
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
      final l10n = AppLocalizations.of(context);
      return _EmptyBookingsView(
        title: l10n.t('firebaseNotConnectedTitle'),
        subtitle: l10n.t('firebaseNotConnectedBookingsSub'),
      );
    }

    return StreamBuilder<List<BookingModel>>(
      key: ValueKey<int>(_streamRetryAttempt),
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          final l10n = AppLocalizations.of(context);
          if (appState != null) {
            final localBookings = _mergeWithLocalBookings(
              const <BookingModel>[],
              appState,
            );
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: MaterialBanner(
                    key: const Key('bookings_error_banner'),
                    content: Text(l10n.t('bookingsLoadError')),
                    leading: const Icon(
                      Icons.cloud_off_rounded,
                      color: AppTheme.occupiedColor,
                    ),
                    actions: [
                      TextButton(
                        key: const Key('bookings_retry_button'),
                        onPressed: () {
                          setState(() {
                            _streamRetryAttempt++;
                          });
                        },
                        child: Text(l10n.t('retry')),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _buildBookingsList(context, localBookings),
                ),
              ],
            );
          }
          return _EmptyBookingsView(
            title: l10n.t('bookingsLoadError'),
            subtitle: snapshot.error.toString(),
            actionLabel: l10n.t('retry'),
            onAction: () {
              setState(() {
                _streamRetryAttempt++;
              });
            },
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

  void _enterSelectionMode([String? initialBookingId]) {
    if (_isArchiving) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _isSelectionMode = true;
      if (initialBookingId != null && initialBookingId.isNotEmpty) {
        _selectedPastIds.add(initialBookingId);
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelectionMode = false;
      _selectedPastIds.clear();
    });
  }

  void _togglePastSelection(String bookingId) {
    if (_isArchiving) {
      return;
    }
    setState(() {
      if (_selectedPastIds.contains(bookingId)) {
        _selectedPastIds.remove(bookingId);
      } else {
        _selectedPastIds.add(bookingId);
      }
    });
  }

  void _toggleSelectAll(List<BookingModel> pastBookings) {
    if (_isArchiving || pastBookings.isEmpty) {
      return;
    }
    final allIds = pastBookings.map((b) => b.bookingId).toSet();
    final allSelected =
        allIds.isNotEmpty && allIds.every(_selectedPastIds.contains);
    setState(() {
      if (allSelected) {
        _selectedPastIds.clear();
      } else {
        _selectedPastIds
          ..clear()
          ..addAll(allIds);
      }
    });
  }

  BookingModel _applyLocalOverrides(BookingModel booking) {
    final useOverrideOverlay = widget.bookingsStreamOverride != null;
    final overrideNote =
        useOverrideOverlay ? _localNotesById[booking.bookingId] : null;
    final hiddenLocally =
        useOverrideOverlay && _localHiddenIds.contains(booking.bookingId);
    final cancelledLocally =
        useOverrideOverlay && _localCancelledIds.contains(booking.bookingId);
    if (overrideNote == null && !hiddenLocally && !cancelledLocally) {
      return booking;
    }
    return booking.copyWith(
      bookingStatus:
          cancelledLocally ? BookingStatus.cancelled : booking.bookingStatus,
      paymentStatus:
          (cancelledLocally && booking.paymentStatus == PaymentStatus.paid)
              ? PaymentStatus.refunded
              : booking.paymentStatus,
      hiddenByUser: booking.hiddenByUser || hiddenLocally,
      userNote: overrideNote ?? booking.userNote,
    );
  }

  Future<void> _confirmAndArchiveSelected(
    List<String> targetIds, {
    required bool isClearAll,
  }) async {
    final ids = targetIds.where((id) => id.isNotEmpty).toSet().toList();
    if (ids.isEmpty || _isArchiving) {
      return;
    }

    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: l10n.textDirection,
        child: AlertDialog(
          title: Text(
            isClearAll
                ? l10n.t('clearHistoryConfirmTitle')
                : l10n.t('archiveConfirmTitle'),
          ),
          content: Text(
            isClearAll
                ? l10n.t('clearHistoryConfirmBody')
                : l10n.t('archiveConfirmBody'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.t('cancel')),
            ),
            FilledButton(
              key: const Key('confirm_archive_bookings_button'),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.t('remove')),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) {
      return;
    }

    await _setBookingsArchived(ids, hidden: true, showUndo: true);
  }

  Future<void> _setBookingsArchived(
    List<String> ids, {
    required bool hidden,
    required bool showUndo,
  }) async {
    if (ids.isEmpty || _isArchiving) {
      return;
    }

    setState(() {
      _isArchiving = true;
    });

    final hasLiveFirebase = widget.firebaseAvailable && Firebase.apps.isNotEmpty;
    final capturedAppState = AppStateScope.maybeOf(context);
    final capturedService = widget.bookingService ??
        (hasLiveFirebase ? BookingService() : null);
    final capturedMessenger =
        ScaffoldMessenger.maybeOf(context) ?? _scaffoldMessenger;
    final capturedUserId = _resolvedUserId;
    final capturedL10n = AppLocalizations.of(context);

    try {
      if (capturedService != null) {
        try {
          await capturedService
              .setBookingsHiddenByUser(
                bookingIds: ids,
                hidden: hidden,
                userId: capturedUserId,
              )
              .timeout(const Duration(seconds: 6));
        } on StateError {
          // Local/preview-only booking record: continue updating local state.
        } on FirebaseException {
          if (hasLiveFirebase) {
            rethrow;
          }
        }
      }

      if (!mounted) {
        return;
      }

      capturedAppState?.setBookingsHiddenByUser(
        ids,
        hidden: hidden,
      );
      setState(() {
        for (var i = 0; i < _standaloneBookings.length; i++) {
          if (ids.contains(_standaloneBookings[i].bookingId)) {
            _standaloneBookings[i] = _standaloneBookings[i].copyWith(
              hiddenByUser: hidden,
              hiddenAt: hidden ? DateTime.now().toUtc() : null,
              clearHiddenAt: !hidden,
            );
          }
        }
        if (hidden) {
          _localHiddenIds.addAll(ids);
          _selectedPastIds.removeAll(ids);
          _isSelectionMode = false;
        } else {
          _localHiddenIds.removeAll(ids);
        }
      });

      if (showUndo && hidden && capturedMessenger != null) {
        _undoSnackBarTimer?.cancel();
        _undoSnackBarTimer = null;
        capturedMessenger.removeCurrentSnackBar();
        late final ScaffoldFeatureController<SnackBar, SnackBarClosedReason>
            controller;
        controller = capturedMessenger.showSnackBar(
          SnackBar(
            content: Text(capturedL10n.archivedCountMessage(ids.length)),
            duration: const Duration(seconds: 5),
            persist: false,
            dismissDirection: DismissDirection.horizontal,
            action: SnackBarAction(
              label: capturedL10n.t('undo'),
              onPressed: () {
                _undoSnackBarTimer?.cancel();
                _undoSnackBarTimer = null;
                if (identical(_activeSnackBarController, controller)) {
                  _activeSnackBarController = null;
                }
                unawaited(
                  _restoreArchivedFromUndo(
                    ids,
                    appState: capturedAppState,
                    service: capturedService,
                    userId: capturedUserId,
                  ),
                );
              },
            ),
          ),
        );
        _activeSnackBarController = controller;
        _undoSnackBarTimer = Timer(const Duration(seconds: 5), () {
          _undoSnackBarTimer = null;
          if (identical(_activeSnackBarController, controller)) {
            _activeSnackBarController = null;
          }
          try {
            controller.close();
          } catch (_) {}
        });
        unawaited(
          controller.closed.then((_) {
            if (identical(_activeSnackBarController, controller)) {
              _undoSnackBarTimer?.cancel();
              _undoSnackBarTimer = null;
              _activeSnackBarController = null;
            }
          }),
        );
      }
    } catch (_) {
      if (!mounted) {
        return;
      }
      final l10n = AppLocalizations.of(context);
      (ScaffoldMessenger.maybeOf(context) ?? capturedMessenger)
        ?..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.t('archiveError')),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
    } finally {
      if (mounted) {
        setState(() {
          _isArchiving = false;
        });
      }
    }
  }

  Future<void> _restoreArchivedFromUndo(
    List<String> ids, {
    required AppStateController? appState,
    required BookingService? service,
    required String? userId,
  }) async {
    if (ids.isEmpty) {
      return;
    }
    try {
      if (service != null) {
        try {
          await service
              .setBookingsHiddenByUser(
                bookingIds: ids,
                hidden: false,
                userId: userId,
              )
              .timeout(const Duration(seconds: 6));
        } on StateError {
          // Local/preview-only booking record: continue restoring local state.
        } on FirebaseException {
          // Best-effort undo restoration.
        }
      }
    } catch (_) {
      // Fall through to local state restore so driver never gets stuck.
    }

    appState?.setBookingsHiddenByUser(ids, hidden: false);
    if (!mounted) {
      return;
    }
    setState(() {
      for (var i = 0; i < _standaloneBookings.length; i++) {
        if (ids.contains(_standaloneBookings[i].bookingId)) {
          _standaloneBookings[i] = _standaloneBookings[i].copyWith(
            hiddenByUser: false,
            clearHiddenAt: true,
          );
        }
      }
      _localHiddenIds.removeAll(ids);
    });
  }

  Future<BookingModel> _savePersonalNote(
    BookingModel booking,
    String rawNote,
  ) async {
    final sanitized = BookingService.sanitizeUserNote(rawNote);
    final hasLiveFirebase = widget.firebaseAvailable && Firebase.apps.isNotEmpty;
    BookingModel updated = booking.copyWith(userNote: sanitized);

    if (widget.bookingService != null || hasLiveFirebase) {
      final service = widget.bookingService ?? BookingService();
      try {
        updated = await service
            .updateBookingUserNote(
              bookingId: booking.bookingId,
              note: sanitized,
              userId: _resolvedUserId,
            )
            .timeout(const Duration(seconds: 6));
      } on StateError {
        // Local/preview-only booking: keep local note update.
      } on FirebaseException {
        if (hasLiveFirebase) {
          rethrow;
        }
      }
    }

    if (!mounted) {
      return updated;
    }

    AppStateScope.maybeOf(context)?.updateBookingUserNote(
      bookingId: booking.bookingId,
      note: updated.userNote,
    );
    setState(() {
      _localNotesById[booking.bookingId] = updated.userNote;
      for (var i = 0; i < _standaloneBookings.length; i++) {
        if (_standaloneBookings[i].bookingId == booking.bookingId) {
          _standaloneBookings[i] = _standaloneBookings[i].copyWith(
            userNote: updated.userNote,
          );
        }
      }
    });

    return updated;
  }

  Future<void> _openReceiptSheet(BookingModel booking) async {
    if (_isSelectionMode) {
      _togglePastSelection(booking.bookingId);
      return;
    }

    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _PastBookingReceiptSheet(
        booking: _applyLocalOverrides(booking),
        onRebook: () {
          Navigator.of(context).pop('rebook');
        },
        onSaveNote: (note) => _savePersonalNote(booking, note),
      ),
    );

    if (!mounted || result != 'rebook') {
      return;
    }

    await _handleRebook(booking);
  }

  Future<void> _handleRebook(BookingModel booking) async {
    if (widget.onRebook != null) {
      widget.onRebook!(booking);
      return;
    }

    final targetId = booking.lotId.trim();
    final normalizedId = ParkingService.normalizeLotId(targetId);
    final knownLots = ParkingSeedData.sampleLots;
    final matched = knownLots.where(
      (l) => (l.id == targetId || l.id == normalizedId) && l.isActive,
    );
    if (matched.isEmpty) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).t('rebookLotUnavailable')),
          ),
        );
      return;
    }

    final lot = matched.first;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SlotMapScreen(
          lotId: lot.id,
          lot: lot,
          parkingService: widget.parkingService,
          firebaseAvailable: widget.firebaseAvailable,
          initialSlotId: booking.slotId.isNotEmpty ? booking.slotId : null,
          initialPlateNumber:
              booking.plateNumber.isNotEmpty ? booking.plateNumber : null,
        ),
      ),
    );
  }

  Widget _buildBookingsList(
    BuildContext context,
    List<BookingModel> allBookings,
  ) {
    final l10n = AppLocalizations.of(context);
    final hydrated = allBookings.map(_applyLocalOverrides).toList();
    final activeBookings = hydrated
        .where((b) => b.bookingStatus == BookingStatus.active)
        .toList();
    final pastBookings = hydrated
        .where(
          (b) =>
              b.bookingStatus != BookingStatus.active && !b.hiddenByUser,
        )
        .toList();

    if (activeBookings.isEmpty && pastBookings.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: _EmptyBookingsView(
              title: l10n.t('noBookingsYetTitle'),
              subtitle: l10n.t('noBookingsYetSub'),
              actionLabel: widget.onBrowseParking != null
                  ? l10n.t('findParkingSpot')
                  : null,
              onAction: widget.onBrowseParking,
            ),
          ),
        ),
      );
    }

    final visiblePastIds = pastBookings.map((b) => b.bookingId).toSet();
    final activeSelectedIds = _selectedPastIds
        .where(visiblePastIds.contains)
        .toList(growable: false);
    final allSelected = pastBookings.isNotEmpty &&
        activeSelectedIds.length == pastBookings.length;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _SectionHeader(
          title: l10n.activePassesHeader(activeBookings.length),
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
                    l10n.t('noActive'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.t('activeReservationEmptySub'),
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
                      label: Text(l10n.t('findParkingSpot')),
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
                isCancelling:
                    _cancellingBookingIds.contains(booking.bookingId),
                onModifyPressed: () => _openModifyBookingSheet(booking),
                onCancelPressed: () => _confirmAndCancelBooking(booking),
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
          _PastSectionHeader(
            title: l10n.completedPastHeader(pastBookings.length),
            isSelectionMode: _isSelectionMode,
            isBusy: _isArchiving,
            selectedCount: activeSelectedIds.length,
            allSelected: allSelected,
            onEnterSelection: () => _enterSelectionMode(),
            onExitSelection: _exitSelectionMode,
            onToggleSelectAll: () => _toggleSelectAll(pastBookings),
            onRemoveSelected: () => _confirmAndArchiveSelected(
              activeSelectedIds,
              isClearAll: false,
            ),
            onClearHistory: () => _confirmAndArchiveSelected(
              visiblePastIds.toList(growable: false),
              isClearAll: true,
            ),
          ),
          const SizedBox(height: 10),
          ...pastBookings.map(
            (booking) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _PastBookingTile(
                key: Key('past_booking_tile_${booking.bookingId}'),
                booking: booking,
                isSelectionMode: _isSelectionMode,
                isSelected: _selectedPastIds.contains(booking.bookingId),
                onTap: () => _openReceiptSheet(booking),
                onLongPress: () => _enterSelectionMode(booking.bookingId),
                onToggleSelect: () => _togglePastSelection(booking.bookingId),
              ),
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
        Expanded(
          child: Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}

class _ActiveQrPassCard extends StatefulWidget {
  final BookingModel booking;
  final bool isReleasing;
  final bool isCancelling;
  final VoidCallback onModifyPressed;
  final VoidCallback onCancelPressed;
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
    this.isCancelling = false,
    required this.onModifyPressed,
    required this.onCancelPressed,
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
    final rtdbLotId = ParkingService.resolveRtdbLotId(widget.booking.lotId);
    if (widget.slotStreamBuilder != null) {
      return widget.slotStreamBuilder!(
        rtdbLotId,
        widget.booking.slotId,
      );
    }
    if (widget.parkingService != null ||
        (widget.firebaseAvailable && Firebase.apps.isNotEmpty)) {
      final service = widget.parkingService ?? ParkingService();
      return service.streamSlot(
        lotId: rtdbLotId,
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
    final l10n = AppLocalizations.of(context);
    final Color pillColor;
    final IconData pillIcon;
    final String pillText;

    if (slot?.status == SlotStatus.occupied) {
      pillColor = Colors.teal.shade700;
      pillIcon = Icons.sensors;
      pillText = l10n.t('parkedSensorActive');
    } else if (slot?.status == SlotStatus.available) {
      pillColor = Colors.blueGrey.shade700;
      pillIcon = Icons.local_parking;
      pillText = l10n.t('vacantAwaitingVehicle');
    } else {
      pillColor = Colors.amber.shade800;
      pillIcon = Icons.schedule;
      pillText = l10n.t('reservedAwaitingArrival');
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

  String _compactBookingId(String id) {
    final trimmed = id.trim();
    if (trimmed.length <= 12) {
      return trimmed;
    }
    return '#${trimmed.substring(0, 4)}…${trimmed.substring(trimmed.length - 4)}';
  }

  Future<void> _copyBookingId(
    BuildContext context,
    String bookingId,
    AppLocalizations l10n,
  ) async {
    await Clipboard.setData(ClipboardData(text: bookingId));
    if (!context.mounted) {
      return;
    }
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.t('copiedId')),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final booking = widget.booking;
    final isReleasing = widget.isReleasing;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hairline = AppTheme.hairlineColor(theme.brightness);
    final qrSeed =
        booking.qrCode.isNotEmpty ? booking.qrCode : booking.bookingId;
    final plateDisplay =
        booking.plateNumber.isNotEmpty ? booking.plateNumber : '—';
    final countdownText = _formatRemainingCountdown(booking.endTime);
    final isExpired = booking.endTime.toUtc().isBefore(_now.toUtc());
    final compactId = _compactBookingId(booking.bookingId);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: hairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              border: Border(
                bottom: BorderSide(color: hairline, width: 1),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const Icon(
                        Icons.verified_user_outlined,
                        size: 18,
                        color: AppTheme.availableColor,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          l10n.t('smartQrPassTitle'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colorScheme.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.availableBackground,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppTheme.availableBorder),
                  ),
                  child: Text(
                    l10n.t('statusActiveBadge'),
                    style: AppTheme.monoStyle(
                      color: AppTheme.availableColor,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: _slotStream != null
                ? StreamBuilder<ParkingSlotModel?>(
                    stream: _slotStream,
                    builder: (context, slotSnapshot) {
                      return _buildPassCardBody(
                        context,
                        liveSlot: slotSnapshot.data,
                        l10n: l10n,
                        theme: theme,
                        colorScheme: colorScheme,
                        hairline: hairline,
                        qrSeed: qrSeed,
                        plateDisplay: plateDisplay,
                        countdownText: countdownText,
                        isExpired: isExpired,
                        compactId: compactId,
                        isReleasing: isReleasing,
                      );
                    },
                  )
                : _buildPassCardBody(
                    context,
                    liveSlot: null,
                    l10n: l10n,
                    theme: theme,
                    colorScheme: colorScheme,
                    hairline: hairline,
                    qrSeed: qrSeed,
                    plateDisplay: plateDisplay,
                    countdownText: countdownText,
                    isExpired: isExpired,
                    compactId: compactId,
                    isReleasing: isReleasing,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildPassCardBody(
    BuildContext context, {
    required ParkingSlotModel? liveSlot,
    required AppLocalizations l10n,
    required ThemeData theme,
    required ColorScheme colorScheme,
    required Color hairline,
    required String qrSeed,
    required String plateDisplay,
    required String countdownText,
    required bool isExpired,
    required String compactId,
    required bool isReleasing,
  }) {
    final booking = widget.booking;
    final isCancelling = widget.isCancelling;
    final isBusy = isReleasing || isCancelling;
    final canCancel = booking.bookingStatus == BookingStatus.active &&
        !isExpired &&
        liveSlot?.isOccupied != true;

    return Column(
      children: [
        _buildBayStatusPill(context, liveSlot),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: hairline),
          ),
          child: CustomPaint(
            size: const Size.square(172),
            painter: DeterministicQrPainter(data: qrSeed),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                l10n.bookingIdLabel(compactId),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.monoStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              key: Key('copy_booking_id_${booking.bookingId}'),
              borderRadius: BorderRadius.circular(8),
              onTap: () => _copyBookingId(context, booking.bookingId, l10n),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 4,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.copy_rounded,
                      size: 13,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      l10n.t('copyId'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: isExpired
                ? AppTheme.occupiedBackground
                : colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isExpired ? AppTheme.occupiedBorder : hairline,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(
                      Icons.timer_outlined,
                      size: 18,
                      color: isExpired
                          ? AppTheme.occupiedColor
                          : AppTheme.availableColor,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        isExpired
                            ? l10n.t('timeExpired')
                            : l10n.t('timeRemaining'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                countdownText,
                style: AppTheme.monoStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: isExpired
                      ? AppTheme.occupiedColor
                      : colorScheme.onSurface,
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
                      label: l10n.t('spotIdLabel'),
                      value: '${booking.slotId} (${booking.lotId})',
                    ),
                  ),
                  Expanded(
                    child: _PassMetric(
                      label: l10n.t('licensePlateLabel'),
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
                      label: l10n.t('expiryTimeLabel'),
                      value: l10n.formatDateTime(booking.endTime),
                    ),
                  ),
                  Expanded(
                    child: _PassMetric(
                      label: l10n.t('paidAmountLabel'),
                      value: CurrencyFormatter.format(
                        booking.totalPrice,
                      ),
                    ),
                  ),
                ],
              ),
              if (booking.hasDemoPaymentMetadata) ...[
                const Divider(height: 18),
                Row(
                  children: [
                    Icon(
                      Icons.credit_card_rounded,
                      size: 16,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.maskedCardPaymentStatus(
                          cardLast4: booking.cardLast4,
                          isDemoPaid: true,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (booking.bookingStatus == BookingStatus.active && !isExpired) ...[
          OutlinedButton.icon(
            key: Key('modify_booking_${booking.bookingId}'),
            onPressed: isBusy
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    widget.onModifyPressed();
                  },
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(Icons.edit_calendar_outlined),
            label: Text(
              l10n.t('modifyBooking'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (canCancel) ...[
          OutlinedButton.icon(
            key: Key('cancel_booking_${booking.bookingId}'),
            onPressed: isBusy
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    widget.onCancelPressed();
                  },
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: colorScheme.error,
              side: BorderSide(color: colorScheme.error.withAlpha(140)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: isCancelling
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: colorScheme.error,
                    ),
                  )
                : const Icon(Icons.cancel_outlined),
            label: Text(
              l10n.t('cancelReservationButton'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 10),
        ],
        FilledButton.tonalIcon(
          onPressed: isBusy ? null : widget.onReleasePressed,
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
                ? l10n.t('releasingSpot')
                : l10n.t('endParkingReleaseSpot'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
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

class _PastSectionHeader extends StatelessWidget {
  final String title;
  final bool isSelectionMode;
  final bool isBusy;
  final int selectedCount;
  final bool allSelected;
  final VoidCallback onEnterSelection;
  final VoidCallback onExitSelection;
  final VoidCallback onToggleSelectAll;
  final VoidCallback onRemoveSelected;
  final VoidCallback onClearHistory;

  const _PastSectionHeader({
    required this.title,
    required this.isSelectionMode,
    required this.isBusy,
    required this.selectedCount,
    required this.allSelected,
    required this.onEnterSelection,
    required this.onExitSelection,
    required this.onToggleSelectAll,
    required this.onRemoveSelected,
    required this.onClearHistory,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.history, size: 20, color: colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 6),
            if (isSelectionMode)
              TextButton(
                key: const Key('past_bookings_exit_select_button'),
                onPressed: isBusy ? null : onExitSelection,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: Text(l10n.t('done')),
              )
            else
              TextButton.icon(
                key: const Key('past_bookings_select_button'),
                onPressed: isBusy ? null : onEnterSelection,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: const Icon(Icons.checklist_rounded, size: 18),
                label: Text(l10n.t('select')),
              ),
          ],
        ),
        if (isSelectionMode) ...[
          const SizedBox(height: 8),
          Container(
            key: const Key('past_bookings_selection_bar'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colorScheme.secondaryContainer.withAlpha(150),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Text(
                      l10n.selectedCountLabel(selectedCount),
                      key: const Key('past_bookings_selected_count'),
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: AppTheme.tabularFigures,
                      ),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        TextButton(
                          key: const Key('past_bookings_select_all_button'),
                          onPressed: isBusy ? null : onToggleSelectAll,
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: Text(
                            allSelected
                                ? l10n.t('deselectAll')
                                : l10n.t('selectAll'),
                          ),
                        ),
                        TextButton(
                          key: const Key('past_bookings_clear_history_button'),
                          onPressed: isBusy ? null : onClearHistory,
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: colorScheme.error,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: Text(l10n.t('clearHistory')),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  key: const Key('past_bookings_remove_selected_button'),
                  onPressed:
                      (isBusy || selectedCount == 0) ? null : onRemoveSelected,
                  style: FilledButton.styleFrom(
                    backgroundColor: colorScheme.error,
                    foregroundColor: colorScheme.onError,
                    minimumSize: const Size.fromHeight(40),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: isBusy
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colorScheme.onError,
                          ),
                        )
                      : const Icon(Icons.archive_outlined, size: 18),
                  label: Text(l10n.t('removeSelected')),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _BookingStatusBadge extends StatelessWidget {
  final BookingStatus status;

  const _BookingStatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final Color accent;
    switch (status) {
      case BookingStatus.completed:
        accent = AppTheme.availableColor;
        break;
      case BookingStatus.cancelled:
        accent = AppTheme.occupiedColor;
        break;
      case BookingStatus.expired:
        accent = AppTheme.reservedColor;
        break;
      case BookingStatus.active:
        accent = Theme.of(context).colorScheme.primary;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: accent.withAlpha(28),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withAlpha(115)),
      ),
      child: Text(
        l10n.bookingStatusLabel(status.value),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: accent,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

class _PastBookingTile extends StatelessWidget {
  final BookingModel booking;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onToggleSelect;

  const _PastBookingTile({
    super.key,
    required this.booking,
    required this.isSelectionMode,
    required this.isSelected,
    required this.onTap,
    required this.onLongPress,
    required this.onToggleSelect,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final platePart = booking.plateNumber.isNotEmpty
        ? ' • ${booking.plateNumber}'
        : '';

    return Card(
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      color: isSelected
          ? colorScheme.primaryContainer.withAlpha(110)
          : colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isSelected
              ? colorScheme.primary
              : colorScheme.outlineVariant,
          width: isSelected ? 1.4 : 1.0,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isSelectionMode)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6, top: 2),
                  child: Checkbox(
                    key: Key('past_booking_checkbox_${booking.bookingId}'),
                    value: isSelected,
                    onChanged: (_) => onToggleSelect(),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              CircleAvatar(
                radius: 20,
                backgroundColor: colorScheme.surfaceContainerHighest,
                child: Text(
                  booking.slotId,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: AppTheme.tabularFigures,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            '${l10n.spotLabel(booking.slotId)}$platePart',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            CurrencyFormatter.format(booking.totalPrice),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: colorScheme.primary,
                              fontFeatures: AppTheme.tabularFigures,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _BookingStatusBadge(status: booking.bookingStatus),
                        if (booking.hasDemoPaymentMetadata)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              l10n.maskedCardPaymentStatus(
                                cardLast4: booking.cardLast4,
                                isDemoPaid: true,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        Text(
                          l10n.endedAtLabel(
                            l10n.formatDateTime(booking.endTime),
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontFeatures: AppTheme.tabularFigures,
                          ),
                        ),
                      ],
                    ),
                    if (booking.userNote.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.sticky_note_2_outlined,
                            size: 14,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              booking.userNote.trim(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PastBookingReceiptSheet extends StatefulWidget {
  final BookingModel booking;
  final VoidCallback onRebook;
  final Future<BookingModel> Function(String note) onSaveNote;

  const _PastBookingReceiptSheet({
    required this.booking,
    required this.onRebook,
    required this.onSaveNote,
  });

  @override
  State<_PastBookingReceiptSheet> createState() =>
      _PastBookingReceiptSheetState();
}

class _PastBookingReceiptSheetState extends State<_PastBookingReceiptSheet> {
  late BookingModel _booking;
  bool _savingNote = false;

  @override
  void initState() {
    super.initState();
    _booking = widget.booking;
  }

  String _formatDuration(AppLocalizations l10n) {
    final totalMinutes =
        _booking.endTime.toUtc().difference(_booking.startTime.toUtc()).inMinutes;
    if (totalMinutes <= 0) {
      return '—';
    }
    final hours = totalMinutes ~/ 60;
    final mins = totalMinutes % 60;
    final unit = l10n.t('hoursShortUnit');
    if (mins == 0) {
      return '$hours$unit';
    }
    if (hours == 0) {
      return '${mins}m';
    }
    return '$hours$unit ${mins}m';
  }

  String _resolveLotName() {
    final normalized = ParkingService.normalizeLotId(_booking.lotId);
    for (final lot in ParkingSeedData.sampleLots) {
      if (lot.id == _booking.lotId || lot.id == normalized) {
        return '${lot.name} (${_booking.lotId})';
      }
    }
    return _booking.lotId;
  }

  Future<void> _openEditNoteDialog() async {
    if (_savingNote) {
      return;
    }
    final l10n = AppLocalizations.of(context);

    final nextNote = await showDialog<String>(
      context: context,
      builder: (_) => _EditNoteDialog(initialNote: _booking.userNote),
    );

    if (nextNote == null || !mounted || _savingNote) {
      return;
    }

    setState(() {
      _savingNote = true;
    });

    try {
      final updated = await widget.onSaveNote(nextNote);
      if (!mounted) {
        return;
      }
      setState(() {
        _booking = updated;
        _savingNote = false;
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              updated.userNote.isEmpty
                  ? l10n.t('noteCleared')
                  : l10n.t('noteSaved'),
            ),
          ),
        );
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _savingNote = false;
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.t('noteSaveError')),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Directionality(
      textDirection: l10n.textDirection,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: SingleChildScrollView(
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
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(Icons.receipt_long_rounded, color: colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.t('receiptTitle'),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  _BookingStatusBadge(status: _booking.bookingStatus),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colorScheme.outlineVariant),
                ),
                child: Column(
                  children: [
                    _ReceiptRow(
                      label: 'ID',
                      value: _booking.bookingId,
                    ),
                    _ReceiptRow(
                      label: l10n.t('lotLabel'),
                      value: _resolveLotName(),
                    ),
                    _ReceiptRow(
                      label: l10n.t('spotIdLabel'),
                      value: _booking.slotId,
                    ),
                    if (_booking.plateNumber.isNotEmpty)
                      _ReceiptRow(
                        label: l10n.t('licensePlateLabel'),
                        value: _booking.plateNumber,
                      ),
                    _ReceiptRow(
                      label: l10n.t('startTimeLabel'),
                      value: l10n.formatDateTime(_booking.startTime),
                    ),
                    _ReceiptRow(
                      label: l10n.t('endTimeLabel'),
                      value: l10n.formatDateTime(_booking.endTime),
                    ),
                    _ReceiptRow(
                      label: l10n.t('durationLabel'),
                      value: _formatDuration(l10n),
                    ),
                    _ReceiptRow(
                      label: l10n.t('paymentStatusLabel'),
                      value: _booking.hasDemoPaymentMetadata
                          ? l10n.maskedCardPaymentStatus(
                              cardLast4: _booking.cardLast4,
                              isDemoPaid: true,
                            )
                          : l10n.paymentStatusText(
                              _booking.paymentStatus.value,
                            ),
                    ),
                    const Divider(height: 18),
                    _ReceiptRow(
                      label: l10n.t('totalPriceLabel'),
                      value: CurrencyFormatter.format(_booking.totalPrice),
                      emphasize: true,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withAlpha(110),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.sticky_note_2_outlined,
                      size: 18,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.t('personalNoteLabel'),
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _booking.userNote.isNotEmpty
                                ? _booking.userNote
                                : l10n.t('personalNoteHint'),
                            key: const Key('receipt_note_display_text'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: _booking.userNote.isNotEmpty
                                  ? colorScheme.onSurface
                                  : colorScheme.onSurfaceVariant,
                              fontStyle: _booking.userNote.isNotEmpty
                                  ? FontStyle.normal
                                  : FontStyle.italic,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  OutlinedButton.icon(
                    key: const Key('receipt_edit_note_button'),
                    onPressed: _savingNote ? null : _openEditNoteDialog,
                    icon: _savingNote
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.edit_note_rounded, size: 20),
                    label: Text(
                      _booking.userNote.isEmpty
                          ? l10n.t('addNote')
                          : l10n.t('editNote'),
                    ),
                  ),
                  FilledButton.icon(
                    key: const Key('receipt_rebook_button'),
                    onPressed: widget.onRebook,
                    icon: const Icon(Icons.replay_rounded, size: 18),
                    label: Text(l10n.t('bookAgain')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditNoteDialog extends StatefulWidget {
  final String initialNote;

  const _EditNoteDialog({required this.initialNote});

  @override
  State<_EditNoteDialog> createState() => _EditNoteDialogState();
}

class _EditNoteDialogState extends State<_EditNoteDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialNote);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Directionality(
      textDirection: l10n.textDirection,
      child: AlertDialog(
        title: Text(
          widget.initialNote.isEmpty ? l10n.t('addNote') : l10n.t('editNote'),
        ),
        content: TextField(
          key: const Key('past_booking_note_input'),
          controller: _controller,
          maxLength: BookingService.maxUserNoteLength,
          maxLines: 3,
          minLines: 1,
          autofocus: true,
          decoration: InputDecoration(
            labelText: l10n.t('personalNoteLabel'),
            hintText: l10n.t('personalNoteHint'),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          if (widget.initialNote.isNotEmpty)
            TextButton(
              key: const Key('past_booking_clear_note_button'),
              onPressed: () => Navigator.of(context).pop(''),
              child: Text(l10n.t('clearNote')),
            ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.t('cancel')),
          ),
          FilledButton(
            key: const Key('past_booking_save_note_button'),
            onPressed: () => Navigator.of(context).pop(_controller.text),
            child: Text(l10n.t('saveNote')),
          ),
        ],
      ),
    );
  }
}

class _ReceiptRow extends StatelessWidget {
  final String label;
  final String value;
  final bool emphasize;

  const _ReceiptRow({
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: (emphasize
                      ? theme.textTheme.titleMedium
                      : theme.textTheme.bodySmall)
                  ?.copyWith(
                fontWeight: emphasize ? FontWeight.w800 : FontWeight.w700,
                color: emphasize ? colorScheme.primary : colorScheme.onSurface,
                fontFeatures: AppTheme.tabularFigures,
              ),
            ),
          ),
        ],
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
              Icons.qr_code_2_outlined,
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
              const SizedBox(height: 18),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: FilledButton.icon(
                  key: const Key('browse_parking_from_bookings_button'),
                  onPressed: onAction,
                  icon: const Icon(Icons.map_outlined),
                  label: Text(actionLabel!),
                ),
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

class _ModifyBookingSheet extends StatefulWidget {
  final BookingModel booking;
  final List<ParkingSlotModel> knownSlots;
  final DateTime Function()? nowProvider;
  final Future<BookingModel> Function({
    required DateTime newEndTimeUtc,
    required String newSlotId,
    required double newTotalPrice,
    SlotType? updatedSlotType,
  }) onSubmit;

  const _ModifyBookingSheet({
    required this.booking,
    required this.knownSlots,
    required this.onSubmit,
    this.nowProvider,
  });

  @override
  State<_ModifyBookingSheet> createState() => _ModifyBookingSheetState();
}

class _ModifyBookingSheetState extends State<_ModifyBookingSheet> {
  static const int _minHours = 1;
  static const int _maxHours = 24;
  static final RegExp _bayPattern = RegExp(r'^[A-Z][0-9]{1,2}$');

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _durationController;
  late final TextEditingController _slotController;

  bool _isSubmitting = false;
  String? _submitError;

  double get _originalHours {
    final minutes = widget.booking.endTime
        .toUtc()
        .difference(widget.booking.startTime.toUtc())
        .inMinutes;
    if (minutes <= 0) {
      return 1.0;
    }
    return (minutes / 60.0).clamp(_minHours.toDouble(), _maxHours.toDouble());
  }

  double get _hourlyRate {
    if (widget.booking.totalPrice > 0 && _originalHours > 0) {
      return widget.booking.totalPrice / _originalHours;
    }
    final normalizedLot = ParkingService.normalizeLotId(widget.booking.lotId);
    for (final lot in ParkingSeedData.sampleLots) {
      if (lot.id == normalizedLot && lot.pricePerHour > 0) {
        return lot.pricePerHour;
      }
    }
    return CurrencyFormatter.standardHourlyRate;
  }

  @override
  void initState() {
    super.initState();
    final initialHours = _originalHours;
    final initialText = initialHours == initialHours.roundToDouble()
        ? initialHours.round().toString()
        : initialHours.toStringAsFixed(1);
    _durationController = TextEditingController(text: initialText);
    _slotController = TextEditingController(
      text: widget.booking.slotId.trim().toUpperCase(),
    );
    _durationController.addListener(_onInputChanged);
    _slotController.addListener(_onInputChanged);
  }

  @override
  void dispose() {
    _durationController.removeListener(_onInputChanged);
    _slotController.removeListener(_onInputChanged);
    _durationController.dispose();
    _slotController.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    if (!mounted) {
      return;
    }
    setState(() {
      if (_submitError != null) {
        _submitError = null;
      }
    });
  }

  double? _parsedHours() {
    final raw = _durationController.text.trim().replaceAll(',', '.');
    final value = double.tryParse(raw);
    if (value == null || !value.isFinite) {
      return null;
    }
    return value;
  }

  DateTime? _computedEndTimeUtc() {
    final hours = _parsedHours();
    if (hours == null || hours < _minHours || hours > _maxHours) {
      return null;
    }
    final minutes = (hours * 60).round();
    if (minutes <= 0) {
      return null;
    }
    return widget.booking.startTime.toUtc().add(Duration(minutes: minutes));
  }

  double _computedTotalPrice() {
    final hours = _parsedHours();
    if (hours == null || hours < _minHours || hours > _maxHours) {
      return widget.booking.totalPrice;
    }
    return double.parse((hours * _hourlyRate).toStringAsFixed(2));
  }

  ParkingSlotModel? _findKnownSlot(String slotId) {
    final normalized = slotId.trim().toUpperCase();
    for (final slot in widget.knownSlots) {
      if (slot.slotId.trim().toUpperCase() == normalized) {
        return slot;
      }
    }
    return null;
  }

  void _setHours(double nextHours) {
    final clamped =
        nextHours.clamp(_minHours.toDouble(), _maxHours.toDouble());
    final formatted = clamped == clamped.roundToDouble()
        ? clamped.round().toString()
        : clamped.toStringAsFixed(1);
    HapticFeedback.selectionClick();
    _durationController.text = formatted;
  }

  void _adjustHours(int delta) {
    final current = _parsedHours() ?? _originalHours;
    _setHours((current + delta).roundToDouble());
  }

  void _selectSlotChip(String slotId) {
    HapticFeedback.selectionClick();
    _slotController.text = slotId.trim().toUpperCase();
  }

  String _readableError(Object error) {
    final raw = error.toString().trim();
    if (raw.startsWith('Bad state: ')) {
      return raw.substring('Bad state: '.length);
    }
    if (raw.startsWith('Invalid argument')) {
      return raw.replaceFirst(RegExp(r'^Invalid argument[^:]*:\s*'), '');
    }
    return raw;
  }

  Future<void> _submit() async {
    if (_isSubmitting) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final targetEndUtc = _computedEndTimeUtc();
    if (targetEndUtc == null ||
        !targetEndUtc.isAfter(widget.booking.startTime.toUtc())) {
      setState(() {
        _submitError = l10n.t('modifyInvalidDuration');
      });
      return;
    }

    final nowUtc = (widget.nowProvider ?? DateTime.now)().toUtc();
    if (!targetEndUtc.isAfter(nowUtc)) {
      setState(() {
        _submitError = l10n.t('modifyEndTimePast');
      });
      return;
    }

    final targetSlot = _slotController.text.trim().toUpperCase();
    final originalSlot = widget.booking.slotId.trim().toUpperCase();
    final originalEndUtc = widget.booking.endTime.toUtc();
    final endChanged =
        targetEndUtc.difference(originalEndUtc).abs().inMinutes >= 1;
    final slotChanged = targetSlot != originalSlot;

    if (!endChanged && !slotChanged) {
      setState(() {
        _submitError = l10n.t('modifyNoChanges');
      });
      return;
    }

    final totalPrice = _computedTotalPrice();
    final matchedKnownSlot = _findKnownSlot(targetSlot);

    setState(() {
      _isSubmitting = true;
      _submitError = null;
    });

    try {
      final updated = await widget.onSubmit(
        newEndTimeUtc: targetEndUtc,
        newSlotId: targetSlot,
        newTotalPrice: totalPrice,
        updatedSlotType: matchedKnownSlot?.type,
      );
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(updated);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isSubmitting = false;
        _submitError = _readableError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    final currentSlotId = widget.booking.slotId.trim().toUpperCase();
    final quickPickSlots = <ParkingSlotModel>[
      for (final slot in widget.knownSlots)
        if (slot.slotId.toUpperCase() == currentSlotId || slot.isAvailable)
          slot,
    ];
    final selectedSlot = _slotController.text.trim().toUpperCase();
    final previewEnd = _computedEndTimeUtc() ?? widget.booking.endTime;
    final previewTotal = _computedTotalPrice();
    final currentHours = _parsedHours() ?? _originalHours;

    return Directionality(
      textDirection: l10n.textDirection,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 20),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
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
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Icon(
                      Icons.edit_calendar_outlined,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        l10n.t('modifyBooking'),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontFamily: AppTheme.parqFontFamily,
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
                        color: colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        widget.booking.lotId.toUpperCase(),
                        style: TextStyle(
                          fontFamily: AppTheme.parqFontFamily,
                          fontFeatures: AppTheme.tabularFigures,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.t('modifyBookingSubtitle'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: AppTheme.parqFontFamily,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),

                // Duration field + stepper + quick extension chips
                Text(
                  l10n.t('durationHoursLabel'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontFamily: AppTheme.parqFontFamily,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IconButton.filledTonal(
                      key: const Key('modify_decrease_hours_button'),
                      onPressed: _isSubmitting || currentHours <= _minHours
                          ? null
                          : () => _adjustHours(-1),
                      icon: const Icon(Icons.remove_rounded),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        key: const Key('modify_duration_hours_field'),
                        controller: _durationController,
                        enabled: !_isSubmitting,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: AppTheme.parqFontFamily,
                          fontFeatures: AppTheme.tabularFigures,
                          fontWeight: FontWeight.w700,
                        ),
                        decoration: InputDecoration(
                          hintText: l10n.t('durationHoursHint'),
                          suffixText: 'h',
                        ),
                        validator: (value) {
                          final raw =
                              (value ?? '').trim().replaceAll(',', '.');
                          final parsed = double.tryParse(raw);
                          if (parsed == null ||
                              !parsed.isFinite ||
                              parsed < _minHours ||
                              parsed > _maxHours) {
                            return l10n.t('modifyInvalidDuration');
                          }
                          final end = widget.booking.startTime.toUtc().add(
                                Duration(minutes: (parsed * 60).round()),
                              );
                          final nowUtc =
                              (widget.nowProvider ?? DateTime.now)().toUtc();
                          if (!end.isAfter(widget.booking.startTime.toUtc()) ||
                              !end.isAfter(nowUtc)) {
                            return l10n.t('modifyEndTimePast');
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      key: const Key('modify_increase_hours_button'),
                      onPressed: _isSubmitting || currentHours >= _maxHours
                          ? null
                          : () => _adjustHours(1),
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final addHours in const <int>[1, 2, 4])
                      ActionChip(
                        key: Key('modify_add_${addHours}h'),
                        backgroundColor: colorScheme.surfaceContainer,
                        side: BorderSide(color: colorScheme.outlineVariant),
                        label: Text(
                          '+${addHours}h',
                          style: TextStyle(
                            color: colorScheme.onSurface,
                            fontFamily: AppTheme.parqFontFamily,
                            fontFeatures: AppTheme.tabularFigures,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed: _isSubmitting
                            ? null
                            : () => _adjustHours(addHours),
                      ),
                  ],
                ),
                const SizedBox(height: 16),

                // Assigned bay field + quick-pick vacant bays
                Text(
                  l10n.t('assignedBayLabel'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontFamily: AppTheme.parqFontFamily,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  key: const Key('modify_slot_id_field'),
                  controller: _slotController,
                  enabled: !_isSubmitting,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [
                    _UpperCaseSlotFormatter(),
                    LengthLimitingTextInputFormatter(6),
                  ],
                  style: const TextStyle(
                    fontFamily: AppTheme.parqFontFamily,
                    fontFeatures: AppTheme.tabularFigures,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    hintText: l10n.t('assignedBayHint'),
                    prefixIcon: const Icon(Icons.local_parking_rounded),
                  ),
                  validator: (value) {
                    final normalized = (value ?? '').trim().toUpperCase();
                    if (!_bayPattern.hasMatch(normalized)) {
                      return l10n.t('modifyInvalidSlot');
                    }
                    if (normalized != currentSlotId) {
                      final known = _findKnownSlot(normalized);
                      if (known != null && !known.isAvailable) {
                        return l10n.t('modifySlotUnavailable');
                      }
                    }
                    return null;
                  },
                ),
                if (quickPickSlots.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    l10n.t('vacantBaysQuickPick'),
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontFamily: AppTheme.parqFontFamily,
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 38,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: quickPickSlots.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final slot = quickPickSlots[index];
                        final isSelected =
                            slot.slotId.toUpperCase() == selectedSlot;
                        final selectedBg =
                            AppTheme.chipSelectedBackground(theme.brightness);
                        final selectedFg =
                            AppTheme.chipSelectedForeground(theme.brightness);
                        final fg = isSelected ? selectedFg : colorScheme.onSurface;
                        return ChoiceChip(
                          key: Key('modify_pick_slot_${slot.slotId}'),
                          backgroundColor: colorScheme.surfaceContainer,
                          selectedColor: selectedBg,
                          checkmarkColor: selectedFg,
                          side: BorderSide(
                            color: isSelected
                                ? selectedBg
                                : colorScheme.outlineVariant,
                          ),
                          label: Text(
                            slot.slotId,
                            style: TextStyle(
                              color: fg,
                              fontFamily: AppTheme.parqFontFamily,
                              fontFeatures: AppTheme.tabularFigures,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          selected: isSelected,
                          onSelected: _isSubmitting
                              ? null
                              : (_) => _selectSlotChip(slot.slotId),
                        );
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 16),

                // Live Preview Summary Card
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest.withAlpha(120),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              l10n.t('newEndTimeLabel'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontFamily: AppTheme.parqFontFamily,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            l10n.formatDateTime(previewEnd),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontFamily: AppTheme.parqFontFamily,
                              fontFeatures: AppTheme.tabularFigures,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              l10n.t('assignedBayLabel'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontFamily: AppTheme.parqFontFamily,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            selectedSlot.isEmpty ? currentSlotId : selectedSlot,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontFamily: AppTheme.parqFontFamily,
                              fontFeatures: AppTheme.tabularFigures,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              l10n.t('updatedTotalLabel'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontFamily: AppTheme.parqFontFamily,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerEnd,
                              child: Text(
                                CurrencyFormatter.format(previewTotal),
                                maxLines: 1,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontFamily: AppTheme.parqFontFamily,
                                  fontFeatures: AppTheme.tabularFigures,
                                  fontWeight: FontWeight.w800,
                                  color: colorScheme.primary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                if (_submitError != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const Key('modify_booking_error_banner'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _submitError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: AppTheme.parqFontFamily,
                        color: colorScheme.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isSubmitting
                            ? null
                            : () => Navigator.of(context).pop(),
                        child: Text(l10n.t('cancel')),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        key: const Key('confirm_modify_booking_button'),
                        onPressed: _isSubmitting ? null : _submit,
                        child: _isSubmitting
                            ? Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(l10n.t('savingModification')),
                                ],
                              )
                            : Text(l10n.t('saveModification')),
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
  }
}

class _UpperCaseSlotFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}
