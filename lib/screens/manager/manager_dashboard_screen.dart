import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_config.dart';
import '../../core/app_localizations.dart';
import '../../core/app_state_controller.dart';
import '../../core/currency_formatter.dart';
import '../../models/booking_model.dart';
import '../../models/parking_lot_model.dart';
import '../../models/parking_slot_model.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/booking_service.dart';
import '../../services/parking_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/cad_floorplan_widgets.dart';
import '../../widgets/language_switcher.dart';
import '../../widgets/parking_seed_data.dart';
import '../splash_screen.dart';

/// Structured outcome returned by [validateQrGateTicket].
class QrGateValidationResult {
  /// Whether gate barrier access is authorized.
  final bool isGranted;

  /// Matched reservation, if found.
  final BookingModel? booking;

  /// Localization key explaining why access was denied, when `isGranted` is `false`.
  final String? failureReasonKey;

  /// Human-readable bay wayfinding guidance inside the facility.
  final String? directions;

  /// Creates a [QrGateValidationResult].
  const QrGateValidationResult({
    required this.isGranted,
    this.booking,
    this.failureReasonKey,
    this.directions,
  });
}

/// Validates a scanned QR payload (`SPMS|<bookingId>|<lotId>|<slotId>|<ts>`)
/// or raw booking ID against active [bookings] at [now].
QrGateValidationResult validateQrGateTicket({
  required String rawInput,
  required List<BookingModel> bookings,
  required DateTime now,
  List<ParkingSlotModel>? lotSlots,
  bool isArabic = false,
  String? languageCode,
}) {
  final trimmed = rawInput.trim();
  if (trimmed.isEmpty) {
    return const QrGateValidationResult(
      isGranted: false,
      failureReasonKey: 'qrReasonEmpty',
    );
  }
  if (trimmed.length > 256 || RegExp(r'[\x00-\x1F\x7F]').hasMatch(trimmed)) {
    return const QrGateValidationResult(
      isGranted: false,
      failureReasonKey: 'qrReasonNotFound',
    );
  }

  String lookupId = trimmed;
  String? payloadLotId;
  String? payloadSlotId;

  if (trimmed.toUpperCase().startsWith('SPMS|')) {
    final parts = trimmed.split('|');
    if (parts.length >= 2 && parts[1].trim().isNotEmpty) {
      lookupId = parts[1].trim();
    }
    if (parts.length >= 3 && parts[2].trim().isNotEmpty) {
      payloadLotId = ParkingService.normalizeLotId(parts[2].trim());
    }
    if (parts.length >= 4 && parts[3].trim().isNotEmpty) {
      payloadSlotId = parts[3].trim().toUpperCase();
    }
  }

  BookingModel? matched;
  final normalizedLookup = lookupId.toLowerCase();
  for (final booking in bookings) {
    if (booking.bookingId.trim().toLowerCase() == normalizedLookup ||
        booking.qrCode.trim().toLowerCase() == trimmed.toLowerCase()) {
      matched = booking;
      break;
    }
  }

  if (matched == null) {
    return const QrGateValidationResult(
      isGranted: false,
      failureReasonKey: 'qrReasonNotFound',
    );
  }

  if (matched.bookingStatus != BookingStatus.active) {
    return QrGateValidationResult(
      isGranted: false,
      booking: matched,
      failureReasonKey: 'qrReasonNotActive',
    );
  }

  final bookingLot = ParkingService.normalizeLotId(matched.lotId);
  final bookingSlot = matched.slotId.trim().toUpperCase();
  if ((payloadLotId != null &&
          payloadLotId.toLowerCase() != bookingLot.toLowerCase()) ||
      (payloadSlotId != null && payloadSlotId != bookingSlot)) {
    return QrGateValidationResult(
      isGranted: false,
      booking: matched,
      failureReasonKey: 'qrReasonLotBayMismatch',
    );
  }

  if (!matched.endTime.toUtc().isAfter(now.toUtc())) {
    return QrGateValidationResult(
      isGranted: false,
      booking: matched,
      failureReasonKey: 'qrReasonExpired',
    );
  }

  final resolvedLang = languageCode ?? (isArabic ? 'ar' : 'en');
  final directions = _buildBayDirections(
    lotId: bookingLot,
    slotId: bookingSlot,
    slots: lotSlots ?? ParkingSeedData.slotsForLot(bookingLot),
    languageCode: resolvedLang,
  );

  return QrGateValidationResult(
    isGranted: true,
    booking: matched,
    directions: directions,
  );
}

String _buildBayDirections({
  required String lotId,
  required String slotId,
  required List<ParkingSlotModel> slots,
  required String languageCode,
}) {
  final zones = CadZoneLayout.fromSlots(slots);
  final lotCode = lotId.toUpperCase().replaceAll('_', '-');

  bool containsSlot(List<ParkingSlotModel> list) =>
      list.any((s) => s.slotId.toUpperCase() == slotId);

  if (containsSlot(zones.leftAda)) {
    if (languageCode == 'ar') {
      return '$lotCode • ادخل من البوابة الشمالية الغربية واتجه مباشرة لليمين نحو منطقة ذوي الهمم الغربية ($slotId).';
    }
    if (languageCode == 'tr') {
      return '$lotCode • SEC-NW kapısından girin, sağa dönerek Batı Engelli Bölgesine ilerleyin ($slotId).';
    }
    return '$lotCode • Enter Gate SEC-NW, turn right into the West ADA Zone ($slotId).';
  }
  if (containsSlot(zones.islandNorth) || containsSlot(zones.islandSouth)) {
    if (languageCode == 'ar') {
      return '$lotCode • ادخل من الممر الشمالي واتجه إلى الجزيرة الوسطى لمحطات الشحن الكهربائي 22kW ($slotId).';
    }
    if (languageCode == 'tr') {
      return '$lotCode • Kuzey giriş şeridinden girin ve Merkez EV 22kW Adasına ilerleyin ($slotId).';
    }
    return '$lotCode • Enter North Entry Lane and pull into the Central EV 22kW Island ($slotId).';
  }
  if (containsSlot(zones.rightCol)) {
    if (languageCode == 'ar') {
      return '$lotCode • اتبع الممر الشمالي حتى النهاية ثم انعطف يميناً إلى الصف الشرقي ($slotId).';
    }
    if (languageCode == 'tr') {
      return '$lotCode • Kuzey şeridi sonuna kadar takip edin, sağa dönüp Doğu Çevre sırasına geçin ($slotId).';
    }
    return '$lotCode • Follow North Entry Lane to the end, then turn right along the East Perimeter ($slotId).';
  }
  if (containsSlot(zones.bottom)) {
    if (languageCode == 'ar') {
      return '$lotCode • اسلك الممر الدائري الشرقي وصولاً إلى الصف الجنوبي قرب بوابة الخروج ($slotId).';
    }
    if (languageCode == 'tr') {
      return '$lotCode • Doğu şeridinden dönerek SEC-SW çıkış kapısı yanındaki Güney Çevreye ulaşın ($slotId).';
    }
    return '$lotCode • Loop via East Lane to the South Perimeter near Exit Gate SEC-SW ($slotId).';
  }
  if (languageCode == 'ar') {
    return '$lotCode • ادخل من البوابة الشمالية الغربية واتجه مباشرة نحو الصف الشمالي ($slotId).';
  }
  if (languageCode == 'tr') {
    return '$lotCode • SEC-NW kapısından girin ve Kuzey Çevre sırası boyunca düz ilerleyin ($slotId).';
  }
  return '$lotCode • Enter Gate SEC-NW and proceed straight along the North Perimeter ($slotId).';
}

/// Production-grade **Parq Manager Dashboard** connecting directly to Firebase
/// Realtime Database (`live_slots/*`) and Firestore/AppState (`bookings`).
class ManagerDashboardScreen extends StatefulWidget {
  /// Optional injected [ParkingService] for live RTDB telemetry and bay control.
  final ParkingService? parkingService;

  /// Optional injected [BookingService] for live booking stream and force release.
  final BookingService? bookingService;

  /// Optional injected [AuthService] for signing out.
  final AuthService? authService;

  /// Whether Firebase is initialized and available on this device.
  final bool firebaseAvailable;

  /// Signed-in owner [UserModel] profile.
  final UserModel? currentUserProfile;

  /// Callback invoked when the manager signs out.
  final VoidCallback? onSignedOut;

  /// Optional multi-lot RTDB stream override for widget tests.
  final Stream<Map<String, List<ParkingSlotModel>>>? lotsSlotsStreamOverride;

  /// Optional bookings stream override for widget tests.
  final Stream<List<BookingModel>>? bookingsStreamOverride;

  /// Optional deterministic clock provider for widget tests.
  final DateTime Function()? nowProvider;

  /// Initial module tab index (0: Overview, 1: Bookings, 2: QR Gate, 3: Bay Control).
  final int initialTabIndex;

  /// Optional callback invoked on root double-back exit when pushed as a root route.
  final VoidCallback? onExitApp;

  /// Creates a [ManagerDashboardScreen].
  const ManagerDashboardScreen({
    super.key,
    this.parkingService,
    this.bookingService,
    this.authService,
    this.firebaseAvailable = true,
    this.currentUserProfile,
    this.onSignedOut,
    this.lotsSlotsStreamOverride,
    this.bookingsStreamOverride,
    this.nowProvider,
    this.initialTabIndex = 0,
    this.onExitApp,
  });

  @override
  State<ManagerDashboardScreen> createState() => _ManagerDashboardScreenState();
}

class _ManagerDashboardScreenState extends State<ManagerDashboardScreen> {
  static const List<String> _managedLots = ParkingService.managedLotIds;

  late int _selectedTabIndex;
  String? _overviewLotFilter; // null => All Lots
  String _bayControlLotId = ParkingService.defaultLotId;
  DateTime? _lastBackPressedAt;

  late ParkingService _parkingService;
  late BookingService _bookingService;

  Stream<Map<String, List<ParkingSlotModel>>>? _lotsSlotsStream;
  Stream<List<BookingModel>>? _bookingsStream;

  Timer? _clockTimer;
  late DateTime _now;

  final Set<String> _releasingBookingIds = <String>{};
  final Set<String> _locallyReleasedBookingIds = <String>{};
  final Map<String, SlotStatus> _localBayOverrides = <String, SlotStatus>{};
  final Map<String, UserModel> _userProfiles = <String, UserModel>{};
  final Set<String> _requestedUserIds = <String>{};

  final TextEditingController _qrInputController = TextEditingController();
  String? _selectedQuickPickBookingId;
  QrGateValidationResult? _qrValidationResult;
  bool _isMarkingGateParked = false;
  int _bookingsViewIndex = 0; // 0 = Active, 1 = Expired
  bool _isClearingExpired = false;
  final List<_QrCheckLogEntry> _recentQrChecks = <_QrCheckLogEntry>[];

  bool get _hasLiveFirebase =>
      widget.firebaseAvailable && Firebase.apps.isNotEmpty;

  User? get _currentFirebaseUser {
    if (widget.authService == null && !_hasLiveFirebase) {
      return null;
    }
    try {
      return (widget.authService ?? AuthService()).currentUser;
    } catch (_) {
      return null;
    }
  }

  bool get _isAuthorizedOwner => AppConfig.isOwner(
        firebaseUser: _currentFirebaseUser,
        userProfile: widget.currentUserProfile,
      );

  bool get _useLiveSlotsStream =>
      widget.lotsSlotsStreamOverride != null ||
      widget.parkingService != null ||
      _hasLiveFirebase;

  bool get _useLiveBookingsStream =>
      widget.bookingsStreamOverride != null ||
      widget.bookingService != null ||
      _hasLiveFirebase;

  @override
  void initState() {
    super.initState();
    _selectedTabIndex = widget.initialTabIndex.clamp(0, 3);
    _now = (widget.nowProvider ?? DateTime.now)();
    _parkingService = widget.parkingService ?? ParkingService();
    _bookingService = widget.bookingService ?? BookingService();
    if (_isAuthorizedOwner) {
      _initStreams();
    }
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _now = (widget.nowProvider ?? DateTime.now)();
      });
    });
  }

  @override
  void didUpdateWidget(covariant ManagerDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.parkingService != widget.parkingService) {
      _parkingService = widget.parkingService ?? ParkingService();
    }
    if (oldWidget.bookingService != widget.bookingService) {
      _bookingService = widget.bookingService ?? BookingService();
    }
    if (_isAuthorizedOwner &&
        (_lotsSlotsStream == null ||
            oldWidget.lotsSlotsStreamOverride !=
                widget.lotsSlotsStreamOverride ||
            oldWidget.bookingsStreamOverride != widget.bookingsStreamOverride ||
            oldWidget.parkingService != widget.parkingService ||
            oldWidget.bookingService != widget.bookingService ||
            oldWidget.firebaseAvailable != widget.firebaseAvailable ||
            oldWidget.currentUserProfile?.email !=
                widget.currentUserProfile?.email)) {
      _initStreams();
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _qrInputController.dispose();
    super.dispose();
  }

  void _initStreams() {
    _lotsSlotsStream = widget.lotsSlotsStreamOverride ??
        (_useLiveSlotsStream ? _parkingService.streamAllLotsSlots() : null);
    _bookingsStream = widget.bookingsStreamOverride ??
        (_useLiveBookingsStream ? _bookingService.streamAllBookings() : null);
  }

  String _bayOverrideKey(String lotId, String slotId) => '$lotId::$slotId';

  Map<String, List<ParkingSlotModel>> _resolveLotsSlots(
    Map<String, List<ParkingSlotModel>>? remoteLots,
    AppStateController? appState,
  ) {
    final lotIdSet = <String>{
      ..._managedLots,
      if (remoteLots != null) ...remoteLots.keys,
    };
    final resolved = <String, List<ParkingSlotModel>>{};
    for (final lotId in lotIdSet) {
      final remoteList = remoteLots?[lotId];
      if (remoteList != null && remoteList.isNotEmpty) {
        // Trust live RTDB snapshots directly so changes from the IoT Simulator
        // (or another operator) are never shadowed by stale local preview overrides.
        resolved[lotId] = List<ParkingSlotModel>.from(remoteList)
          ..sort((a, b) => ParkingSlotModel.compareSlotIds(a.slotId, b.slotId));
        continue;
      }
      final baseList = ParkingSeedData.slotsForLot(lotId);
      final appOverrides = appState?.previewSlotOverridesForLot(lotId);
      resolved[lotId] = baseList.map((slot) {
        final localStatus =
            _localBayOverrides[_bayOverrideKey(lotId, slot.slotId)] ??
                appOverrides?[slot.slotId];
        if (localStatus != null) {
          return slot.copyWith(status: localStatus);
        }
        return slot;
      }).toList()
        ..sort((a, b) => ParkingSlotModel.compareSlotIds(a.slotId, b.slotId));
    }
    return resolved;
  }

  List<BookingModel> _resolveBookings(
    List<BookingModel>? remoteBookings,
    AppStateController? appState,
  ) {
    final byId = <String, BookingModel>{};
    if (remoteBookings != null) {
      for (final b in remoteBookings) {
        byId[b.bookingId] = b;
      }
    }

    if (widget.bookingsStreamOverride == null && appState != null) {
      for (final record in appState.allBookings) {
        final local = record.booking.plateNumber.isNotEmpty
            ? record.booking
            : record.booking.copyWith(plateNumber: record.plateNumber);
        byId.putIfAbsent(local.bookingId, () => local);
      }
    }

    final list = byId.values.map((b) {
      if (_locallyReleasedBookingIds.contains(b.bookingId) &&
          b.bookingStatus == BookingStatus.active) {
        return b.copyWith(
          bookingStatus: BookingStatus.completed,
          paymentStatus: PaymentStatus.paid,
        );
      }
      return b;
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    _scheduleUserLookups(list);
    return list;
  }

  void _scheduleUserLookups(List<BookingModel> bookings) {
    if (!_hasLiveFirebase) {
      return;
    }
    final missing = bookings
        .map((b) => b.userId.trim())
        .where((uid) =>
            uid.isNotEmpty &&
            !_userProfiles.containsKey(uid) &&
            !_requestedUserIds.contains(uid))
        .toSet();
    if (missing.isEmpty) {
      return;
    }
    _requestedUserIds.addAll(missing);
    unawaited(
      _bookingService.fetchUsersByIds(missing).then((fetched) {
        if (!mounted || fetched.isEmpty) {
          return;
        }
        setState(() {
          _userProfiles.addAll(fetched);
        });
      }),
    );
  }

  ParkingLotModel _lotMetadata(String lotId) {
    for (final lot in ParkingSeedData.sampleLots) {
      if (lot.id == lotId) {
        return lot;
      }
    }
    return ParkingLotModel(
      id: lotId,
      name: lotId.toUpperCase(),
      address: 'Ankara',
      lat: ParkingSeedData.referenceLat,
      lng: ParkingSeedData.referenceLng,
      pricePerHour: CurrencyFormatter.standardHourlyRate,
      totalSlots: 24,
      availableSlots: 12,
    );
  }

  String _lotCode(String lotId) =>
      ParkingService.normalizeLotId(lotId).toUpperCase().replaceAll('_', '-');

  String _driverDisplayFor(
    BookingModel booking,
    AppStateController? appState,
  ) {
    final profile = _userProfiles[booking.userId];
    if (profile != null) {
      if (profile.fullName.trim().isNotEmpty &&
          profile.email.trim().isNotEmpty) {
        return '${profile.fullName.trim()} (${profile.email.trim()})';
      }
      if (profile.email.trim().isNotEmpty) {
        return profile.email.trim();
      }
      if (profile.fullName.trim().isNotEmpty) {
        return profile.fullName.trim();
      }
    }
    if (widget.currentUserProfile != null &&
        widget.currentUserProfile!.uid == booking.userId) {
      return widget.currentUserProfile!.email.isNotEmpty
          ? '${widget.currentUserProfile!.fullName} (${widget.currentUserProfile!.email})'
          : widget.currentUserProfile!.fullName;
    }
    if (appState != null &&
        appState.fullName.trim().isNotEmpty &&
        (booking.userId == 'preview_driver_01' ||
            booking.userId == 'demo_driver_01')) {
      return appState.email.trim().isNotEmpty
          ? '${appState.fullName.trim()} (${appState.email.trim()})'
          : appState.fullName.trim();
    }
    return booking.userId.isNotEmpty ? booking.userId : 'Driver';
  }

  String _formatCountdown(DateTime endTimeUtc) {
    final remaining = endTimeUtc.toUtc().difference(_now.toUtc());
    if (remaining.isNegative || remaining == Duration.zero) {
      return '00:00:00';
    }
    final hrs = remaining.inHours.toString().padLeft(2, '0');
    final mins = (remaining.inMinutes % 60).toString().padLeft(2, '0');
    final secs = (remaining.inSeconds % 60).toString().padLeft(2, '0');
    return '$hrs:$mins:$secs';
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? AppTheme.parqOccupiedColor : null,
        ),
      );
  }

  Future<void> _confirmAndForceRelease(
    BookingModel booking,
    AppLocalizations l10n,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: l10n.isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          title: Text(l10n.t('confirmForceReleaseTitle')),
          content: Text(
            '${l10n.t('confirmForceReleaseBody')}\n\n${_lotCode(booking.lotId)} • ${booking.slotId} (${booking.bookingId})',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.t('cancel')),
            ),
            FilledButton(
              key: const Key('confirm_force_release_button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.parqOccupiedColor,
                foregroundColor: Colors.white,
              ),
              child: Text(l10n.t('confirmRelease')),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) {
      return;
    }

    await _executeForceRelease(booking, l10n);
  }

  Future<void> _executeForceRelease(
    BookingModel booking,
    AppLocalizations l10n,
  ) async {
    if (_releasingBookingIds.contains(booking.bookingId)) {
      return;
    }

    setState(() {
      _releasingBookingIds.add(booking.bookingId);
    });

    final rtdbLotId = ParkingService.normalizeLotId(booking.lotId);
    var completedRemotely = false;

    try {
      if (widget.bookingService != null || _hasLiveFirebase) {
        try {
          await _bookingService
              .forceReleaseBooking(
                bookingId: booking.bookingId,
                lotId: rtdbLotId,
                slotId: booking.slotId,
              )
              .timeout(const Duration(seconds: 6));
          completedRemotely = true;
        } on StateError {
          // Fall through to explicit RTDB reset below.
        } on FirebaseException {
          // Fall through to explicit RTDB reset below.
        } on TimeoutException {
          // Fall through to explicit RTDB reset below.
        }
      }

      if (widget.parkingService != null ||
          (!completedRemotely && _hasLiveFirebase)) {
        try {
          await _parkingService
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

      if (_useLiveSlotsStream) {
        unawaited(_parkingService.syncLotAvailableSlotsFromRtdb(rtdbLotId));
      }

      if (!mounted) {
        return;
      }

      AppStateScope.maybeOf(context)?.markBookingForceReleased(
        bookingId: booking.bookingId,
        lotId: rtdbLotId,
        slotId: booking.slotId,
      );

      setState(() {
        _locallyReleasedBookingIds.add(booking.bookingId);
        if (!_useLiveSlotsStream) {
          _localBayOverrides[_bayOverrideKey(rtdbLotId, booking.slotId)] =
              SlotStatus.available;
        } else {
          _localBayOverrides.remove(_bayOverrideKey(rtdbLotId, booking.slotId));
        }
      });

      _showSnackBar(
        '${l10n.t('bayReleasedMessage')} (${_lotCode(rtdbLotId)} • ${booking.slotId})',
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showSnackBar('${l10n.t('forceReleaseFailed')}: $error', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _releasingBookingIds.remove(booking.bookingId);
        });
      }
    }
  }

  Future<void> _confirmAndClearExpiredBookings(
    List<BookingModel> expiredBookings,
    AppLocalizations l10n,
  ) async {
    if (_isClearingExpired) {
      return;
    }

    final targetIds = expiredBookings
        .where((b) => b.bookingStatus != BookingStatus.active)
        .map((b) => b.bookingId.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (targetIds.isEmpty) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: l10n.textDirection,
        child: AlertDialog(
          title: Text(l10n.t('clearExpiredConfirmTitle')),
          content: Text(l10n.clearExpiredConfirmBody(targetIds.length)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.t('cancel')),
            ),
            FilledButton(
              key: const Key('confirm_clear_expired_button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.parqOccupiedColor,
                foregroundColor: Colors.white,
              ),
              child: Text(l10n.t('clearExpired')),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) {
      return;
    }

    setState(() {
      _isClearingExpired = true;
    });

    try {
      final List<String> deletedIds;
      if (widget.bookingService != null || _hasLiveFirebase) {
        deletedIds = await _bookingService
            .deleteExpiredBookings(bookingIds: targetIds)
            .timeout(const Duration(seconds: 20));
      } else {
        deletedIds = targetIds;
      }

      if (!mounted) {
        return;
      }

      AppStateScope.maybeOf(context)?.removeBookingsByIds(deletedIds);
      _showSnackBar(l10n.expiredBookingsClearedMessage(deletedIds.length));
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showSnackBar(l10n.clearExpiredBookingsError(error), isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _isClearingExpired = false;
        });
      }
    }
  }

  Future<void> _updateBayStatus({
    required String lotId,
    required ParkingSlotModel slot,
    required SlotStatus targetStatus,
    required AppLocalizations l10n,
    String? plateNumber,
    String? bookingId,
  }) async {
    final rtdbLotId = ParkingService.normalizeLotId(lotId);
    try {
      if (widget.parkingService != null || _hasLiveFirebase) {
        if (targetStatus == SlotStatus.occupied) {
          await _parkingService
              .markSlotOccupied(
                lotId: rtdbLotId,
                slotId: slot.slotId,
                plateNumber: plateNumber,
                bookingId: bookingId,
              )
              .timeout(const Duration(seconds: 5));
        } else {
          await _parkingService
              .updateSlotStatus(
                lotId: rtdbLotId,
                slotId: slot.slotId,
                status: targetStatus,
              )
              .timeout(const Duration(seconds: 5));
        }
      }
    } on FirebaseException catch (error) {
      if (error.code != 'no-app') {
        _showSnackBar(
          '${l10n.t('rtdbUpdateFailed')}: ${error.message}',
          isError: true,
        );
        return;
      }
    } catch (error) {
      _showSnackBar('${l10n.t('rtdbUpdateFailed')}: $error', isError: true);
      return;
    }

    if (widget.parkingService != null || _hasLiveFirebase) {
      unawaited(_parkingService.syncLotAvailableSlotsFromRtdb(rtdbLotId));
    }

    if (!mounted) {
      return;
    }

    if (!_useLiveSlotsStream) {
      AppStateScope.maybeOf(context)?.setPreviewSlotOverride(
        lotId: rtdbLotId,
        slotId: slot.slotId,
        status: targetStatus,
      );
    }

    setState(() {
      if (!_useLiveSlotsStream) {
        _localBayOverrides[_bayOverrideKey(rtdbLotId, slot.slotId)] =
            targetStatus;
      } else {
        _localBayOverrides.remove(_bayOverrideKey(rtdbLotId, slot.slotId));
      }
    });

    _showSnackBar(
      '${l10n.t('bayUpdatedMessage')} (${_lotCode(rtdbLotId)} • ${slot.slotId} → ${AppTheme.statusLabelLocalized(targetStatus, languageCode: l10n.languageCode).toUpperCase()})',
    );
  }

  void _runQrValidation({
    required String rawInput,
    required List<BookingModel> bookings,
    required Map<String, List<ParkingSlotModel>> lotsSlots,
    required AppLocalizations l10n,
  }) {
    final trimmed = rawInput.trim();
    String? targetLotId;
    if (trimmed.toUpperCase().startsWith('SPMS|')) {
      final parts = trimmed.split('|');
      if (parts.length >= 3 && parts[2].trim().isNotEmpty) {
        targetLotId = ParkingService.normalizeLotId(parts[2].trim());
      }
    } else {
      for (final b in bookings) {
        if (b.bookingId.toLowerCase() == trimmed.toLowerCase()) {
          targetLotId = ParkingService.normalizeLotId(b.lotId);
          break;
        }
      }
    }

    final result = validateQrGateTicket(
      rawInput: rawInput,
      bookings: bookings,
      now: _now,
      lotSlots: targetLotId != null ? lotsSlots[targetLotId] : null,
      languageCode: l10n.languageCode,
    );
    final trimmedInput = rawInput.trim();
    setState(() {
      _qrValidationResult = result;
      if (trimmedInput.isNotEmpty) {
        _recentQrChecks.insert(
          0,
          _QrCheckLogEntry(
            reference: result.booking?.bookingId ?? trimmedInput,
            lotBayLabel: result.booking != null
                ? '${_lotCode(result.booking!.lotId)} • ${result.booking!.slotId}'
                : trimmedInput,
            isGranted: result.isGranted,
            detail: result.isGranted
                ? l10n.t('accessGranted')
                : l10n.t(result.failureReasonKey ?? 'qrReasonNotFound'),
            checkedAt: _now,
          ),
        );
        if (_recentQrChecks.length > 12) {
          _recentQrChecks.removeRange(12, _recentQrChecks.length);
        }
      }
    });
  }

  Future<void> _simulateGateEntry(
    BookingModel booking,
    Map<String, List<ParkingSlotModel>> lotsSlots,
    AppLocalizations l10n,
  ) async {
    if (_isMarkingGateParked) {
      return;
    }
    setState(() {
      _isMarkingGateParked = true;
    });

    try {
      final rtdbLotId = ParkingService.normalizeLotId(booking.lotId);
      final lotSlots =
          lotsSlots[rtdbLotId] ?? ParkingSeedData.slotsForLot(rtdbLotId);
      final matchedSlot = lotSlots.firstWhere(
        (s) => s.slotId == booking.slotId,
        orElse: () => ParkingSlotModel(
          slotId: booking.slotId,
          status: SlotStatus.reserved,
          type: SlotType.standard,
          lastUpdated: DateTime.now().toUtc(),
        ),
      );
      await _updateBayStatus(
        lotId: rtdbLotId,
        slot: matchedSlot,
        targetStatus: SlotStatus.occupied,
        l10n: l10n,
        plateNumber: booking.plateNumber,
        bookingId: booking.bookingId,
      );
      if (mounted) {
        _showSnackBar(
          '${l10n.t('gateEntryMarkedParked')} (${_lotCode(rtdbLotId)} • ${booking.slotId})',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isMarkingGateParked = false;
        });
      }
    }
  }

  void _openBayActionSheet({
    required String lotId,
    required ParkingSlotModel slot,
    required AppLocalizations l10n,
    required _ParqPalette palette,
  }) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        final isMaintenance = slot.isMaintenance;
        final statusColor = _statusColor(slot.status);
        final statusLabel = _localizedStatus(slot.status, l10n);

        return Directionality(
          textDirection: l10n.isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: palette.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: statusColor.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Text(
                          '${_lotCode(lotId)} • ${slot.slotId}',
                          style: TextStyle(
                            fontFamily: AppTheme.parqFontFamily,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: statusColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppTheme.slotTypeLabelLocalized(
                                slot.type,
                                languageCode: l10n.languageCode,
                              ),
                              style: TextStyle(
                                fontFamily: AppTheme.parqFontFamily,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: palette.textStrong,
                              ),
                            ),
                            Text(
                              '${l10n.t('bayStatus')}: $statusLabel',
                              style: TextStyle(
                                fontFamily: AppTheme.parqFontFamily,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: statusColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: palette.elevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: palette.border),
                    ),
                    child: Column(
                      children: [
                        _MetaRow(
                          label: l10n.t('bayType'),
                          value: AppTheme.slotTypeLabelLocalized(
                            slot.type,
                            languageCode: l10n.languageCode,
                          ),
                          palette: palette,
                        ),
                        const SizedBox(height: 6),
                        _MetaRow(
                          label: l10n.t('assignedPlate'),
                          value: (slot.plateNumber?.isNotEmpty == true)
                              ? slot.plateNumber!
                              : '—',
                          palette: palette,
                          tabular: true,
                        ),
                        const SizedBox(height: 6),
                        _MetaRow(
                          label: l10n.t('assignedBooking'),
                          value: (slot.bookingId?.isNotEmpty == true)
                              ? slot.bookingId!
                              : '—',
                          palette: palette,
                          tabular: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    key: const Key('bay_action_toggle_maintenance'),
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      _updateBayStatus(
                        lotId: lotId,
                        slot: slot,
                        targetStatus: isMaintenance
                            ? SlotStatus.available
                            : SlotStatus.maintenance,
                        l10n: l10n,
                      );
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: isMaintenance
                          ? AppTheme.parqVacantColor
                          : AppTheme.parqMaintenanceColor,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48),
                    ),
                    icon: Icon(
                      isMaintenance
                          ? Icons.check_circle_outline_rounded
                          : Icons.build_circle_outlined,
                    ),
                    label: Text(
                      isMaintenance
                          ? l10n.t('returnToVacant')
                          : l10n.t('setMaintenanceMode'),
                    ),
                  ),
                  if (!slot.isAvailable) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      key: const Key('bay_action_force_clear'),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _updateBayStatus(
                          lotId: lotId,
                          slot: slot,
                          targetStatus: SlotStatus.available,
                          l10n: l10n,
                        );
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.parqVacantColor,
                        side: const BorderSide(color: AppTheme.parqVacantColor),
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: const Icon(Icons.sensors_off_rounded),
                      label: Text(l10n.t('forceClearSensor')),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleSignOut() async {
    if (widget.authService != null || _hasLiveFirebase) {
      try {
        await (widget.authService ?? AuthService()).signOut();
      } catch (_) {}
    }
    if (!mounted) {
      return;
    }
    AppStateScope.maybeOf(context)?.resetUserSession();
    widget.onSignedOut?.call();
  }

  void _handleBackPress(bool didPop, Object? result) {
    if (didPop) {
      return;
    }

    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }

    if (_selectedTabIndex != 0) {
      setState(() {
        _selectedTabIndex = 0;
        _lastBackPressedAt = null;
      });
      return;
    }

    final now = (widget.nowProvider ?? DateTime.now)();
    final previous = _lastBackPressedAt;
    if (previous != null &&
        now.difference(previous) <= const Duration(seconds: 2)) {
      _lastBackPressedAt = null;
      ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
      (widget.onExitApp ?? SystemNavigator.pop)();
      return;
    }

    _lastBackPressedAt = now;
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.t('pressBackAgainToExit')),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.maybeOf(context);
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = _ParqPalette.fromBrightness(isDark);

    if (!_isAuthorizedOwner) {
      return Directionality(
        textDirection: l10n.textDirection,
        child: Scaffold(
          key: const Key('manager_unauthorized_view'),
          backgroundColor: palette.background,
          appBar: AppBar(
            backgroundColor: palette.surface,
            title: Text(l10n.t('managerDashboard')),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 48,
                      color: AppTheme.parqOccupiedColor,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      l10n.t('ownerAccessDeniedTitle'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppTheme.parqFontFamily,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: palette.textStrong,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.t('ownerAccessDeniedBody'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppTheme.parqFontFamily,
                        fontSize: 13.5,
                        color: palette.textMuted,
                      ),
                    ),
                    if (widget.onSignedOut != null) ...[
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: _handleSignOut,
                        icon: const Icon(Icons.logout_rounded),
                        label: Text(l10n.t('signOut')),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Directionality(
      textDirection: l10n.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: StreamBuilder<Map<String, List<ParkingSlotModel>>>(
        stream: _lotsSlotsStream,
        builder: (context, slotsSnapshot) {
          final lotsSlots = _resolveLotsSlots(slotsSnapshot.data, appState);
          final isSlotsLive = _useLiveSlotsStream &&
              slotsSnapshot.hasData &&
              !slotsSnapshot.hasError;

          return StreamBuilder<List<BookingModel>>(
            stream: _bookingsStream,
            builder: (context, bookingsSnapshot) {
              final bookings = _resolveBookings(
                bookingsSnapshot.data,
                appState,
              );
              final activeCount = bookings
                  .where((b) => b.bookingStatus == BookingStatus.active)
                  .length;

              return PopScope<Object?>(
                canPop: false,
                onPopInvokedWithResult: _handleBackPress,
                child: Scaffold(
                  backgroundColor: palette.background,
                  appBar: _buildAppBar(
                  context,
                  l10n: l10n,
                  palette: palette,
                  appState: appState,
                  isDark: isDark,
                  isLive: isSlotsLive,
                ),
                body: IndexedStack(
                  index: _selectedTabIndex,
                  children: [
                    _buildOverviewTab(
                      context,
                      l10n: l10n,
                      palette: palette,
                      lotsSlots: lotsSlots,
                      bookings: bookings,
                    ),
                    _buildLiveBookingsTab(
                      context,
                      l10n: l10n,
                      palette: palette,
                      lotsSlots: lotsSlots,
                      bookings: bookings,
                      appState: appState,
                    ),
                    _buildQrGateTab(
                      context,
                      l10n: l10n,
                      palette: palette,
                      lotsSlots: lotsSlots,
                      bookings: bookings,
                    ),
                    _buildBayControlTab(
                      context,
                      l10n: l10n,
                      palette: palette,
                      lotsSlots: lotsSlots,
                    ),
                  ],
                ),
                bottomNavigationBar: NavigationBar(
                  key: const Key('manager_bottom_navigation'),
                  backgroundColor: palette.surface,
                  selectedIndex: _selectedTabIndex,
                  onDestinationSelected: (index) {
                    setState(() {
                      _selectedTabIndex = index;
                    });
                  },
                  destinations: [
                    NavigationDestination(
                      icon: const Icon(Icons.analytics_outlined),
                      selectedIcon: const Icon(Icons.analytics_rounded),
                      label: l10n.t('managerTabOverview'),
                    ),
                    NavigationDestination(
                      icon: activeCount > 0
                          ? Badge.count(
                              count: activeCount,
                              child: const Icon(
                                Icons.receipt_long_outlined,
                              ),
                            )
                          : const Icon(Icons.receipt_long_outlined),
                      selectedIcon: activeCount > 0
                          ? Badge.count(
                              count: activeCount,
                              child: const Icon(Icons.receipt_long_rounded),
                            )
                          : const Icon(Icons.receipt_long_rounded),
                      label: l10n.t('managerTabBookings'),
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.qr_code_scanner_outlined),
                      selectedIcon: const Icon(Icons.qr_code_scanner_rounded),
                      label: l10n.t('managerTabQrGate'),
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.grid_view_outlined),
                      selectedIcon: const Icon(Icons.grid_view_rounded),
                      label: l10n.t('managerTabBayControl'),
                    ),
                  ],
                ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(
    BuildContext context, {
    required AppLocalizations l10n,
    required _ParqPalette palette,
    required AppStateController? appState,
    required bool isDark,
    required bool isLive,
  }) {
    return AppBar(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: Border(bottom: BorderSide(color: palette.border, width: 1)),
      titleSpacing: 12,
      title: Row(
        children: [
          const ParqEmblem(size: 30, borderRadius: 8),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.t('managerDashboard'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: palette.textStrong,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isLive
                            ? AppTheme.parqVacantColor
                            : AppTheme.parqReservedColor,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      isLive ? l10n.t('liveSync') : l10n.t('offlineStatus'),
                      style: AppTheme.monoStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: palette.textMuted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        if (appState != null) ...[
          IconButton(
            key: const Key('manager_theme_toggle'),
            tooltip: isDark
                ? l10n.t('lightModeTooltip')
                : l10n.t('darkModeTooltip'),
            visualDensity: VisualDensity.compact,
            onPressed: () {
              appState.setThemeMode(
                isDark ? ThemeMode.light : ThemeMode.dark,
              );
            },
            icon: Icon(
              isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              size: 20,
            ),
          ),
          const LanguageMenuButton(
            buttonKey: Key('manager_language_toggle'),
            itemKeyPrefix: 'manager_lang',
            pillStyle: false,
          ),
        ],
        if (widget.onSignedOut != null)
          IconButton(
            key: const Key('manager_sign_out_button'),
            tooltip: l10n.t('signOut'),
            visualDensity: VisualDensity.compact,
            onPressed: _handleSignOut,
            icon: const Icon(Icons.logout_rounded, size: 20),
          ),
        const SizedBox(width: 4),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Module 1: Live Overview & KPIs
  // ---------------------------------------------------------------------------

  Widget _buildOverviewTab(
    BuildContext context, {
    required AppLocalizations l10n,
    required _ParqPalette palette,
    required Map<String, List<ParkingSlotModel>> lotsSlots,
    required List<BookingModel> bookings,
  }) {
    final selectedLotIds = _overviewLotFilter == null
        ? _managedLots
        : <String>[_overviewLotFilter!];

    final filteredSlots = <ParkingSlotModel>[
      for (final id in selectedLotIds) ...?lotsSlots[id],
    ];

    final filteredBookings = bookings.where((b) {
      if (_overviewLotFilter == null) {
        return true;
      }
      return ParkingService.normalizeLotId(b.lotId) == _overviewLotFilter;
    }).toList();

    final totalRevenue = filteredBookings
        .where(
          (b) =>
              b.bookingStatus == BookingStatus.active ||
              b.bookingStatus == BookingStatus.completed,
        )
        .fold<double>(0.0, (sum, b) => sum + b.totalPrice);

    final activeBookingsCount = filteredBookings
        .where((b) => b.bookingStatus == BookingStatus.active)
        .length;

    final totalBays = filteredSlots.length;
    final occupiedOrReserved = filteredSlots
        .where((s) => s.isOccupied || s.isReserved)
        .length;
    final occupancyRate = totalBays == 0
        ? 0
        : ((occupiedOrReserved / totalBays) * 100).round();

    final availableEvCount = filteredSlots
        .where((s) => s.isAvailable && s.type == SlotType.evCharging)
        .length;
    final availableAdaCount = filteredSlots
        .where((s) => s.isAvailable && s.type == SlotType.disabled)
        .length;
    final availableEvAdaCount = availableEvCount + availableAdaCount;
    final txCount = filteredBookings
        .where(
          (b) =>
              b.bookingStatus == BookingStatus.active ||
              b.bookingStatus == BookingStatus.completed,
        )
        .length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _LotSegmentChip(
                key: const Key('overview_filter_all'),
                label: l10n.t('allLots'),
                selected: _overviewLotFilter == null,
                palette: palette,
                onTap: () => setState(() => _overviewLotFilter = null),
              ),
              for (final lotId in _managedLots) ...[
                const SizedBox(width: 8),
                _LotSegmentChip(
                  key: Key('overview_filter_$lotId'),
                  label: _lotCode(lotId),
                  selected: _overviewLotFilter == lotId,
                  palette: palette,
                  onTap: () => setState(() => _overviewLotFilter = lotId),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          key: const Key('kpi_total_revenue'),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: palette.border, width: 1),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: AppTheme.parqVacantColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            l10n.t('totalRevenue'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: palette.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        CurrencyFormatter.format(totalRevenue),
                        maxLines: 1,
                        style: AppTheme.monoStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: palette.textStrong,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: palette.background,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: palette.border),
                ),
                child: Text(
                  '$txCount tx',
                  style: AppTheme.monoStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: palette.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: palette.border, width: 1),
          ),
          child: IntrinsicHeight(
            child: Row(
              children: [
                Expanded(
                  child: _ManagerKpiColumn(
                    key: const Key('kpi_active_bookings'),
                    label: l10n.t('bookingsActiveTab'),
                    value: '$activeBookingsCount',
                    subtitle: _overviewLotFilter == null
                        ? l10n.t('allLots')
                        : _lotCode(_overviewLotFilter!),
                    dotColor: AppTheme.parqReservedColor,
                    palette: palette,
                  ),
                ),
                VerticalDivider(width: 1, thickness: 1, color: palette.border),
                Expanded(
                  child: _ManagerKpiColumn(
                    key: const Key('kpi_occupancy_rate'),
                    label: l10n.t('liveOccupancyRate'),
                    value: '$occupancyRate%',
                    subtitle: '$occupiedOrReserved/$totalBays',
                    dotColor: AppTheme.parqOccupiedColor,
                    palette: palette,
                  ),
                ),
                VerticalDivider(width: 1, thickness: 1, color: palette.border),
                Expanded(
                  child: _ManagerKpiColumn(
                    key: const Key('kpi_ev_ada_available'),
                    label: l10n.t('availableEvAdaBays'),
                    value: '$availableEvAdaCount',
                    subtitle: 'EV $availableEvCount · ADA $availableAdaCount',
                    dotColor: AppTheme.parqVacantColor,
                    palette: palette,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          l10n.t('facilityOccupancyBreakdown'),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: palette.textStrong,
          ),
        ),
        const SizedBox(height: 10),
        for (final lotId in _managedLots) ...[
          _FacilityBreakdownCard(
            lot: _lotMetadata(lotId),
            lotCode: _lotCode(lotId),
            slots: lotsSlots[lotId] ?? const <ParkingSlotModel>[],
            isSelected: _overviewLotFilter == lotId,
            palette: palette,
            l10n: l10n,
            onTap: () {
              setState(() {
                _overviewLotFilter =
                    _overviewLotFilter == lotId ? null : lotId;
              });
            },
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Module 2: Live Bookings & Force Release
  // ---------------------------------------------------------------------------

  Widget _buildLiveBookingsTab(
    BuildContext context, {
    required AppLocalizations l10n,
    required _ParqPalette palette,
    required Map<String, List<ParkingSlotModel>> lotsSlots,
    required List<BookingModel> bookings,
    required AppStateController? appState,
  }) {
    final activeBookings = bookings
        .where((b) => b.bookingStatus == BookingStatus.active)
        .toList();
    final expiredBookings = bookings
        .where((b) => b.bookingStatus != BookingStatus.active)
        .toList();
    final showingExpired = _bookingsViewIndex == 1;
    final visibleList = showingExpired ? expiredBookings : activeBookings;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        Container(
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.border, width: 1),
          ),
          child: Row(
            children: [
              Expanded(
                child: _BookingsSegmentTab(
                  key: const Key('manager_bookings_tab_active'),
                  label: '${l10n.t('bookingsActiveTab')} (${activeBookings.length})',
                  selected: !showingExpired,
                  palette: palette,
                  onTap: () => setState(() => _bookingsViewIndex = 0),
                ),
              ),
              Expanded(
                child: _BookingsSegmentTab(
                  key: const Key('manager_bookings_tab_expired'),
                  label: '${l10n.t('bookingsExpiredTab')} (${expiredBookings.length})',
                  selected: showingExpired,
                  palette: palette,
                  onTap: () => setState(() => _bookingsViewIndex = 1),
                ),
              ),
            ],
          ),
        ),
        if (showingExpired && expiredBookings.isNotEmpty) ...[
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              key: const Key('manager_clear_expired_button'),
              onPressed: _isClearingExpired
                  ? null
                  : () =>
                      _confirmAndClearExpiredBookings(expiredBookings, l10n),
              icon: _isClearingExpired
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cleaning_services_outlined, size: 16),
              label: Text(
                _isClearingExpired
                    ? l10n.t('clearingExpired')
                    : l10n.t('clearExpired'),
              ),
            ),
          ),
        ] else
          const SizedBox(height: 12),
        if (visibleList.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.border, width: 1),
            ),
            child: Text(
              showingExpired
                  ? l10n.t('noExpiredBookings')
                  : l10n.t('noActiveBookings'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          )
        else
          for (final booking in visibleList) ...[
            _ManagerBookingCard(
              booking: booking,
              lotCode: _lotCode(booking.lotId),
              driverDisplay: _driverDisplayFor(booking, appState),
              slot: _findSlotForBooking(lotsSlots, booking),
              countdownText: showingExpired
                  ? '00:00:00'
                  : _formatCountdown(booking.endTime),
              isExpired: showingExpired ||
                  booking.endTime.toUtc().isBefore(_now.toUtc()),
              isReleasing:
                  !showingExpired && _releasingBookingIds.contains(booking.bookingId),
              palette: palette,
              l10n: l10n,
              onForceRelease: showingExpired
                  ? null
                  : () => _confirmAndForceRelease(booking, l10n),
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  ParkingSlotModel? _findSlotForBooking(
    Map<String, List<ParkingSlotModel>> lotsSlots,
    BookingModel booking,
  ) {
    final lotId = ParkingService.normalizeLotId(booking.lotId);
    final slots = lotsSlots[lotId];
    if (slots == null) {
      return null;
    }
    for (final slot in slots) {
      if (slot.slotId == booking.slotId) {
        return slot;
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Module 3: QR Gate Validator
  // ---------------------------------------------------------------------------

  Widget _buildQrGateTab(
    BuildContext context, {
    required AppLocalizations l10n,
    required _ParqPalette palette,
    required Map<String, List<ParkingSlotModel>> lotsSlots,
    required List<BookingModel> bookings,
  }) {
    final activeBookings = bookings
        .where((b) => b.bookingStatus == BookingStatus.active)
        .toList();

    final dropdownValue = activeBookings.any(
      (b) => b.bookingId == _selectedQuickPickBookingId,
    )
        ? _selectedQuickPickBookingId
        : null;

    final result = _qrValidationResult;
    final matchedBooking = result?.booking;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: palette.elevated,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ModuleHeader(
                icon: Icons.qr_code_scanner_rounded,
                title: l10n.t('qrGateTitle'),
                palette: palette,
              ),
              const SizedBox(height: 6),
              Text(
                l10n.t('qrGateSubtitle'),
                style: TextStyle(
                  fontFamily: AppTheme.parqFontFamily,
                  fontSize: 13,
                  color: palette.textMuted,
                ),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                key: ValueKey<String?>(
                  'qr_dropdown_${dropdownValue ?? 'none'}_${activeBookings.length}',
                ),
                initialValue: dropdownValue,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.t('quickPickActiveBooking'),
                  prefixIcon: const Icon(Icons.playlist_add_check_rounded),
                ),
                items: activeBookings
                    .map(
                      (b) => DropdownMenuItem<String>(
                        value: b.bookingId,
                        child: Text(
                          '${b.bookingId} • ${_lotCode(b.lotId)} • ${b.slotId} (${b.plateNumber.isNotEmpty ? b.plateNumber : '—'})',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: AppTheme.parqFontFamily,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: activeBookings.isEmpty
                    ? null
                    : (bookingId) {
                        if (bookingId == null) {
                          return;
                        }
                        final picked = activeBookings.firstWhere(
                          (b) => b.bookingId == bookingId,
                        );
                        final payload = picked.qrCode.isNotEmpty
                            ? picked.qrCode
                            : picked.bookingId;
                        setState(() {
                          _selectedQuickPickBookingId = bookingId;
                          _qrInputController.text = payload;
                        });
                        _runQrValidation(
                          rawInput: payload,
                          bookings: bookings,
                          lotsSlots: lotsSlots,
                          l10n: l10n,
                        );
                      },
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('qr_gate_input'),
                controller: _qrInputController,
                style: const TextStyle(
                  fontFamily: AppTheme.parqFontFamily,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                decoration: InputDecoration(
                  labelText: l10n.t('qrGateHint'),
                  prefixIcon: const Icon(Icons.qr_code_2_rounded),
                ),
                onSubmitted: (value) => _runQrValidation(
                  rawInput: value,
                  bookings: bookings,
                  lotsSlots: lotsSlots,
                  l10n: l10n,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('qr_gate_validate_button'),
                      onPressed: () => _runQrValidation(
                        rawInput: _qrInputController.text,
                        bookings: bookings,
                        lotsSlots: lotsSlots,
                        l10n: l10n,
                      ),
                      icon: const Icon(Icons.verified_outlined, size: 18),
                      label: Text(
                        l10n.t('validateTicket'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: const Key('qr_gate_clear_button'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                    onPressed: () {
                      setState(() {
                        _qrInputController.clear();
                        _selectedQuickPickBookingId = null;
                        _qrValidationResult = null;
                      });
                    },
                    child: Text(
                      l10n.t('clear'),
                      maxLines: 1,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (result != null) ...[
          const SizedBox(height: 16),
          _buildQrResultCard(
            context,
            result: result,
            matchedBooking: matchedBooking,
            lotsSlots: lotsSlots,
            l10n: l10n,
            palette: palette,
          ),
        ],
        const SizedBox(height: 18),
        _RecentChecksSection(
          key: const Key('qr_recent_checks_list'),
          checks: _recentQrChecks,
          palette: palette,
          l10n: l10n,
        ),
      ],
    );
  }

  Widget _buildQrResultCard(
    BuildContext context, {
    required QrGateValidationResult result,
    required BookingModel? matchedBooking,
    required Map<String, List<ParkingSlotModel>> lotsSlots,
    required AppLocalizations l10n,
    required _ParqPalette palette,
  }) {
    final accentColor = result.isGranted
        ? AppTheme.parqVacantColor
        : AppTheme.parqOccupiedColor;
    final currentSlot = matchedBooking != null
        ? _findSlotForBooking(lotsSlots, matchedBooking)
        : null;

    return Container(
      key: Key(result.isGranted ? 'qr_access_granted_card' : 'qr_invalid_card'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accentColor, width: 1.6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                result.isGranted
                    ? Icons.check_circle_rounded
                    : Icons.cancel_rounded,
                color: accentColor,
                size: 30,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  result.isGranted
                      ? l10n.t('accessGranted')
                      : l10n.t('invalidOrExpired'),
                  style: TextStyle(
                    fontFamily: AppTheme.parqFontFamily,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: accentColor,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
          if (!result.isGranted && result.failureReasonKey != null) ...[
            const SizedBox(height: 10),
            Text(
              l10n.t(result.failureReasonKey!),
              style: TextStyle(
                fontFamily: AppTheme.parqFontFamily,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: palette.textStrong,
              ),
            ),
          ],
          if (matchedBooking != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: palette.surface.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.border),
              ),
              child: Column(
                children: [
                  _MetaRow(
                    label: l10n.t('assignedBooking'),
                    value: matchedBooking.bookingId,
                    palette: palette,
                    tabular: true,
                  ),
                  const SizedBox(height: 6),
                  _MetaRow(
                    label: l10n.t('plateLabel'),
                    value: matchedBooking.plateNumber.isNotEmpty
                        ? matchedBooking.plateNumber
                        : '—',
                    palette: palette,
                    tabular: true,
                  ),
                  const SizedBox(height: 6),
                  _MetaRow(
                    label: l10n.t('selectFacility'),
                    value:
                        '${_lotCode(matchedBooking.lotId)} • ${matchedBooking.slotId}',
                    palette: palette,
                    tabular: true,
                  ),
                  const SizedBox(height: 6),
                  _MetaRow(
                    label: l10n.t('timeRemaining'),
                    value: _formatCountdown(matchedBooking.endTime),
                    palette: palette,
                    tabular: true,
                  ),
                ],
              ),
            ),
          ],
          if (result.isGranted && result.directions != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.directions_rounded,
                    color: AppTheme.parqVacantColor,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.t('bayDirections'),
                          style: TextStyle(
                            fontFamily: AppTheme.parqFontFamily,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: palette.textMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          result.directions!,
                          style: TextStyle(
                            fontFamily: AppTheme.parqFontFamily,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: palette.textStrong,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('simulate_gate_entry_button'),
              onPressed: _isMarkingGateParked ||
                      currentSlot?.status == SlotStatus.occupied
                  ? null
                  : () => _simulateGateEntry(
                        matchedBooking!,
                        lotsSlots,
                        l10n,
                      ),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.parqVacantColor,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
              ),
              icon: _isMarkingGateParked
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.local_parking_rounded),
              label: Text(
                currentSlot?.status == SlotStatus.occupied
                    ? l10n.t('parkedSensorActive')
                    : l10n.t('simulateGateEntry'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Module 4: Bay Control & Maintenance
  // ---------------------------------------------------------------------------

  Widget _buildBayControlTab(
    BuildContext context, {
    required AppLocalizations l10n,
    required _ParqPalette palette,
    required Map<String, List<ParkingSlotModel>> lotsSlots,
  }) {
    final slots = lotsSlots[_bayControlLotId] ??
        ParkingSeedData.slotsForLot(_bayControlLotId);
    final zones = CadZoneLayout.fromSlots(slots);

    final vacantCount = slots.where((s) => s.isAvailable).length;
    final occupiedCount = slots.where((s) => s.isOccupied).length;
    final reservedCount = slots.where((s) => s.isReserved).length;
    final maintCount = slots.where((s) => s.isMaintenance).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final lotId in _managedLots) ...[
                _LotSegmentChip(
                  key: Key('bay_control_$lotId'),
                  label: _lotCode(lotId),
                  selected: _bayControlLotId == lotId,
                  palette: palette,
                  onTap: () => setState(() => _bayControlLotId = lotId),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${_lotCode(_bayControlLotId)} · ${_lotMetadata(_bayControlLotId).name}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: palette.textStrong,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          l10n.t('tapBayToManage'),
          style: TextStyle(
            fontSize: 12,
            color: palette.textMuted,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          key: const Key('manager_bay_status_strip'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: palette.border, width: 1),
          ),
          child: Row(
            children: [
              _CompactLegendItem(
                label: l10n.t('vacant'),
                count: vacantCount,
                color: AppTheme.parqVacantColor,
                palette: palette,
              ),
              _CompactLegendItem(
                label: l10n.t('occupied'),
                count: occupiedCount,
                color: AppTheme.parqOccupiedColor,
                palette: palette,
              ),
              _CompactLegendItem(
                label: l10n.t('reserved'),
                count: reservedCount,
                color: AppTheme.parqReservedColor,
                palette: palette,
              ),
              _CompactLegendItem(
                label: l10n.t('maintenance'),
                count: maintCount,
                color: AppTheme.parqMaintenanceColor,
                palette: palette,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _ZoneGridSection(
          title: l10n.t('zoneNorthEntry'),
          slots: zones.top,
          lotId: _bayControlLotId,
          palette: palette,
          onTapSlot: (slot) => _openBayActionSheet(
            lotId: _bayControlLotId,
            slot: slot,
            l10n: l10n,
            palette: palette,
          ),
        ),
        const SizedBox(height: 12),
        _ZoneGridSection(
          title: l10n.t('zoneWestAda'),
          slots: zones.leftAda,
          lotId: _bayControlLotId,
          palette: palette,
          onTapSlot: (slot) => _openBayActionSheet(
            lotId: _bayControlLotId,
            slot: slot,
            l10n: l10n,
            palette: palette,
          ),
        ),
        const SizedBox(height: 12),
        _ZoneGridSection(
          title: l10n.t('zoneCentralEv'),
          slots: [...zones.islandNorth, ...zones.islandSouth],
          lotId: _bayControlLotId,
          palette: palette,
          onTapSlot: (slot) => _openBayActionSheet(
            lotId: _bayControlLotId,
            slot: slot,
            l10n: l10n,
            palette: palette,
          ),
        ),
        const SizedBox(height: 12),
        _ZoneGridSection(
          title: l10n.t('zoneEastPerimeter'),
          slots: zones.rightCol,
          lotId: _bayControlLotId,
          palette: palette,
          onTapSlot: (slot) => _openBayActionSheet(
            lotId: _bayControlLotId,
            slot: slot,
            l10n: l10n,
            palette: palette,
          ),
        ),
        const SizedBox(height: 12),
        _ZoneGridSection(
          title: l10n.t('zoneSouthExit'),
          slots: zones.bottom,
          lotId: _bayControlLotId,
          palette: palette,
          onTapSlot: (slot) => _openBayActionSheet(
            lotId: _bayControlLotId,
            slot: slot,
            l10n: l10n,
            palette: palette,
          ),
        ),
      ],
    );
  }

  Color _statusColor(SlotStatus status) {
    switch (status) {
      case SlotStatus.available:
        return AppTheme.parqVacantColor;
      case SlotStatus.occupied:
        return AppTheme.parqOccupiedColor;
      case SlotStatus.reserved:
        return AppTheme.parqReservedColor;
      case SlotStatus.maintenance:
        return AppTheme.parqMaintenanceColor;
    }
  }

  String _localizedStatus(SlotStatus status, AppLocalizations l10n) {
    switch (status) {
      case SlotStatus.available:
        return l10n.t('vacant');
      case SlotStatus.occupied:
        return l10n.t('occupied');
      case SlotStatus.reserved:
        return l10n.t('reserved');
      case SlotStatus.maintenance:
        return l10n.t('maintenance');
    }
  }
}

class _ParqPalette {
  final Color background;
  final Color surface;
  final Color elevated;
  final Color border;
  final Color textStrong;
  final Color textMuted;

  const _ParqPalette({
    required this.background,
    required this.surface,
    required this.elevated,
    required this.border,
    required this.textStrong,
    required this.textMuted,
  });

  factory _ParqPalette.fromBrightness(bool isDark) {
    if (isDark) {
      return const _ParqPalette(
        background: AppTheme.parqDarkBackground,
        surface: AppTheme.parqDarkSurface,
        elevated: AppTheme.parqDarkSurface,
        border: AppTheme.darkHairline,
        textStrong: AppTheme.darkTextPrimary,
        textMuted: AppTheme.darkTextSecondary,
      );
    }
    return const _ParqPalette(
      background: AppTheme.parqLightBackground,
      surface: AppTheme.parqLightSurface,
      elevated: AppTheme.parqLightSurface,
      border: AppTheme.lightHairline,
      textStrong: AppTheme.lightTextPrimary,
      textMuted: AppTheme.lightTextSecondary,
    );
  }
}

class _ModuleHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final _ParqPalette palette;

  const _ModuleHeader({
    required this.icon,
    required this.title,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 19, color: AppTheme.parqVacantColor),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: palette.textStrong,
            ),
          ),
        ),
      ],
    );
  }
}

class _LotSegmentChip extends StatelessWidget {
  final String label;
  final bool selected;
  final _ParqPalette palette;
  final VoidCallback onTap;

  const _LotSegmentChip({
    super.key,
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final bg = selected
        ? AppTheme.primaryCtaBackground(brightness)
        : palette.surface;
    final fg = selected
        ? AppTheme.primaryCtaForeground(brightness)
        : palette.textStrong;
    final borderColor = selected ? bg : palette.border;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Text(
            label,
            maxLines: 1,
            style: AppTheme.monoStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}

class _ManagerKpiColumn extends StatelessWidget {
  final String label;
  final String value;
  final String subtitle;
  final Color dotColor;
  final _ParqPalette palette;

  const _ManagerKpiColumn({
    super.key,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.dotColor,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: FittedBox(
                  alignment: AlignmentDirectional.centerStart,
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: palette.textMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: AppTheme.monoStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: palette.textStrong,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.monoStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: palette.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _BookingsSegmentTab extends StatelessWidget {
  final String label;
  final bool selected;
  final _ParqPalette palette;
  final VoidCallback onTap;

  const _BookingsSegmentTab({
    super.key,
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final bg = selected
        ? AppTheme.primaryCtaBackground(brightness)
        : Colors.transparent;
    final fg = selected
        ? AppTheme.primaryCtaForeground(brightness)
        : palette.textMuted;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: Container(
        margin: const EdgeInsets.all(3),
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QrCheckLogEntry {
  final String reference;
  final String lotBayLabel;
  final bool isGranted;
  final String detail;
  final DateTime checkedAt;

  const _QrCheckLogEntry({
    required this.reference,
    required this.lotBayLabel,
    required this.isGranted,
    required this.detail,
    required this.checkedAt,
  });
}

class _RecentChecksSection extends StatelessWidget {
  final List<_QrCheckLogEntry> checks;
  final _ParqPalette palette;
  final AppLocalizations l10n;

  const _RecentChecksSection({
    super.key,
    required this.checks,
    required this.palette,
    required this.l10n,
  });

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Row(
              children: [
                Icon(Icons.history_rounded, size: 17, color: palette.textMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.t('recentChecks'),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: palette.textStrong,
                    ),
                  ),
                ),
                Text(
                  '${checks.length}',
                  style: AppTheme.monoStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: palette.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: palette.border),
          if (checks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 22),
              child: Text(
                l10n.t('noRecentChecks'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: palette.textMuted,
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: checks.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, thickness: 1, color: palette.border),
              itemBuilder: (context, index) {
                final entry = checks[index];
                final color = entry.isGranted
                    ? AppTheme.parqVacantColor
                    : AppTheme.parqOccupiedColor;
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.lotBayLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.monoStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: palette.textStrong,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              entry.detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: color,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _formatTime(entry.checkedAt),
                        style: AppTheme.monoStyle(
                          fontSize: 11,
                          color: palette.textMuted,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _FacilityBreakdownCard extends StatelessWidget {
  final ParkingLotModel lot;
  final String lotCode;
  final List<ParkingSlotModel> slots;
  final bool isSelected;
  final _ParqPalette palette;
  final AppLocalizations l10n;
  final VoidCallback onTap;

  const _FacilityBreakdownCard({
    required this.lot,
    required this.lotCode,
    required this.slots,
    required this.isSelected,
    required this.palette,
    required this.l10n,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final total = slots.length;
    final vacant = slots.where((s) => s.isAvailable).length;
    final occupied = slots.where((s) => s.isOccupied).length;
    final reserved = slots.where((s) => s.isReserved).length;
    final maint = slots.where((s) => s.isMaintenance).length;
    final occRate =
        total == 0 ? 0 : (((occupied + reserved) / total) * 100).round();

    return Material(
      color: palette.elevated,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? AppTheme.parqVacantColor : palette.border,
              width: isSelected ? 1.6 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.parqVacantColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      lotCode,
                      style: const TextStyle(
                        fontFamily: AppTheme.parqFontFamily,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.parqVacantColor,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      lot.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.parqFontFamily,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: palette.textStrong,
                      ),
                    ),
                  ),
                  Text(
                    '$occRate%',
                    style: TextStyle(
                      fontFamily: AppTheme.parqFontFamily,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: palette.textStrong,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: SizedBox(
                  height: 8,
                  child: total == 0
                      ? ColoredBox(color: palette.border)
                      : Row(
                          children: [
                            if (occupied > 0)
                              Flexible(
                                flex: occupied,
                                child: const ColoredBox(
                                  color: AppTheme.parqOccupiedColor,
                                  child: SizedBox.expand(),
                                ),
                              ),
                            if (reserved > 0)
                              Flexible(
                                flex: reserved,
                                child: const ColoredBox(
                                  color: AppTheme.parqReservedColor,
                                  child: SizedBox.expand(),
                                ),
                              ),
                            if (maint > 0)
                              Flexible(
                                flex: maint,
                                child: ColoredBox(
                                  key: Key('facility_maint_segment_${lot.id}'),
                                  color: AppTheme.parqMaintenanceColor,
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            if (vacant > 0)
                              Flexible(
                                flex: vacant,
                                child: const ColoredBox(
                                  color: AppTheme.parqVacantColor,
                                  child: SizedBox.expand(),
                                ),
                              ),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _MiniStat(
                    color: AppTheme.parqVacantColor,
                    label: '${l10n.t('vacant')}: $vacant',
                    palette: palette,
                  ),
                  _MiniStat(
                    color: AppTheme.parqOccupiedColor,
                    label: '${l10n.t('occupied')}: $occupied',
                    palette: palette,
                  ),
                  _MiniStat(
                    color: AppTheme.parqReservedColor,
                    label: '${l10n.t('reserved')}: $reserved',
                    palette: palette,
                  ),
                  _MiniStat(
                    color: AppTheme.parqMaintenanceColor,
                    label: '${l10n.t('maintenance')}: $maint',
                    palette: palette,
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

class _MiniStat extends StatelessWidget {
  final Color color;
  final String label;
  final _ParqPalette palette;

  const _MiniStat({
    required this.color,
    required this.label,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontFamily: AppTheme.parqFontFamily,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: palette.textMuted,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _ManagerBookingCard extends StatelessWidget {
  final BookingModel booking;
  final String lotCode;
  final String driverDisplay;
  final ParkingSlotModel? slot;
  final String countdownText;
  final bool isExpired;
  final bool isReleasing;
  final _ParqPalette palette;
  final AppLocalizations l10n;
  final VoidCallback? onForceRelease;

  const _ManagerBookingCard({
    required this.booking,
    required this.lotCode,
    required this.driverDisplay,
    required this.slot,
    required this.countdownText,
    required this.isExpired,
    required this.isReleasing,
    required this.palette,
    required this.l10n,
    this.onForceRelease,
  });

  @override
  Widget build(BuildContext context) {
    final isActive = booking.bookingStatus == BookingStatus.active;
    final isParked = slot?.status == SlotStatus.occupied;
    final sensorColor =
        isParked ? AppTheme.parqVacantColor : AppTheme.parqReservedColor;
    final sensorLabel = isParked
        ? l10n.t('parkedSensorActive')
        : l10n.t('reservedAwaitingArrival');
    final accentBarColor = !isActive
        ? AppTheme.parqOccupiedColor
        : (isExpired ? AppTheme.parqOccupiedColor : sensorColor);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border, width: 1),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 3,
              color: accentBarColor,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  booking.bookingId,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.monoStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                    color: palette.textStrong,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: (isActive ? sensorColor : palette.textMuted)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: (isActive ? sensorColor : palette.textMuted)
                          .withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    isActive
                        ? sensorLabel
                        : booking.bookingStatus.value.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: isActive ? sensorColor : palette.textMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _MetaRow(
            label: l10n.t('driverLabel'),
            value: driverDisplay,
            palette: palette,
          ),
          const SizedBox(height: 4),
          _MetaRow(
            label: l10n.t('plateLabel'),
            value:
                booking.plateNumber.isNotEmpty ? booking.plateNumber : '—',
            palette: palette,
            tabular: true,
          ),
          const SizedBox(height: 4),
          _MetaRow(
            label: '$lotCode • ${booking.slotId}',
            value: CurrencyFormatter.format(booking.totalPrice),
            palette: palette,
            tabular: true,
          ),
          if (isActive) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: palette.border),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isExpired ? l10n.t('expired') : l10n.t('timeRemaining'),
                    style: TextStyle(
                      fontFamily: AppTheme.parqFontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isExpired
                          ? AppTheme.parqOccupiedColor
                          : palette.textMuted,
                    ),
                  ),
                  Text(
                    countdownText,
                    style: TextStyle(
                      fontFamily: AppTheme.parqFontFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: isExpired
                          ? AppTheme.parqOccupiedColor
                          : AppTheme.parqVacantColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            if (onForceRelease != null) ...[
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                key: Key('force_release_${booking.bookingId}'),
                onPressed: isReleasing ? null : onForceRelease,
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.occupiedBackground,
                  foregroundColor: AppTheme.parqOccupiedColor,
                  minimumSize: const Size.fromHeight(44),
                ),
                icon: isReleasing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.lock_open_rounded, size: 18),
                label: Text(l10n.t('forceEndReleaseBay')),
              ),
            ],
          ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  final String label;
  final String value;
  final _ParqPalette palette;
  final bool tabular;

  const _MetaRow({
    required this.label,
    required this.value,
    required this.palette,
    this.tabular = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: AppTheme.parqFontFamily,
            fontSize: 12,
            color: palette.textMuted,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.parqFontFamily,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: palette.textStrong,
              fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
            ),
          ),
        ),
      ],
    );
  }
}

class _CompactLegendItem extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  final _ParqPalette palette;

  const _CompactLegendItem({
    required this.label,
    required this.count,
    required this.color,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 4),
            Text(
              '$label $count',
              maxLines: 1,
              style: AppTheme.monoStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: palette.textStrong,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ZoneGridSection extends StatelessWidget {
  final String title;
  final List<ParkingSlotModel> slots;
  final String lotId;
  final _ParqPalette palette;
  final ValueChanged<ParkingSlotModel> onTapSlot;

  const _ZoneGridSection({
    required this.title,
    required this.slots,
    required this.lotId,
    required this.palette,
    required this.onTapSlot,
  });

  @override
  Widget build(BuildContext context) {
    if (slots.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.elevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontFamily: AppTheme.parqFontFamily,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: palette.textMuted,
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 600 ? 6 : 3;
              const spacing = 8.0;
              final tileWidth =
                  (constraints.maxWidth - spacing * (columns - 1)) / columns;

              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final slot in slots)
                    SizedBox(
                      width: tileWidth,
                      child: _ManagerBayTile(
                        key: Key('manager_bay_${lotId}_${slot.slotId}'),
                        slot: slot,
                        palette: palette,
                        onTap: () => onTapSlot(slot),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ManagerBayTile extends StatelessWidget {
  final ParkingSlotModel slot;
  final _ParqPalette palette;
  final VoidCallback onTap;

  const _ManagerBayTile({
    super.key,
    required this.slot,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = switch (slot.status) {
      SlotStatus.available => AppTheme.parqVacantColor,
      SlotStatus.occupied => AppTheme.parqOccupiedColor,
      SlotStatus.reserved => AppTheme.parqReservedColor,
      SlotStatus.maintenance => AppTheme.parqMaintenanceColor,
    };

    final statusShort = switch (slot.status) {
      SlotStatus.available => 'VACANT',
      SlotStatus.occupied => 'OCCUPIED',
      SlotStatus.reserved => 'RESERVED',
      SlotStatus.maintenance => 'MAINT',
    };

    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            children: [
              if (slot.isMaintenance)
                Positioned.fill(
                  child: DiagonalHatchOverlay(
                    color: AppTheme.parqMaintenanceColor.withAlpha(64),
                    step: 8,
                    strokeWidth: 1.0,
                  ),
                ),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: slot.isMaintenance ? palette.border : color.withValues(alpha: 0.55),
                    width: 1,
                  ),
                  color: slot.isMaintenance
                      ? Colors.transparent
                      : color.withValues(alpha: 0.06),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          slot.slotId,
                          style: AppTheme.monoStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                            color: palette.textStrong,
                          ),
                        ),
                        if (slot.type == SlotType.evCharging)
                          const Icon(
                            Icons.bolt_rounded,
                            size: 15,
                            color: Color(0xFF38BDF8),
                          )
                        else if (slot.type == SlotType.disabled)
                          const Icon(
                            Icons.accessible_rounded,
                            size: 15,
                            color: Color(0xFF60A5FA),
                          )
                        else if (slot.isMaintenance)
                          const Icon(
                            Icons.build_rounded,
                            size: 14,
                            color: AppTheme.parqMaintenanceColor,
                          )
                        else
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        statusShort,
                        style: AppTheme.monoStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: color,
                        ),
                      ),
                    ),
                    if (slot.plateNumber != null &&
                        slot.plateNumber!.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        slot.plateNumber!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.monoStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: palette.textMuted,
                        ),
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
