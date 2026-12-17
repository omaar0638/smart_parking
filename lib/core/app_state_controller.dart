import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/booking_model.dart';
import '../models/parking_slot_model.dart';
import '../models/user_model.dart';
import 'local_kv_store.dart';

/// Frontend-only saved vehicle model for driver booking convenience.
class SavedVehicle {
  /// Unique local identifier for this vehicle entry.
  final String id;

  /// Normalized uppercase vehicle license plate number.
  final String plateNumber;

  /// Friendly vehicle description (for example, `Primary Sedan`).
  final String label;

  /// Whether this vehicle is currently selected as the default booking plate.
  final bool isDefault;

  /// Creates a [SavedVehicle].
  const SavedVehicle({
    required this.id,
    required this.plateNumber,
    required this.label,
    this.isDefault = false,
  });

  /// Returns a copy of this [SavedVehicle] with updated fields.
  SavedVehicle copyWith({
    String? id,
    String? plateNumber,
    String? label,
    bool? isDefault,
  }) {
    return SavedVehicle(
      id: id ?? this.id,
      plateNumber: plateNumber ?? this.plateNumber,
      label: label ?? this.label,
      isDefault: isDefault ?? this.isDefault,
    );
  }

  /// Serializes this vehicle entry into a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'plateNumber': plateNumber,
      'label': label,
      'isDefault': isDefault,
    };
  }

  /// Restores a [SavedVehicle] from a serialized JSON map.
  factory SavedVehicle.fromJson(Map<String, dynamic> json) {
    return SavedVehicle(
      id: json['id']?.toString() ?? '',
      plateNumber: (json['plateNumber']?.toString() ?? '').toUpperCase(),
      label: json['label']?.toString() ?? 'Vehicle',
      isDefault: json['isDefault'] == true,
    );
  }
}

/// Supported frontend payment instrument categories.
enum PaymentMethodKind {
  card,
  wallet,
}

/// Frontend-only payment method representation shown in Account & Settings.
class SavedPaymentMethod {
  /// Unique local identifier for this payment method.
  final String id;

  /// Whether this entry represents a card or digital wallet.
  final PaymentMethodKind kind;

  /// Brand or wallet title (for example, `Visa` or `SmartPark Wallet`).
  final String brand;

  /// Masked display label (for example, `•••• 4242` or `Wallet • $48.50`).
  final String maskedLabel;

  /// Expiry date (`MM/YY`) or wallet capability label.
  final String expiry;

  /// Whether this method is currently selected as default.
  final bool isDefault;

  /// Creates a [SavedPaymentMethod].
  const SavedPaymentMethod({
    required this.id,
    required this.kind,
    required this.brand,
    required this.maskedLabel,
    required this.expiry,
    this.isDefault = false,
  });

  /// Display label combining [brand] and [maskedLabel] without duplicating "Wallet".
  String get displayName {
    if (kind == PaymentMethodKind.wallet) {
      final cleaned = maskedLabel
          .replaceFirst(
            RegExp(r'^Wallet\s*(?:•|-|:)?\s*', caseSensitive: false),
            '',
          )
          .trim();
      if (cleaned.isEmpty) {
        return brand;
      }
      return '$brand • $cleaned';
    }
    return '$brand $maskedLabel';
  }

  /// Returns a copy of this [SavedPaymentMethod] with updated fields.
  SavedPaymentMethod copyWith({
    String? id,
    PaymentMethodKind? kind,
    String? brand,
    String? maskedLabel,
    String? expiry,
    bool? isDefault,
  }) {
    return SavedPaymentMethod(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      brand: brand ?? this.brand,
      maskedLabel: maskedLabel ?? this.maskedLabel,
      expiry: expiry ?? this.expiry,
      isDefault: isDefault ?? this.isDefault,
    );
  }

  /// Serializes this payment method into a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'kind': kind.name,
      'brand': brand,
      'maskedLabel': maskedLabel,
      'expiry': expiry,
      'isDefault': isDefault,
    };
  }

  /// Restores a [SavedPaymentMethod] from a serialized JSON map.
  factory SavedPaymentMethod.fromJson(Map<String, dynamic> json) {
    final kindRaw = json['kind']?.toString();
    final parsedKind = kindRaw == PaymentMethodKind.wallet.name
        ? PaymentMethodKind.wallet
        : PaymentMethodKind.card;
    return SavedPaymentMethod(
      id: json['id']?.toString() ?? '',
      kind: parsedKind,
      brand: json['brand']?.toString() ?? 'Card',
      maskedLabel: json['maskedLabel']?.toString() ?? '•••• 0000',
      expiry: json['expiry']?.toString() ?? '01/29',
      isDefault: json['isDefault'] == true,
    );
  }
}

/// Frontend booking entry connecting [BookingModel] with display metadata for `My Bookings`.
class LocalBookingRecord {
  /// Core reservation model from [BookingModel].
  final BookingModel booking;

  /// Human-readable facility name.
  final String facilityName;

  /// Reserved bay category (`standard`, `evCharging`, `disabled`).
  final SlotType slotType;

  /// Vehicle plate associated with the reservation.
  final String plateNumber;

  /// Duration in hours selected during checkout.
  final int durationHours;

  /// Optional driver instructions submitted with the booking.
  final String? notes;

  /// Display summary of the payment method used.
  final String paymentMethodLabel;

  /// Whether this record was also committed to Cloud Firestore.
  final bool persistedInFirestore;

  /// Creates a [LocalBookingRecord].
  const LocalBookingRecord({
    required this.booking,
    required this.facilityName,
    required this.slotType,
    required this.plateNumber,
    required this.durationHours,
    this.notes,
    this.paymentMethodLabel = 'Visa •••• 4242',
    this.persistedInFirestore = false,
  });

  /// Returns a copy of this [LocalBookingRecord] with updated fields.
  LocalBookingRecord copyWith({
    BookingModel? booking,
    String? facilityName,
    SlotType? slotType,
    String? plateNumber,
    int? durationHours,
    String? notes,
    String? paymentMethodLabel,
    bool? persistedInFirestore,
  }) {
    return LocalBookingRecord(
      booking: booking ?? this.booking,
      facilityName: facilityName ?? this.facilityName,
      slotType: slotType ?? this.slotType,
      plateNumber: plateNumber ?? this.plateNumber,
      durationHours: durationHours ?? this.durationHours,
      notes: notes ?? this.notes,
      paymentMethodLabel: paymentMethodLabel ?? this.paymentMethodLabel,
      persistedInFirestore: persistedInFirestore ?? this.persistedInFirestore,
    );
  }
}

/// Manages frontend-only UI state including app-wide [ThemeMode], profile,
/// saved vehicles, payment methods, notification/language preferences, and
/// local reservation tracking without modifying backend services or models.
class AppStateController extends ChangeNotifier {
  static const String _themeModeKey = 'spms_theme_mode';
  static const String _profileKey = 'spms_profile';
  static const String _vehiclesKey = 'spms_vehicles';
  static const String _paymentsKey = 'spms_payment_methods';
  static const String _prefsKey = 'spms_preferences';

  /// Whether changes are persisted using local browser/in-memory storage.
  final bool persistToStorage;

  ThemeMode _themeMode = ThemeMode.system;

  String _fullName = 'Preview Driver';
  String _email = 'driver.preview@smartparking.app';
  String _phone = '+90 555 014 2026';
  bool _hasCustomProfile = false;
  String? _lastSyncedUid;

  List<SavedVehicle> _vehicles = <SavedVehicle>[
    const SavedVehicle(
      id: 'veh_primary',
      plateNumber: '34SPM101',
      label: 'Primary Sedan',
      isDefault: true,
    ),
    const SavedVehicle(
      id: 'veh_ev',
      plateNumber: '06ANK240',
      label: 'City EV Hatchback',
      isDefault: false,
    ),
  ];

  List<SavedPaymentMethod> _paymentMethods = <SavedPaymentMethod>[
    const SavedPaymentMethod(
      id: 'pm_visa_4242',
      kind: PaymentMethodKind.card,
      brand: 'Visa',
      maskedLabel: '•••• 4242',
      expiry: '09/28',
      isDefault: true,
    ),
    const SavedPaymentMethod(
      id: 'pm_mc_8819',
      kind: PaymentMethodKind.card,
      brand: 'Mastercard',
      maskedLabel: '•••• 8819',
      expiry: '11/27',
      isDefault: false,
    ),
    const SavedPaymentMethod(
      id: 'pm_wallet',
      kind: PaymentMethodKind.wallet,
      brand: 'SmartPark Wallet',
      maskedLabel: 'Balance \$48.50',
      expiry: 'Instant Pay',
      isDefault: false,
    ),
  ];

  bool _bookingRemindersEnabled = true;
  bool _gracePeriodAlertsEnabled = true;
  bool _evChargingUpdatesEnabled = false;
  String _selectedLanguage = 'English';

  final List<LocalBookingRecord> _bookings = <LocalBookingRecord>[];
  final Map<String, Map<String, SlotStatus>> _previewSlotOverrides =
      <String, Map<String, SlotStatus>>{};

  /// Creates an [AppStateController] initialized with optional persisted state.
  AppStateController({this.persistToStorage = false}) {
    _seedInitialBookings();
    if (persistToStorage) {
      _hydrateFromStorage();
    }
  }

  void _seedInitialBookings() {
    final now = DateTime.now().toUtc();
    final pastStart = now.subtract(const Duration(days: 1, hours: 3));
    final pastEnd = pastStart.add(const Duration(hours: 2));
    _bookings.add(
      LocalBookingRecord(
        booking: BookingModel(
          bookingId: 'BK-HIST-104',
          userId: 'preview_driver_01',
          lotId: 'lot_01',
          slotId: 'B04',
          startTime: pastStart,
          endTime: pastEnd,
          totalPrice: 9.00,
          paymentStatus: PaymentStatus.paid,
          bookingStatus: BookingStatus.completed,
          qrCode: 'SPMS|BK-HIST-104|lot_01|B04|${pastStart.millisecondsSinceEpoch}',
          createdAt: pastStart,
        ),
        facilityName: 'Central Plaza Smart Garage',
        slotType: SlotType.evCharging,
        plateNumber: '06ANK240',
        durationHours: 2,
        paymentMethodLabel: 'Visa •••• 4242',
      ),
    );
  }

  void _hydrateFromStorage() {
    final savedTheme = readLocalValue(_themeModeKey);
    if (savedTheme == ThemeMode.light.name) {
      _themeMode = ThemeMode.light;
    } else if (savedTheme == ThemeMode.dark.name) {
      _themeMode = ThemeMode.dark;
    } else if (savedTheme == ThemeMode.system.name) {
      _themeMode = ThemeMode.system;
    }

    final savedProfile = readLocalValue(_profileKey);
    if (savedProfile != null && savedProfile.isNotEmpty) {
      try {
        final decoded = jsonDecode(savedProfile);
        if (decoded is Map<String, dynamic>) {
          final name = decoded['fullName']?.toString().trim() ?? '';
          final phone = decoded['phone']?.toString().trim() ?? '';
          final email = decoded['email']?.toString().trim() ?? '';
          if (name.isNotEmpty) _fullName = name;
          if (phone.isNotEmpty) _phone = phone;
          if (email.isNotEmpty) _email = email;
          _hasCustomProfile = decoded['hasCustomProfile'] == true;
        }
      } catch (_) {}
    }

    final savedVehicles = readLocalValue(_vehiclesKey);
    if (savedVehicles != null && savedVehicles.isNotEmpty) {
      try {
        final decoded = jsonDecode(savedVehicles);
        if (decoded is List) {
          final parsed = decoded
              .whereType<Map<String, dynamic>>()
              .map(SavedVehicle.fromJson)
              .where((v) => v.id.isNotEmpty && v.plateNumber.isNotEmpty)
              .toList();
          if (parsed.isNotEmpty) {
            _vehicles = parsed;
            _ensureSingleDefaultVehicle();
          }
        }
      } catch (_) {}
    }

    final savedPayments = readLocalValue(_paymentsKey);
    if (savedPayments != null && savedPayments.isNotEmpty) {
      try {
        final decoded = jsonDecode(savedPayments);
        if (decoded is List) {
          final parsed = decoded
              .whereType<Map<String, dynamic>>()
              .map(SavedPaymentMethod.fromJson)
              .where((p) => p.id.isNotEmpty)
              .toList();
          if (parsed.isNotEmpty) {
            _paymentMethods = parsed;
            _ensureSingleDefaultPayment();
          }
        }
      } catch (_) {}
    }

    final savedPrefs = readLocalValue(_prefsKey);
    if (savedPrefs != null && savedPrefs.isNotEmpty) {
      try {
        final decoded = jsonDecode(savedPrefs);
        if (decoded is Map<String, dynamic>) {
          if (decoded['bookingReminders'] is bool) {
            _bookingRemindersEnabled = decoded['bookingReminders'] as bool;
          }
          if (decoded['graceAlerts'] is bool) {
            _gracePeriodAlertsEnabled = decoded['graceAlerts'] as bool;
          }
          if (decoded['evUpdates'] is bool) {
            _evChargingUpdatesEnabled = decoded['evUpdates'] as bool;
          }
          final lang = decoded['language']?.toString();
          if (lang == 'English' || lang == 'العربية') {
            _selectedLanguage = lang!;
          }
        }
      } catch (_) {}
    }
  }

  void _persistString(String key, String value) {
    if (!persistToStorage) {
      return;
    }
    writeLocalValue(key, value);
  }

  void _persistProfile() {
    _persistString(
      _profileKey,
      jsonEncode(<String, dynamic>{
        'fullName': _fullName,
        'email': _email,
        'phone': _phone,
        'hasCustomProfile': _hasCustomProfile,
      }),
    );
  }

  void _persistVehicles() {
    _persistString(
      _vehiclesKey,
      jsonEncode(_vehicles.map((v) => v.toJson()).toList()),
    );
  }

  void _persistPayments() {
    _persistString(
      _paymentsKey,
      jsonEncode(_paymentMethods.map((p) => p.toJson()).toList()),
    );
  }

  void _persistPrefs() {
    _persistString(
      _prefsKey,
      jsonEncode(<String, dynamic>{
        'bookingReminders': _bookingRemindersEnabled,
        'graceAlerts': _gracePeriodAlertsEnabled,
        'evUpdates': _evChargingUpdatesEnabled,
        'language': _selectedLanguage,
      }),
    );
  }

  // ---------------------------------------------------------------------------
  // Theme Mode
  // ---------------------------------------------------------------------------

  /// Active app-wide [ThemeMode] (`light`, `dark`, or `system`).
  ThemeMode get themeMode => _themeMode;

  /// Updates [themeMode] immediately across the app and persists locally.
  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) {
      return;
    }
    _themeMode = mode;
    _persistString(_themeModeKey, mode.name);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // User Profile
  // ---------------------------------------------------------------------------

  String get fullName => _fullName;
  String get email => _email;
  String get phone => _phone;

  /// Syncs initial frontend display state from an authenticated or demo [UserModel].
  void syncFromUser(UserModel? user) {
    if (user == null || _lastSyncedUid == user.uid) {
      return;
    }
    _lastSyncedUid = user.uid;
    if (_hasCustomProfile) {
      return;
    }
    if (user.fullName.trim().isNotEmpty) {
      _fullName = user.fullName.trim();
    }
    if (user.email.trim().isNotEmpty) {
      _email = user.email.trim();
    }
    if (user.phone.trim().isNotEmpty) {
      _phone = user.phone.trim();
    }
    final normalizedPlate = user.plateNumber.trim().toUpperCase();
    if (normalizedPlate.isNotEmpty &&
        !_vehicles.any((v) => v.plateNumber == normalizedPlate)) {
      _vehicles = <SavedVehicle>[
        SavedVehicle(
          id: 'veh_account_${normalizedPlate.toLowerCase()}',
          plateNumber: normalizedPlate,
          label: 'Account Vehicle',
          isDefault: true,
        ),
        ..._vehicles.map((v) => v.copyWith(isDefault: false)),
      ];
    }
  }

  /// Updates the user's profile fields and optionally sets their default vehicle plate.
  void updateProfile({
    required String fullName,
    required String phone,
    String? defaultPlateNumber,
  }) {
    final trimmedName = fullName.trim();
    final trimmedPhone = phone.trim();
    if (trimmedName.isNotEmpty) {
      _fullName = trimmedName;
    }
    if (trimmedPhone.isNotEmpty) {
      _phone = trimmedPhone;
    }
    _hasCustomProfile = true;

    final normalizedPlate = defaultPlateNumber?.trim().toUpperCase() ?? '';
    if (normalizedPlate.isNotEmpty) {
      final existingIndex =
          _vehicles.indexWhere((v) => v.plateNumber == normalizedPlate);
      if (existingIndex >= 0) {
        final targetId = _vehicles[existingIndex].id;
        _vehicles = _vehicles
            .map((v) => v.copyWith(isDefault: v.id == targetId))
            .toList();
      } else {
        _vehicles = <SavedVehicle>[
          SavedVehicle(
            id: 'veh_${DateTime.now().microsecondsSinceEpoch}',
            plateNumber: normalizedPlate,
            label: 'Primary Vehicle',
            isDefault: true,
          ),
          ..._vehicles.map((v) => v.copyWith(isDefault: false)),
        ];
      }
      _persistVehicles();
    }

    _persistProfile();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // My Vehicles
  // ---------------------------------------------------------------------------

  List<SavedVehicle> get vehicles => List<SavedVehicle>.unmodifiable(_vehicles);

  SavedVehicle? get defaultVehicle {
    for (final vehicle in _vehicles) {
      if (vehicle.isDefault) {
        return vehicle;
      }
    }
    return _vehicles.isEmpty ? null : _vehicles.first;
  }

  String get defaultPlateNumber => defaultVehicle?.plateNumber ?? '34SPM101';

  void _ensureSingleDefaultVehicle() {
    if (_vehicles.isEmpty) {
      return;
    }
    final hasDefault = _vehicles.any((v) => v.isDefault);
    if (!hasDefault) {
      _vehicles[0] = _vehicles[0].copyWith(isDefault: true);
    }
  }

  /// Adds a vehicle to the user's saved list.
  void addVehicle({
    required String plateNumber,
    required String label,
    bool setAsDefault = false,
  }) {
    final normalizedPlate = plateNumber.trim().toUpperCase();
    final cleanLabel =
        label.trim().isEmpty ? 'Saved Vehicle' : label.trim();
    if (normalizedPlate.isEmpty) {
      return;
    }

    final shouldBeDefault = setAsDefault || _vehicles.isEmpty;
    final updated = shouldBeDefault
        ? _vehicles.map((v) => v.copyWith(isDefault: false)).toList()
        : List<SavedVehicle>.from(_vehicles);

    updated.add(
      SavedVehicle(
        id: 'veh_${DateTime.now().microsecondsSinceEpoch}',
        plateNumber: normalizedPlate,
        label: cleanLabel,
        isDefault: shouldBeDefault,
      ),
    );

    _vehicles = updated;
    _ensureSingleDefaultVehicle();
    _persistVehicles();
    notifyListeners();
  }

  /// Edits an existing saved vehicle's plate number or label.
  void updateVehicle({
    required String id,
    required String plateNumber,
    required String label,
  }) {
    final normalizedPlate = plateNumber.trim().toUpperCase();
    final cleanLabel =
        label.trim().isEmpty ? 'Saved Vehicle' : label.trim();
    if (normalizedPlate.isEmpty) {
      return;
    }

    _vehicles = _vehicles.map((vehicle) {
      if (vehicle.id == id) {
        return vehicle.copyWith(
          plateNumber: normalizedPlate,
          label: cleanLabel,
        );
      }
      return vehicle;
    }).toList();
    _persistVehicles();
    notifyListeners();
  }

  /// Deletes a saved vehicle and reassigns default status if needed.
  void deleteVehicle(String id) {
    _vehicles = _vehicles.where((vehicle) => vehicle.id != id).toList();
    _ensureSingleDefaultVehicle();
    _persistVehicles();
    notifyListeners();
  }

  /// Marks the vehicle matching [id] as the active default plate.
  void setDefaultVehicle(String id) {
    _vehicles = _vehicles
        .map((vehicle) => vehicle.copyWith(isDefault: vehicle.id == id))
        .toList();
    _ensureSingleDefaultVehicle();
    _persistVehicles();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Payment Methods
  // ---------------------------------------------------------------------------

  List<SavedPaymentMethod> get paymentMethods =>
      List<SavedPaymentMethod>.unmodifiable(_paymentMethods);

  SavedPaymentMethod get defaultPaymentMethod {
    for (final method in _paymentMethods) {
      if (method.isDefault) {
        return method;
      }
    }
    return _paymentMethods.first;
  }

  void _ensureSingleDefaultPayment() {
    if (_paymentMethods.isEmpty) {
      return;
    }
    final hasDefault = _paymentMethods.any((p) => p.isDefault);
    if (!hasDefault) {
      _paymentMethods[0] = _paymentMethods[0].copyWith(isDefault: true);
    }
  }

  /// Adds a mock payment card from the frontend dialog.
  void addMockCard({
    required String brand,
    required String cardNumberOrLast4,
    required String expiry,
    bool setAsDefault = true,
  }) {
    final digits = cardNumberOrLast4.replaceAll(RegExp(r'\D'), '');
    final last4 = digits.length >= 4
        ? digits.substring(digits.length - 4)
        : digits.padLeft(4, '0');
    final cleanBrand = brand.trim().isEmpty ? 'Visa' : brand.trim();
    final cleanExpiry = expiry.trim().isEmpty ? '12/29' : expiry.trim();

    final baseList = setAsDefault
        ? _paymentMethods.map((p) => p.copyWith(isDefault: false)).toList()
        : List<SavedPaymentMethod>.from(_paymentMethods);

    baseList.add(
      SavedPaymentMethod(
        id: 'pm_${DateTime.now().microsecondsSinceEpoch}',
        kind: PaymentMethodKind.card,
        brand: cleanBrand,
        maskedLabel: '•••• $last4',
        expiry: cleanExpiry,
        isDefault: setAsDefault,
      ),
    );

    _paymentMethods = baseList;
    _ensureSingleDefaultPayment();
    _persistPayments();
    notifyListeners();
  }

  /// Removes a saved payment method while preserving at least one method.
  void removePaymentMethod(String id) {
    if (_paymentMethods.length <= 1) {
      return;
    }
    _paymentMethods =
        _paymentMethods.where((method) => method.id != id).toList();
    _ensureSingleDefaultPayment();
    _persistPayments();
    notifyListeners();
  }

  /// Sets [id] as the active default payment method.
  void setDefaultPaymentMethod(String id) {
    _paymentMethods = _paymentMethods
        .map((method) => method.copyWith(isDefault: method.id == id))
        .toList();
    _ensureSingleDefaultPayment();
    _persistPayments();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Preferences & Language
  // ---------------------------------------------------------------------------

  bool get bookingRemindersEnabled => _bookingRemindersEnabled;
  bool get gracePeriodAlertsEnabled => _gracePeriodAlertsEnabled;
  bool get evChargingUpdatesEnabled => _evChargingUpdatesEnabled;
  String get selectedLanguage => _selectedLanguage;

  /// Active ISO language code (`ar` when Arabic is selected, `en` otherwise).
  String get languageCode => _selectedLanguage == 'العربية' ? 'ar' : 'en';

  /// Whether Arabic (`ar`) is currently active.
  bool get isArabic => languageCode == 'ar';

  /// Active [Locale] bound to [MaterialApp.locale].
  Locale get locale => Locale(languageCode);

  /// Active [TextDirection] (`rtl` for Arabic, `ltr` for English).
  TextDirection get textDirection =>
      isArabic ? TextDirection.rtl : TextDirection.ltr;

  void setBookingRemindersEnabled(bool value) {
    _bookingRemindersEnabled = value;
    _persistPrefs();
    notifyListeners();
  }

  void setGracePeriodAlertsEnabled(bool value) {
    _gracePeriodAlertsEnabled = value;
    _persistPrefs();
    notifyListeners();
  }

  void setEvChargingUpdatesEnabled(bool value) {
    _evChargingUpdatesEnabled = value;
    _persistPrefs();
    notifyListeners();
  }

  void setSelectedLanguage(String language) {
    if (_selectedLanguage == language) {
      return;
    }
    _selectedLanguage = language;
    _persistPrefs();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Local Bookings & Offline Preview Slot State
  // ---------------------------------------------------------------------------

  List<LocalBookingRecord> get allBookings =>
      List<LocalBookingRecord>.unmodifiable(_bookings);

  List<LocalBookingRecord> get activeBookings => _bookings
      .where((r) => r.booking.bookingStatus == BookingStatus.active)
      .toList();

  List<LocalBookingRecord> get pastBookings => _bookings
      .where((r) => r.booking.bookingStatus != BookingStatus.active)
      .toList();

  /// Returns preview slot status overrides recorded for [lotId] when RTDB is offline.
  Map<String, SlotStatus> previewSlotOverridesForLot(String lotId) {
    return Map<String, SlotStatus>.unmodifiable(
      _previewSlotOverrides[lotId] ?? const <String, SlotStatus>{},
    );
  }

  /// Updates an offline preview slot status override for [lotId] / [slotId].
  void setPreviewSlotOverride({
    required String lotId,
    required String slotId,
    required SlotStatus status,
  }) {
    final lotMap = _previewSlotOverrides.putIfAbsent(
      lotId,
      () => <String, SlotStatus>{},
    );
    lotMap[slotId] = status;
    notifyListeners();
  }

  /// Adds or updates a confirmed reservation in `My Bookings`.
  void addBookingRecord(LocalBookingRecord record) {
    _bookings.removeWhere(
      (existing) => existing.booking.bookingId == record.booking.bookingId,
    );
    _bookings.insert(0, record);

    final lotId = record.booking.lotId;
    final slotId = record.booking.slotId;
    _previewSlotOverrides.putIfAbsent(lotId, () => <String, SlotStatus>{})[slotId] =
        SlotStatus.reserved;
    notifyListeners();
  }

  /// Updates an existing reservation in `My Bookings` (e.g. after [BookingService.modifyBooking])
  /// and synchronizes offline preview slot overrides when the bay changes.
  void updateBookingRecord(
    BookingModel updatedBooking, {
    String? previousSlotId,
    SlotType? updatedSlotType,
  }) {
    final index = _bookings.indexWhere(
      (r) => r.booking.bookingId == updatedBooking.bookingId,
    );
    final lotId = updatedBooking.lotId;
    final resolvedPrevSlot =
        previousSlotId ?? (index >= 0 ? _bookings[index].booking.slotId : null);

    if (index >= 0) {
      final current = _bookings[index];
      final durationMinutes = updatedBooking.endTime
          .toUtc()
          .difference(updatedBooking.startTime.toUtc())
          .inMinutes;
      final newHours = (durationMinutes / 60.0).round().clamp(1, 24);
      _bookings[index] = current.copyWith(
        booking: updatedBooking,
        durationHours: newHours,
        slotType: updatedSlotType ?? current.slotType,
      );
    }

    if (resolvedPrevSlot != null &&
        resolvedPrevSlot != updatedBooking.slotId) {
      final lotMap = _previewSlotOverrides.putIfAbsent(
        lotId,
        () => <String, SlotStatus>{},
      );
      lotMap[resolvedPrevSlot] = SlotStatus.available;
      lotMap[updatedBooking.slotId] = SlotStatus.reserved;
    }

    notifyListeners();
  }

  /// Marks a reservation cancelled in `My Bookings` and releases preview slot override.
  void markBookingCancelled(String bookingId) {
    for (var i = 0; i < _bookings.length; i++) {
      final current = _bookings[i];
      if (current.booking.bookingId == bookingId) {
        final updatedBooking = current.booking.copyWith(
          bookingStatus: BookingStatus.cancelled,
          paymentStatus: current.booking.paymentStatus == PaymentStatus.paid
              ? PaymentStatus.refunded
              : current.booking.paymentStatus,
        );
        _bookings[i] = current.copyWith(booking: updatedBooking);
        final lotMap = _previewSlotOverrides.putIfAbsent(
          current.booking.lotId,
          () => <String, SlotStatus>{},
        );
        lotMap[current.booking.slotId] = SlotStatus.available;
        notifyListeners();
        return;
      }
    }
  }

  /// Marks a reservation completed in `My Bookings` and releases preview slot override.
  void markBookingCompleted(String bookingId) {
    for (var i = 0; i < _bookings.length; i++) {
      final current = _bookings[i];
      if (current.booking.bookingId == bookingId) {
        final updatedBooking = current.booking.copyWith(
          bookingStatus: BookingStatus.completed,
          paymentStatus: PaymentStatus.paid,
        );
        _bookings[i] = current.copyWith(booking: updatedBooking);
        final lotMap = _previewSlotOverrides.putIfAbsent(
          current.booking.lotId,
          () => <String, SlotStatus>{},
        );
        lotMap[current.booking.slotId] = SlotStatus.available;
        notifyListeners();
        return;
      }
    }
  }

  /// Force-releases a booking from the Manager Dashboard and resets its bay to vacant.
  void markBookingForceReleased({
    required String bookingId,
    required String lotId,
    required String slotId,
  }) {
    for (var i = 0; i < _bookings.length; i++) {
      final current = _bookings[i];
      if (current.booking.bookingId == bookingId) {
        final updatedBooking = current.booking.copyWith(
          bookingStatus: BookingStatus.completed,
          paymentStatus: PaymentStatus.paid,
        );
        _bookings[i] = current.copyWith(booking: updatedBooking);
        break;
      }
    }
    final lotMap = _previewSlotOverrides.putIfAbsent(
      lotId,
      () => <String, SlotStatus>{},
    );
    lotMap[slotId] = SlotStatus.available;
    notifyListeners();
  }
}

/// Exposes [AppStateController] across the widget tree, including nested navigators.
class AppStateScope extends InheritedNotifier<AppStateController> {
  /// Creates an [AppStateScope].
  const AppStateScope({
    super.key,
    required AppStateController controller,
    required super.child,
  }) : super(notifier: controller);

  /// Obtains the nearest [AppStateController], throwing if absent.
  static AppStateController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppStateScope>();
    assert(scope != null, 'No AppStateScope found in context.');
    return scope!.notifier!;
  }

  /// Obtains the nearest [AppStateController] when available, or `null`.
  static AppStateController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<AppStateScope>()
        ?.notifier;
  }
}
