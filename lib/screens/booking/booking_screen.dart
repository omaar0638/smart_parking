import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_localizations.dart';
import '../../core/app_state_controller.dart';
import '../../core/currency_formatter.dart';
import '../../models/booking_model.dart';
import '../../models/parking_slot_model.dart';
import '../../services/auth_service.dart';
import '../../services/booking_service.dart';
import '../../services/parking_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/cad_floorplan_widgets.dart';
import '../../widgets/guest_auth_prompt.dart';
import 'booking_confirmation_screen.dart';

/// Complete booking form allowing drivers to select duration, confirm vehicle
/// plate details, inspect live pricing, and confirm a slot reservation.
class BookingScreen extends StatefulWidget {
  /// Target parking lot identifier passed from [SlotMapScreen].
  final String lotId;

  /// Selected available parking slot identifier (for example, `A01`).
  final String slotId;

  /// Optional display name of the parking facility.
  final String? lotName;

  /// Optional hourly rate of the parking lot.
  final double? pricePerHour;

  /// Physical category of the selected slot.
  final SlotType? slotType;

  /// Optional initial license plate override (defaults to user profile plate or empty).
  final String? initialPlateNumber;

  /// Optional injected [BookingService] instance.
  final BookingService? bookingService;

  /// Optional injected [ParkingService] instance.
  final ParkingService? parkingService;

  /// Optional injected [AuthService] instance.
  final AuthService? authService;

  /// Whether Firebase is initialized and available on this device.
  final bool firebaseAvailable;

  /// Optional callback invoked when booking confirmation or cancellation changes slot state.
  final ValueChanged<SlotStatus>? onSlotStatusChanged;

  /// Optional callback routing a Guest user to the Sign In screen.
  final VoidCallback? onRequestSignIn;

  /// Creates a [BookingScreen].
  const BookingScreen({
    super.key,
    required this.lotId,
    required this.slotId,
    this.lotName,
    this.pricePerHour,
    this.slotType,
    this.initialPlateNumber,
    this.bookingService,
    this.parkingService,
    this.authService,
    this.firebaseAvailable = true,
    this.onSlotStatusChanged,
    this.onRequestSignIn,
  });

  @override
  State<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<BookingScreen> {
  static const List<int> _presetHours = <int>[1, 2, 4, 8];
  static const int _minHours = 1;
  static const int _maxHours = 24;

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final GlobalKey _plateFieldKey = GlobalKey();
  final GlobalKey _paymentSectionKey = GlobalKey();
  final GlobalKey _cardNumberFieldKey = GlobalKey();
  final GlobalKey _cardExpiryFieldKey = GlobalKey();
  final GlobalKey _cardCvvFieldKey = GlobalKey();

  late final TextEditingController _plateController;
  final TextEditingController _notesController = TextEditingController();
  final TextEditingController _cardholderNameController =
      TextEditingController();
  final TextEditingController _cardNumberController = TextEditingController();
  final TextEditingController _cardExpiryController = TextEditingController();
  final TextEditingController _cardCvvController = TextEditingController();

  final FocusNode _plateFocusNode = FocusNode();
  final FocusNode _cardholderNameFocusNode = FocusNode();
  final FocusNode _cardNumberFocusNode = FocusNode();
  final FocusNode _cardExpiryFocusNode = FocusNode();
  final FocusNode _cardCvvFocusNode = FocusNode();

  int _durationHours = 1;
  bool _isSubmitting = false;
  bool _userEditedPlate = false;
  bool _seededPlateFromScope = false;
  bool _obscureCvv = true;
  bool _showPaymentValidationError = false;
  String? _errorMessage;

  double get _hourlyRate =>
      (widget.pricePerHour != null && widget.pricePerHour! > 0)
          ? widget.pricePerHour!
          : CurrencyFormatter.standardHourlyRate;

  double get _totalCost =>
      double.parse((_hourlyRate * _durationHours).toStringAsFixed(2));

  SlotType get _resolvedSlotType => widget.slotType ?? SlotType.standard;

  String get _rtdbLotId =>
      (widget.lotId.startsWith('osm_') || widget.lotId.startsWith('fallback_'))
          ? 'lot_01'
          : widget.lotId;

  String get _facilityTitle =>
      (widget.lotName != null && widget.lotName!.trim().isNotEmpty)
          ? widget.lotName!.trim()
          : 'Central Plaza Smart Garage';

  @override
  void initState() {
    super.initState();
    _plateController = TextEditingController(
      text: widget.initialPlateNumber ?? '',
    );
    _plateController.addListener(_onPlateChanged);
    _prefillUserPlate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_seededPlateFromScope || widget.initialPlateNumber != null) {
      return;
    }
    _seededPlateFromScope = true;
    final scopePlate = AppStateScope.maybeOf(context)?.defaultPlateNumber;
    if (scopePlate != null &&
        scopePlate.trim().isNotEmpty &&
        !_userEditedPlate) {
      _plateController.removeListener(_onPlateChanged);
      _plateController.text = scopePlate.trim().toUpperCase();
      _plateController.addListener(_onPlateChanged);
    }
  }

  @override
  void dispose() {
    _plateController.removeListener(_onPlateChanged);
    _plateController.dispose();
    _notesController.dispose();
    _cardholderNameController.dispose();
    _cardNumberController.dispose();
    _cardExpiryController.dispose();
    _cardCvvController.dispose();
    _plateFocusNode.dispose();
    _cardholderNameFocusNode.dispose();
    _cardNumberFocusNode.dispose();
    _cardExpiryFocusNode.dispose();
    _cardCvvFocusNode.dispose();
    super.dispose();
  }

  static String _digitsOnly(String raw) =>
      raw.replaceAll(RegExp(r'[^0-9]'), '');

  /// Extracts only the last 4 digits (or all entered digits if fewer than 4).
  /// Never returns the full card number when longer than 4 digits.
  String _extractCardLast4() {
    final digits = _digitsOnly(_cardNumberController.text);
    if (digits.length <= 4) {
      return digits;
    }
    return digits.substring(digits.length - 4);
  }

  String _extractTrimmedCardholderName() =>
      _cardholderNameController.text.trim();

  bool _isPlateValid() {
    final trimmed = _plateController.text.trim();
    return trimmed.isNotEmpty && trimmed.length >= 3;
  }

  bool _isCardNumberValid() => _digitsOnly(_cardNumberController.text).isNotEmpty;

  bool _isCardExpiryValid() => _digitsOnly(_cardExpiryController.text).isNotEmpty;

  bool _isCardCvvValid() => _digitsOnly(_cardCvvController.text).isNotEmpty;

  void _clearPaymentErrorIfResolved() {
    if (!_showPaymentValidationError) {
      return;
    }
    if (_isCardNumberValid() && _isCardExpiryValid() && _isCardCvvValid()) {
      setState(() {
        _showPaymentValidationError = false;
      });
    }
  }

  void _scrollToAndFocusFirstInvalidField() {
    GlobalKey targetKey;
    FocusNode targetFocus;
    if (!_isPlateValid()) {
      targetKey = _plateFieldKey;
      targetFocus = _plateFocusNode;
    } else if (!_isCardNumberValid()) {
      targetKey = _cardNumberFieldKey;
      targetFocus = _cardNumberFocusNode;
    } else if (!_isCardExpiryValid()) {
      targetKey = _cardExpiryFieldKey;
      targetFocus = _cardExpiryFocusNode;
    } else {
      targetKey = _cardCvvFieldKey;
      targetFocus = _cardCvvFocusNode;
    }

    targetFocus.requestFocus();
    final targetContext =
        targetKey.currentContext ?? _paymentSectionKey.currentContext;
    if (targetContext != null) {
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignment: 0.3,
      );
    }
  }

  void _onPlateChanged() {
    _userEditedPlate = true;
  }

  Future<void> _prefillUserPlate() async {
    if (widget.initialPlateNumber != null) {
      return;
    }
    final canQueryAuth = widget.authService != null ||
        (widget.firebaseAvailable && Firebase.apps.isNotEmpty);
    if (!canQueryAuth) {
      return;
    }

    try {
      final auth = widget.authService ?? AuthService();
      final user = auth.currentUser;
      if (user == null) {
        return;
      }
      final profile = await auth
          .getUserProfile(user.uid)
          .timeout(const Duration(seconds: 4));
      final plate = profile?.plateNumber.trim().toUpperCase();
      if (!mounted || _userEditedPlate || plate == null || plate.isEmpty) {
        return;
      }
      _plateController.removeListener(_onPlateChanged);
      _plateController.text = plate;
      _plateController.addListener(_onPlateChanged);
    } catch (_) {
      // Keep default plate when profile lookup is unavailable.
    }
  }

  void _setDuration(int hours) {
    final clamped = hours.clamp(_minHours, _maxHours);
    if (clamped == _durationHours) {
      return;
    }
    setState(() {
      _durationHours = clamped;
      _errorMessage = null;
    });
  }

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

  String _formatClockTime(DateTime dt) {
    final local = dt.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  String _readableError(Object error) {
    final l10n = AppLocalizations.of(context);
    if (error is FirebaseException) {
      debugPrint(
        '[BookingScreen] FirebaseException (${error.plugin}/${error.code}): ${error.message}',
      );
      if (error.code == 'permission-denied') {
        return l10n.t('bookingPermissionDenied');
      }
      if (error.code == 'unauthenticated') {
        return l10n.t('bookingSignInRequired');
      }
      if (error.code == 'unavailable' ||
          error.code == 'network-request-failed' ||
          error.code == 'deadline-exceeded') {
        return l10n.t('bookingNetworkError');
      }
    }
    final raw = error.toString().trim();
    final lower = raw.toLowerCase();
    if (lower.contains('permission-denied') ||
        lower.contains("doesn't have permission")) {
      debugPrint('[BookingScreen] Raw permission error: $raw');
      return l10n.t('bookingPermissionDenied');
    }
    if (raw.startsWith('Bad state: ')) {
      return raw.substring('Bad state: '.length);
    }
    return raw;
  }

  String _resolveUserId() {
    final canReadAuth = widget.authService != null ||
        (widget.firebaseAvailable && Firebase.apps.isNotEmpty);
    if (!canReadAuth) {
      return 'guest_local';
    }
    try {
      final auth = widget.authService ?? AuthService();
      return auth.currentUser?.uid ?? 'guest_local';
    } catch (_) {
      return 'guest_local';
    }
  }

  Future<BookingModel> _reserveViaRtdb({
    required ParkingService parkingService,
    required String userId,
    required DateTime startUtc,
    required DateTime endUtc,
    required double totalCost,
    String plateNumber = '',
    String cardLast4 = '',
    String cardholderName = '',
  }) async {
    final localBooking = _buildLocalBooking(
      userId: userId,
      startUtc: startUtc,
      endUtc: endUtc,
      totalCost: totalCost,
      plateNumber: plateNumber,
      cardLast4: cardLast4,
      cardholderName: cardholderName,
    );
    try {
      final currentSlots = await parkingService
          .fetchSlotsOnce(_rtdbLotId)
          .timeout(const Duration(seconds: 5));
      for (final slot in currentSlots) {
        if (slot.slotId == ParkingSlotModel.normalizeSlotId(widget.slotId) &&
            !slot.isAvailable) {
          throw StateError(
            'Slot ${widget.slotId} is currently ${slot.status.value} and cannot be booked.',
          );
        }
      }
      await parkingService
          .updateSlotStatus(
            lotId: _rtdbLotId,
            slotId: widget.slotId,
            status: SlotStatus.reserved,
            plateNumber: plateNumber,
            bookingId: localBooking.bookingId,
            currency: CurrencyFormatter.code,
            paymentMethod: 'mock_card',
            demoPaymentStatus: 'paid_demo',
            cardLast4: cardLast4,
            cardholderName: cardholderName,
          )
          .timeout(const Duration(seconds: 5));
    } on FirebaseException catch (error) {
      if (error.code != 'no-app') {
        rethrow;
      }
    }

    return localBooking;
  }

  BookingModel _buildLocalBooking({
    required String userId,
    required DateTime startUtc,
    required DateTime endUtc,
    required double totalCost,
    String plateNumber = '',
    String cardLast4 = '',
    String cardholderName = '',
  }) {
    final bookingId =
        'BK-${startUtc.millisecondsSinceEpoch.toRadixString(36).toUpperCase()}';
    return BookingModel(
      bookingId: bookingId,
      userId: userId,
      lotId: widget.lotId,
      slotId: ParkingSlotModel.normalizeSlotId(widget.slotId),
      startTime: startUtc,
      endTime: endUtc,
      totalPrice: totalCost,
      paymentStatus: PaymentStatus.paid,
      bookingStatus: BookingStatus.active,
      qrCode:
          'SPMS|$bookingId|$_rtdbLotId|${ParkingSlotModel.normalizeSlotId(widget.slotId)}|${startUtc.millisecondsSinceEpoch}',
      plateNumber: plateNumber,
      paymentMethod: 'mock_card',
      currency: CurrencyFormatter.code,
      demoPaymentStatus: 'paid_demo',
      cardLast4: cardLast4,
      cardholderName: cardholderName,
      createdAt: startUtc,
    );
  }

  Future<void> _submitBooking() async {
    if (_isSubmitting) {
      return;
    }
    if (AppStateScope.maybeOf(context)?.isGuest == true) {
      await showGuestBookingRestrictedDialog(
        context,
        onSignIn: widget.onRequestSignIn,
      );
      return;
    }
    final formState = _formKey.currentState;
    final isFormValid = formState?.validate() ?? false;
    final hasInvalidPayment = !_isCardNumberValid() ||
        !_isCardExpiryValid() ||
        !_isCardCvvValid();
    if (!isFormValid || hasInvalidPayment) {
      setState(() {
        _showPaymentValidationError = hasInvalidPayment;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _scrollToAndFocusFirstInvalidField();
        }
      });
      return;
    }

    final plateNumber = _plateController.text.trim().toUpperCase();
    final notes = _notesController.text.trim();
    // Extract only non-sensitive metadata; full card number, expiry, and CVV
    // are never persisted, cached, printed, or logged.
    final cardLast4 = _extractCardLast4();
    final cardholderName = _extractTrimmedCardholderName();
    final startUtc = DateTime.now().toUtc();
    final endUtc = startUtc.add(Duration(hours: _durationHours));
    final totalCost = _totalCost;
    final userId = _resolveUserId();

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _showPaymentValidationError = false;
    });

    try {
      final hasLiveFirebase =
          widget.firebaseAvailable && Firebase.apps.isNotEmpty;
      if (hasLiveFirebase &&
          widget.bookingService == null &&
          userId == 'guest_local') {
        throw StateError(AppLocalizations.of(context).t('bookingSignInRequired'));
      }
      BookingModel createdBooking;
      var persistedInFirestore = false;

      if (widget.bookingService != null || hasLiveFirebase) {
        final bs = widget.bookingService ?? BookingService();
        try {
          createdBooking = await bs
              .createBooking(
                userId: userId,
                lotId: _rtdbLotId,
                slotId: widget.slotId,
                startTime: startUtc,
                endTime: endUtc,
                totalPrice: totalCost,
                pricePerHour: _hourlyRate,
                paymentStatus: PaymentStatus.paid,
                plateNumber: plateNumber,
                paymentMethod: 'mock_card',
                currency: CurrencyFormatter.code,
                demoPaymentStatus: 'paid_demo',
                cardLast4: cardLast4,
                cardholderName: cardholderName,
              )
              .timeout(const Duration(seconds: 6));
          persistedInFirestore = true;
        } on StateError {
          rethrow;
        } on ArgumentError {
          rethrow;
        } on FirebaseException catch (error) {
          debugPrint(
            '[BookingScreen] createBooking failed (${error.plugin}/${error.code}): ${error.message}',
          );
          // Do not mask an RTDB rule rejection by retrying a weaker fallback write.
          if (error.plugin == 'firebase_database') {
            rethrow;
          }
          createdBooking = await _reserveViaRtdb(
            parkingService: widget.parkingService ?? ParkingService(),
            userId: userId,
            startUtc: startUtc,
            endUtc: endUtc,
            totalCost: totalCost,
            plateNumber: plateNumber,
            cardLast4: cardLast4,
            cardholderName: cardholderName,
          );
        } on TimeoutException {
          createdBooking = await _reserveViaRtdb(
            parkingService: widget.parkingService ?? ParkingService(),
            userId: userId,
            startUtc: startUtc,
            endUtc: endUtc,
            totalCost: totalCost,
            plateNumber: plateNumber,
            cardLast4: cardLast4,
            cardholderName: cardholderName,
          );
        }
      } else if (widget.parkingService != null) {
        createdBooking = await _reserveViaRtdb(
          parkingService: widget.parkingService!,
          userId: userId,
          startUtc: startUtc,
          endUtc: endUtc,
          totalCost: totalCost,
          plateNumber: plateNumber,
          cardLast4: cardLast4,
          cardholderName: cardholderName,
        );
      } else {
        createdBooking = _buildLocalBooking(
          userId: userId,
          startUtc: startUtc,
          endUtc: endUtc,
          totalCost: totalCost,
          plateNumber: plateNumber,
          cardLast4: cardLast4,
          cardholderName: cardholderName,
        );
      }

      if (!mounted) {
        return;
      }

      final l10n = AppLocalizations.of(context);
      final appState = AppStateScope.maybeOf(context);
      appState?.addBookingRecord(
        LocalBookingRecord(
          booking: createdBooking,
          facilityName: _facilityTitle,
          slotType: _resolvedSlotType,
          plateNumber: plateNumber,
          durationHours: _durationHours,
          notes: notes.isEmpty ? null : notes,
          paymentMethodLabel: l10n.maskedCardPaymentStatus(
            cardLast4: cardLast4,
            isDemoPaid: true,
          ),
          persistedInFirestore: persistedInFirestore,
        ),
      );
      widget.onSlotStatusChanged?.call(SlotStatus.reserved);

      await Navigator.of(context).pushReplacement<BookingFlowResult, BookingFlowResult>(
        MaterialPageRoute<BookingFlowResult>(
          builder: (context) => BookingConfirmationScreen(
            booking: createdBooking,
            durationHours: _durationHours,
            plateNumber: plateNumber,
            lotName: widget.lotName,
            slotType: _resolvedSlotType,
            notes: notes.isEmpty ? null : notes,
            persistedInFirestore: persistedInFirestore,
            bookingService: widget.bookingService,
            parkingService: widget.parkingService,
            firebaseAvailable: widget.firebaseAvailable,
            onSlotStatusChanged: widget.onSlotStatusChanged,
          ),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isSubmitting = false;
        _errorMessage = _readableError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final nowLocal = DateTime.now();
    final endLocal = nowLocal.add(Duration(hours: _durationHours));
    final slotTypeColor = _resolvedSlotType == SlotType.evCharging
        ? CadColors.cyan
        : (_resolvedSlotType == SlotType.disabled
            ? CadColors.adaBlue
            : CadColors.vacant);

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
      child: Scaffold(
        backgroundColor: CadColors.scaffoldBg,
        appBar: AppBar(
          backgroundColor: CadColors.panelBg,
          foregroundColor: CadColors.textStrong,
          iconTheme: const IconThemeData(color: CadColors.textStrong),
          elevation: 0,
          title: const Text(
            'Reserve Parking Slot',
            style: TextStyle(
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
              child: Form(
                key: _formKey,
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Slot Summary Header Card
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: CadColors.panelBg,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: CadColors.borderSubtle,
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 64,
                                    height: 64,
                                    decoration: BoxDecoration(
                                      color: CadColors.vacant.withAlpha(24),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: CadColors.vacant,
                                        width: 1.4,
                                      ),
                                    ),
                                    child: Center(
                                      child: Text(
                                        widget.slotId,
                                        style: const TextStyle(
                                          color: CadColors.textStrong,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w800,
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _facilityTitle,
                                          style: const TextStyle(
                                            color: CadColors.textStrong,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w800,
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          widget.lotId,
                                          style: const TextStyle(
                                            color: CadColors.textMuted,
                                            fontSize: 12,
                                            fontFamily: 'monospace',
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 9,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color:
                                                    slotTypeColor.withAlpha(28),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: slotTypeColor
                                                      .withAlpha(110),
                                                ),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    AppTheme.slotTypeIcon(
                                                      _resolvedSlotType,
                                                    ),
                                                    size: 14,
                                                    color: slotTypeColor,
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Flexible(
                                                    child: Text(
                                                      _slotTypeLabel(
                                                        _resolvedSlotType,
                                                      ),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        color: slotTypeColor,
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 9,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: CadColors.panelInset,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color:
                                                      CadColors.borderBright,
                                                ),
                                              ),
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(
                                                  CurrencyFormatter
                                                      .formatHourly(
                                                    _hourlyRate,
                                                  ),
                                                  maxLines: 1,
                                                  style: AppTheme.monoStyle(
                                                    color: CadColors.textStrong,
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Duration Selection Card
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
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'BOOKING DURATION',
                                    style: TextStyle(
                                      color: CadColors.cyan,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: _presetHours.map((hours) {
                                      final isSelected =
                                          _durationHours == hours;
                                      return Expanded(
                                        child: Padding(
                                          padding: EdgeInsets.only(
                                            right: hours == _presetHours.last
                                                ? 0
                                                : 8,
                                          ),
                                          child: InkWell(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            onTap: _isSubmitting
                                                ? null
                                                : () => _setDuration(hours),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                vertical: 11,
                                              ),
                                              decoration: BoxDecoration(
                                                color: isSelected
                                                    ? CadColors.cyan
                                                        .withAlpha(34)
                                                    : CadColors.panelInset,
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                                border: Border.all(
                                                  color: isSelected
                                                      ? CadColors.cyan
                                                      : CadColors.borderSubtle,
                                                  width: isSelected ? 1.5 : 1.0,
                                                ),
                                              ),
                                              child: Text(
                                                '${hours}h',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  color: isSelected
                                                      ? CadColors.cyan
                                                      : CadColors.textStrong,
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 14,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                  const SizedBox(height: 14),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: CadColors.panelInset,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: CadColors.borderSubtle,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        const Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Custom Hours',
                                                style: TextStyle(
                                                  color: CadColors.textStrong,
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              Text(
                                                '1 to 24 hours',
                                                style: TextStyle(
                                                  color: CadColors.textMuted,
                                                  fontSize: 11.5,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          key: const Key(
                                            'decrease_duration_button',
                                          ),
                                          tooltip: 'Decrease hours',
                                          onPressed: (_isSubmitting ||
                                                  _durationHours <= _minHours)
                                              ? null
                                              : () => _setDuration(
                                                    _durationHours - 1,
                                                  ),
                                          icon: const Icon(
                                            Icons.remove_circle_outline_rounded,
                                          ),
                                          color: CadColors.textStrong,
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                          ),
                                          child: Text(
                                            '$_durationHours ${_durationHours == 1 ? 'hr' : 'hrs'}',
                                            key: const Key(
                                              'custom_duration_value',
                                            ),
                                            style: const TextStyle(
                                              color: CadColors.cyan,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w800,
                                              fontFamily: 'monospace',
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          key: const Key(
                                            'increase_duration_button',
                                          ),
                                          tooltip: 'Increase hours',
                                          onPressed: (_isSubmitting ||
                                                  _durationHours >= _maxHours)
                                              ? null
                                              : () => _setDuration(
                                                    _durationHours + 1,
                                                  ),
                                          icon: const Icon(
                                            Icons.add_circle_outline_rounded,
                                          ),
                                          color: CadColors.textStrong,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.schedule_rounded,
                                        size: 15,
                                        color: CadColors.textMuted,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          'Window: ${_formatClockTime(nowLocal)} - ${_formatClockTime(endLocal)} • 15-min arrival grace period',
                                          style: const TextStyle(
                                            color: CadColors.textMuted,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Vehicle Plate & Notes Card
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
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'VEHICLE DETAILS',
                                    style: TextStyle(
                                      color: CadColors.cyan,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                  Builder(
                                    builder: (context) {
                                      final appState =
                                          AppStateScope.maybeOf(context);
                                      if (appState == null ||
                                          appState.vehicles.isEmpty) {
                                        return const SizedBox.shrink();
                                      }
                                      return Padding(
                                        padding: const EdgeInsets.only(top: 10),
                                        child: Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          children: appState.vehicles
                                              .map((vehicle) {
                                            final isPicked =
                                                _plateController.text
                                                        .trim()
                                                        .toUpperCase() ==
                                                    vehicle.plateNumber;
                                            return ChoiceChip(
                                              backgroundColor:
                                                  AppTheme.darkSurface,
                                              selectedColor:
                                                  AppTheme.darkTextPrimary,
                                              checkmarkColor:
                                                  AppTheme.darkBackground,
                                              side: BorderSide(
                                                color: isPicked
                                                    ? AppTheme.darkTextPrimary
                                                    : AppTheme.darkHairline,
                                              ),
                                              label: Text(
                                                '${vehicle.plateNumber} (${vehicle.label})',
                                                style: TextStyle(
                                                  color: isPicked
                                                      ? AppTheme.darkBackground
                                                      : AppTheme.darkTextPrimary,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              selected: isPicked,
                                              onSelected: _isSubmitting
                                                  ? null
                                                  : (_) {
                                                      setState(() {
                                                        _plateController
                                                            .removeListener(
                                                          _onPlateChanged,
                                                        );
                                                        _plateController.text =
                                                            vehicle.plateNumber;
                                                        _userEditedPlate = true;
                                                        _plateController
                                                            .addListener(
                                                          _onPlateChanged,
                                                        );
                                                      });
                                                    },
                                            );
                                          }).toList(),
                                        ),
                                      );
                                    },
                                  ),
                                  Builder(
                                    builder: (context) {
                                      final appState =
                                          AppStateScope.maybeOf(context);
                                      final defaultPayment =
                                          appState?.defaultPaymentMethod;
                                      if (defaultPayment == null) {
                                        return const SizedBox.shrink();
                                      }
                                      return Padding(
                                        padding: const EdgeInsets.only(top: 10),
                                        child: Row(
                                          children: [
                                            const Icon(
                                              Icons.credit_card_rounded,
                                              size: 15,
                                              color: CadColors.cyan,
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                'Payment: ${defaultPayment.displayName}',
                                                style: const TextStyle(
                                                  color: CadColors.textMuted,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 12),
                                  Container(
                                    key: _plateFieldKey,
                                    child: TextFormField(
                                      key: const Key('vehicle_plate_field'),
                                      controller: _plateController,
                                      focusNode: _plateFocusNode,
                                      enabled: !_isSubmitting,
                                      textCapitalization:
                                          TextCapitalization.characters,
                                      style: const TextStyle(
                                        color: CadColors.textStrong,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.8,
                                      ),
                                      decoration: const InputDecoration(
                                        labelText: 'Vehicle Plate Number',
                                        hintText:
                                            'Enter license plate (e.g. 06 ANK 101)',
                                        prefixIcon: Icon(
                                          Icons.directions_car_outlined,
                                        ),
                                        filled: true,
                                        fillColor: CadColors.panelInset,
                                      ),
                                      validator: (value) {
                                        final trimmed = (value ?? '').trim();
                                        if (trimmed.isEmpty) {
                                          return 'Please enter your vehicle plate number.';
                                        }
                                        if (trimmed.length < 3) {
                                          return 'Plate number must be at least 3 characters.';
                                        }
                                        return null;
                                      },
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    key: const Key('booking_notes_field'),
                                    controller: _notesController,
                                    enabled: !_isSubmitting,
                                    maxLines: 2,
                                    style: const TextStyle(
                                      color: CadColors.textStrong,
                                    ),
                                    decoration: InputDecoration(
                                      labelText: 'Notes (Optional)',
                                      hintText:
                                          'Optional instructions or EV charging notes',
                                      prefixIcon: const Icon(
                                        Icons.notes_rounded,
                                      ),
                                      filled: true,
                                      fillColor: CadColors.panelInset,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Mandatory Simulated Demo Payment Card Section
                            _buildDemoPaymentCardSection(context),

                            if (_errorMessage != null) ...[
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: CadColors.occupied.withAlpha(28),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: CadColors.occupied.withAlpha(140),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(
                                      Icons.error_outline_rounded,
                                      color: CadColors.occupied,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _errorMessage!,
                                        style: const TextStyle(
                                          color: CadColors.textStrong,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                    // Live Cost & Confirm Booking Footer Bar
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      decoration: const BoxDecoration(
                        color: CadColors.panelBg,
                        border: Border(
                          top: BorderSide(color: CadColors.borderSubtle),
                        ),
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final totalLabel = Text(
                            'Total ($_durationHours ${_durationHours == 1 ? 'hr' : 'hrs'})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: CadColors.textMuted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          );
                          final totalAmount = FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              CurrencyFormatter.format(_totalCost),
                              key: const Key('live_total_cost'),
                              maxLines: 1,
                              style: AppTheme.monoStyle(
                                color: CadColors.vacant,
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          );
                          final confirmButton = FilledButton.icon(
                            key: const Key('confirm_booking_button'),
                            onPressed: _isSubmitting ? null : _submitBooking,
                            style: FilledButton.styleFrom(
                              backgroundColor: CadColors.vacant,
                              foregroundColor: CadColors.scaffoldBg,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 14,
                              ),
                            ),
                            icon: _isSubmitting
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: CadColors.scaffoldBg,
                                    ),
                                  )
                                : const Icon(Icons.check_circle_outline_rounded),
                            label: Text(
                              _isSubmitting
                                  ? 'Confirming...'
                                  : 'Confirm Booking',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          );

                          if (constraints.maxWidth < 330) {
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(child: totalLabel),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: AlignmentDirectional.centerEnd,
                                        child: Text(
                                          CurrencyFormatter.format(_totalCost),
                                          key: const Key('live_total_cost'),
                                          maxLines: 1,
                                          style: AppTheme.monoStyle(
                                            color: CadColors.vacant,
                                            fontSize: 22,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                confirmButton,
                              ],
                            );
                          }

                          return Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    totalLabel,
                                    const SizedBox(height: 2),
                                    totalAmount,
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Flexible(
                                flex: 2,
                                child: Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: confirmButton,
                                ),
                              ),
                            ],
                          );
                        },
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

  Widget _buildDemoPaymentCardSection(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final colorScheme = theme.colorScheme;
    final isDark = brightness == Brightness.dark;
    final cardBg = AppTheme.surfaceColor(brightness);
    final fieldBg =
        isDark ? AppTheme.darkElevatedCard : AppTheme.lightElevatedCard;
    final borderColor = _showPaymentValidationError
        ? AppTheme.occupiedColor.withAlpha(170)
        : AppTheme.hairlineColor(brightness);
    final primaryText =
        isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary;
    final secondaryText =
        isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary;
    final accent = AppTheme.availableColor;

    InputDecoration fieldDecoration({
      required String label,
      required String hint,
      Widget? prefixIcon,
      Widget? suffixIcon,
    }) {
      return InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: prefixIcon,
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: fieldBg,
        labelStyle: TextStyle(color: secondaryText, fontSize: 13),
        hintStyle: TextStyle(color: secondaryText.withAlpha(175), fontSize: 13),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: AppTheme.hairlineColor(brightness)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: AppTheme.hairlineColor(brightness)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: accent, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(
            color: AppTheme.occupiedColor,
            width: 1.2,
          ),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(
            color: AppTheme.occupiedColor,
            width: 1.5,
          ),
        ),
        errorMaxLines: 2,
      );
    }

    return Container(
      key: _paymentSectionKey,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.credit_card_rounded,
                size: 16,
                color: accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.t('paymentDetailsSection'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: accent,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.reservedBackground,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppTheme.reservedBorder),
                ),
                child: Text(
                  l10n.t('demoPaymentBadge'),
                  style: const TextStyle(
                    color: AppTheme.reservedColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: fieldBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.hairlineColor(brightness)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: AppTheme.reservedColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.t('demoPaymentNotice'),
                    style: TextStyle(
                      color: secondaryText,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          // 1. Cardholder Name (Optional)
          TextFormField(
            key: const Key('cardholder_name_field'),
            controller: _cardholderNameController,
            focusNode: _cardholderNameFocusNode,
            enabled: !_isSubmitting,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            style: TextStyle(
              color: primaryText,
              fontWeight: FontWeight.w600,
            ),
            decoration: fieldDecoration(
              label: l10n.t('cardholderNameLabel'),
              hint: l10n.t('cardholderNameHint'),
              prefixIcon: Icon(
                Icons.person_outline_rounded,
                color: secondaryText,
                size: 20,
              ),
            ),
          ),
          const SizedBox(height: 12),
          // 2. Card Number (Required, LTR, digits only, space every 4 digits, max 16)
          Container(
            key: _cardNumberFieldKey,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: TextFormField(
                key: const Key('card_number_field'),
                controller: _cardNumberController,
                focusNode: _cardNumberFocusNode,
                enabled: !_isSubmitting,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                textDirection: TextDirection.ltr,
                inputFormatters: const <TextInputFormatter>[
                  _CardNumberInputFormatter(),
                ],
                onChanged: (_) => _clearPaymentErrorIfResolved(),
                style: AppTheme.monoStyle(
                  color: primaryText,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
                decoration: fieldDecoration(
                  label: l10n.t('cardNumberLabel'),
                  hint: l10n.t('cardNumberPlaceholder'),
                  prefixIcon: Icon(
                    Icons.credit_card_outlined,
                    color: secondaryText,
                    size: 20,
                  ),
                ),
                validator: (value) {
                  if (_digitsOnly(value ?? '').isEmpty) {
                    return l10n.t('cardNumberRequired');
                  }
                  return null;
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          // 3. Expiry (MM/YY) & 4. CVV side-by-side cleanly
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 11,
                child: Container(
                  key: _cardExpiryFieldKey,
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextFormField(
                      key: const Key('card_expiry_field'),
                      controller: _cardExpiryController,
                      focusNode: _cardExpiryFocusNode,
                      enabled: !_isSubmitting,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.next,
                      textDirection: TextDirection.ltr,
                      inputFormatters: const <TextInputFormatter>[
                        _CardExpiryInputFormatter(),
                      ],
                      onChanged: (_) => _clearPaymentErrorIfResolved(),
                      style: AppTheme.monoStyle(
                        color: primaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: fieldDecoration(
                        label: l10n.t('cardExpiryLabel'),
                        hint: l10n.t('cardExpiryPlaceholder'),
                      ),
                      validator: (value) {
                        if (_digitsOnly(value ?? '').isEmpty) {
                          return l10n.t('cardExpiryRequired');
                        }
                        return null;
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 9,
                child: Container(
                  key: _cardCvvFieldKey,
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextFormField(
                      key: const Key('card_cvv_field'),
                      controller: _cardCvvController,
                      focusNode: _cardCvvFocusNode,
                      enabled: !_isSubmitting,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      textDirection: TextDirection.ltr,
                      obscureText: _obscureCvv,
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(4),
                      ],
                      onChanged: (_) => _clearPaymentErrorIfResolved(),
                      style: AppTheme.monoStyle(
                        color: primaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: fieldDecoration(
                        label: l10n.t('cardCvvLabel'),
                        hint: l10n.t('cardCvvPlaceholder'),
                        suffixIcon: IconButton(
                          key: const Key('toggle_cvv_visibility_button'),
                          tooltip: _obscureCvv
                              ? l10n.t('showCvv')
                              : l10n.t('hideCvv'),
                          icon: Icon(
                            _obscureCvv
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 18,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          onPressed: _isSubmitting
                              ? null
                              : () {
                                  setState(() {
                                    _obscureCvv = !_obscureCvv;
                                  });
                                },
                        ),
                      ),
                      validator: (value) {
                        if (_digitsOnly(value ?? '').isEmpty) {
                          return l10n.t('cardCvvRequired');
                        }
                        return null;
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_showPaymentValidationError) ...[
            const SizedBox(height: 10),
            Container(
              key: const Key('payment_validation_banner'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.occupiedBackground,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.occupiedBorder),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 16,
                    color: AppTheme.occupiedColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.t('paymentMissingSummary'),
                      style: const TextStyle(
                        color: AppTheme.occupiedColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Digits-only formatter that groups card digits in chunks of 4 (max 16 digits).
class _CardNumberInputFormatter extends TextInputFormatter {
  const _CardNumberInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    final clamped = digits.length > 16 ? digits.substring(0, 16) : digits;
    final buffer = StringBuffer();
    for (var i = 0; i < clamped.length; i++) {
      if (i > 0 && i % 4 == 0) {
        buffer.write(' ');
      }
      buffer.write(clamped[i]);
    }
    final formatted = buffer.toString();

    final rawCursor = newValue.selection.end.clamp(0, newValue.text.length);
    final digitsBeforeCursor = newValue.text
        .substring(0, rawCursor)
        .replaceAll(RegExp(r'[^0-9]'), '')
        .length
        .clamp(0, clamped.length);
    final spacesBeforeCursor =
        digitsBeforeCursor > 0 ? (digitsBeforeCursor - 1) ~/ 4 : 0;
    final nextOffset =
        (digitsBeforeCursor + spacesBeforeCursor).clamp(0, formatted.length);

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: nextOffset),
    );
  }
}

/// Digits-only formatter that inserts `/` after 2 digits (`MM/YY`, max 4 digits).
class _CardExpiryInputFormatter extends TextInputFormatter {
  const _CardExpiryInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    final clamped = digits.length > 4 ? digits.substring(0, 4) : digits;
    final formatted = clamped.length > 2
        ? '${clamped.substring(0, 2)}/${clamped.substring(2)}'
        : clamped;

    final rawCursor = newValue.selection.end.clamp(0, newValue.text.length);
    final digitsBeforeCursor = newValue.text
        .substring(0, rawCursor)
        .replaceAll(RegExp(r'[^0-9]'), '')
        .length
        .clamp(0, clamped.length);
    final slashOffset = digitsBeforeCursor > 2 ? 1 : 0;
    final nextOffset =
        (digitsBeforeCursor + slashOffset).clamp(0, formatted.length);

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: nextOffset),
    );
  }
}
