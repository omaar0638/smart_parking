import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  /// Masked display label (for example, `•••• 4242` or `Wallet • ₺100.00`).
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
  ///
  /// Omits `expiry` so card expiration dates are never persisted locally.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'kind': kind.name,
      'brand': brand,
      'maskedLabel': maskedLabel,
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
      expiry: (json['expiry']?.toString() ?? '').trim(),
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
    this.paymentMethodLabel = '',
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
  static const String _prefsKey = 'spms_preferences';

  /// SharedPreferences key persisting the active ISO language code (`en`, `ar`, `tr`).
  static const String languageCodePrefsKey = 'parq_language_code';

  /// SharedPreferences prefix for per-UID persisted profile, vehicles, and
  /// masked payment card display metadata (`parq_user_data_<uid>`).
  static const String userDataPrefsKeyPrefix = 'parq_user_data_';

  /// Supported ISO language codes in canonical order.
  static const List<String> supportedLanguageCodes = <String>[
    'en',
    'ar',
    'tr',
  ];

  /// Normalizes a locale code or native display name into `en`, `ar`, or `tr`,
  /// returning `null` if the value is empty or unsupported.
  static String? tryParseSupportedLanguageCode(String? raw) {
    final cleaned = raw?.trim().toLowerCase() ?? '';
    if (cleaned.isEmpty) {
      return null;
    }
    if (cleaned == 'tr' ||
        cleaned.startsWith('tr_') ||
        cleaned.startsWith('tr-') ||
        cleaned == 'türkçe' ||
        cleaned == 'turkce' ||
        cleaned == 'turkish') {
      return 'tr';
    }
    if (cleaned == 'ar' ||
        cleaned.startsWith('ar_') ||
        cleaned.startsWith('ar-') ||
        cleaned == 'العربية' ||
        cleaned == 'arabic') {
      return 'ar';
    }
    if (cleaned == 'en' ||
        cleaned.startsWith('en_') ||
        cleaned.startsWith('en-') ||
        cleaned == 'english') {
      return 'en';
    }
    return null;
  }

  /// Normalizes a locale code or display name into `en`, `ar`, or `tr`,
  /// falling back to `'en'`.
  static String normalizeLanguageCode(String? raw) =>
      tryParseSupportedLanguageCode(raw) ?? 'en';

  /// Returns the native display label for a supported ISO language code.
  static String displayNameForCode(String code) {
    switch (normalizeLanguageCode(code)) {
      case 'tr':
        return 'Türkçe';
      case 'ar':
        return 'العربية';
      default:
        return 'English';
    }
  }

  /// Resolves the startup language code: saved explicit preference (`tr`, `ar`, `en`)
  /// first, then device locale when saved is `null` or `'auto'`, defaulting to `'en'`.
  static String resolveInitialLanguageCode({
    String? savedCode,
    Locale? deviceLocale,
  }) {
    final cleanedSaved = savedCode?.trim().toLowerCase() ?? '';
    if (cleanedSaved != 'auto') {
      final saved = tryParseSupportedLanguageCode(savedCode);
      if (saved != null) {
        return saved;
      }
    }
    final fromDevice = tryParseSupportedLanguageCode(deviceLocale?.languageCode);
    return fromDevice ?? 'en';
  }

  /// Normalizes a stored preference (`'auto'`, `'tr'`, `'en'`, `'ar'`).
  static String normalizeLanguagePreference(String? raw) {
    final cleaned = raw?.trim().toLowerCase() ?? '';
    if (cleaned.isEmpty || cleaned == 'auto') {
      return 'auto';
    }
    return tryParseSupportedLanguageCode(cleaned) ?? 'auto';
  }

  /// Whether changes are persisted using local browser/in-memory storage.
  final bool persistToStorage;

  ThemeMode _themeMode = ThemeMode.system;

  String? _activeUid;
  String _fullName = '';
  String _email = '';
  String _phone = '';
  String? _photoUrl;
  Uint8List? _avatarBytes;
  bool _isGuest = false;
  bool _hasCustomProfile = false;
  int _userLoadToken = 0;

  List<SavedVehicle> _vehicles = <SavedVehicle>[];
  List<SavedPaymentMethod> _paymentMethods = <SavedPaymentMethod>[];

  bool _bookingRemindersEnabled = true;
  bool _gracePeriodAlertsEnabled = true;
  bool _evChargingUpdatesEnabled = false;
  String _languagePreference = 'auto';
  String _deviceLanguageCode = 'en';
  String _selectedLanguage = 'English';
  bool _userChangedLanguage = false;
  bool _hasExplicitInitialLanguage = false;

  final List<LocalBookingRecord> _bookings = <LocalBookingRecord>[];
  final Map<String, Map<String, SlotStatus>> _previewSlotOverrides =
      <String, Map<String, SlotStatus>>{};

  /// Creates an [AppStateController] initialized with optional persisted state.
  AppStateController({
    this.persistToStorage = false,
    String? initialLanguageCode,
    String? initialLanguagePreference,
    Locale? deviceLocale,
  }) {
    _deviceLanguageCode = normalizeLanguageCode(
      (deviceLocale ?? WidgetsBinding.instance.platformDispatcher.locale)
          .languageCode,
    );
    final prefRaw = initialLanguagePreference ?? initialLanguageCode;
    final parsedInitial = tryParseSupportedLanguageCode(initialLanguageCode);
    if (prefRaw != null && prefRaw.trim().toLowerCase() == 'auto') {
      _languagePreference = 'auto';
      _selectedLanguage = displayNameForCode(_deviceLanguageCode);
    } else if (parsedInitial != null) {
      _languagePreference = parsedInitial;
      _selectedLanguage = displayNameForCode(parsedInitial);
      _hasExplicitInitialLanguage = true;
    } else {
      _languagePreference = 'auto';
      _selectedLanguage = displayNameForCode(_deviceLanguageCode);
    }
    if (persistToStorage) {
      _hydrateFromStorage();
      unawaited(loadPersistedLanguage(deviceLocale: deviceLocale));
    }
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
          final rawLang = decoded['language']?.toString();
          if (rawLang?.trim().toLowerCase() == 'auto' &&
              !_hasExplicitInitialLanguage) {
            _languagePreference = 'auto';
            _selectedLanguage = displayNameForCode(_deviceLanguageCode);
          } else {
            final lang = tryParseSupportedLanguageCode(rawLang);
            if (lang != null && !_hasExplicitInitialLanguage) {
              _languagePreference = lang;
              _selectedLanguage = displayNameForCode(lang);
            }
          }
        }
      } catch (_) {}
    }
  }

  String? get _currentUserDataPrefsKey {
    final uid = _activeUid?.trim();
    if (uid == null || uid.isEmpty || _isGuest) {
      return null;
    }
    return '$userDataPrefsKeyPrefix$uid';
  }

  Future<void> _persistUserScopedData() async {
    final key = _currentUserDataPrefsKey;
    if (key == null) {
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        key,
        jsonEncode(<String, dynamic>{
          'fullName': _fullName,
          'phone': _phone,
          'hasCustomProfile': _hasCustomProfile,
          'avatarBase64': (_avatarBytes != null && _avatarBytes!.isNotEmpty)
              ? base64Encode(_avatarBytes!)
              : null,
          'vehicles': _vehicles.map((v) => v.toJson()).toList(growable: false),
          'paymentMethods':
              _paymentMethods.map((p) => p.toJson()).toList(growable: false),
        }),
      );
    } catch (_) {}
  }

  /// Loads per-UID saved profile fields, vehicles, and masked payment cards
  /// from [SharedPreferences], ignoring stale responses if the signed-in UID
  /// changes before the read completes.
  Future<void> loadUserScopedData(String uid) async {
    final targetUid = uid.trim();
    if (targetUid.isEmpty) {
      return;
    }
    final token = ++_userLoadToken;
    String? raw;
    try {
      final prefs = await SharedPreferences.getInstance();
      raw = prefs.getString('$userDataPrefsKeyPrefix$targetUid');
    } catch (_) {
      return;
    }
    if (token != _userLoadToken || _activeUid != targetUid || _isGuest) {
      return;
    }
    if (raw == null || raw.isEmpty) {
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return;
      }
      var changed = false;
      final savedCustom = decoded['hasCustomProfile'] == true;
      final savedName = decoded['fullName']?.toString().trim() ?? '';
      final savedPhone = decoded['phone']?.toString().trim() ?? '';
      if (savedCustom && savedName.isNotEmpty) {
        _fullName = savedName;
        _hasCustomProfile = true;
        changed = true;
      } else if (_fullName.isEmpty && savedName.isNotEmpty) {
        _fullName = savedName;
        changed = true;
      }
      if (savedPhone.isNotEmpty && (savedCustom || _phone.isEmpty)) {
        _phone = savedPhone;
        changed = true;
      }
      final rawAvatar = decoded['avatarBase64']?.toString();
      if (rawAvatar != null && rawAvatar.isNotEmpty) {
        try {
          final decodedBytes = base64Decode(rawAvatar);
          if (decodedBytes.isNotEmpty) {
            _avatarBytes = decodedBytes;
            changed = true;
          }
        } catch (_) {}
      }
      final rawVehicles = decoded['vehicles'];
      if (rawVehicles is List) {
        final parsed = rawVehicles
            .whereType<Map<String, dynamic>>()
            .map(SavedVehicle.fromJson)
            .where((v) => v.id.isNotEmpty && v.plateNumber.isNotEmpty)
            .toList();
        if (parsed.isNotEmpty) {
          final merged = List<SavedVehicle>.from(parsed);
          for (final existing in _vehicles) {
            if (!merged.any((v) => v.plateNumber == existing.plateNumber)) {
              merged.add(existing.copyWith(isDefault: false));
            }
          }
          _vehicles = merged;
          _ensureSingleDefaultVehicle();
          changed = true;
        }
      }
      final rawPayments = decoded['paymentMethods'];
      if (rawPayments is List) {
        final parsed = rawPayments
            .whereType<Map<String, dynamic>>()
            .map(SavedPaymentMethod.fromJson)
            .where((p) => p.id.isNotEmpty)
            .toList();
        if (parsed.isNotEmpty) {
          _paymentMethods = parsed;
          _ensureSingleDefaultPayment();
          changed = true;
        }
      }
      if (changed) {
        notifyListeners();
      }
    } catch (_) {}
  }

  void _persistString(String key, String value) {
    if (!persistToStorage) {
      return;
    }
    writeLocalValue(key, value);
  }

  void _persistProfile() {
    unawaited(_persistUserScopedData());
  }

  void _persistVehicles() {
    unawaited(_persistUserScopedData());
  }

  void _persistPayments() {
    unawaited(_persistUserScopedData());
  }

  void _persistPrefs() {
    _persistString(
      _prefsKey,
      jsonEncode(<String, dynamic>{
        'bookingReminders': _bookingRemindersEnabled,
        'graceAlerts': _gracePeriodAlertsEnabled,
        'evUpdates': _evChargingUpdatesEnabled,
        'language': _languagePreference,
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

  String? get activeUid => _activeUid;
  String get fullName => _fullName;
  String get email => _email;
  String get phone => _phone;
  String? get photoUrl => _photoUrl;
  Uint8List? get avatarBytes => _avatarBytes;
  bool get isGuest => _isGuest;

  /// Syncs display profile from Firestore [UserModel] and/or live [FirebaseAuth]
  /// [User], loading persisted per-UID vehicles and masked payment cards without
  /// overwriting user-saved fields or leaking data across accounts.
  void syncFromUser(
    UserModel? user, {
    User? firebaseUser,
    bool? isGuestOverride,
    bool notify = true,
  }) {
    final uid = (user?.uid.trim().isNotEmpty == true)
        ? user!.uid.trim()
        : (firebaseUser?.uid.trim() ?? '');
    if (uid.isEmpty) {
      return;
    }

    final isDifferentUid = _activeUid != null && _activeUid != uid;
    if (isDifferentUid) {
      _clearUserScopedFieldsInMemory();
    }

    final resolvedIsGuest = isGuestOverride ??
        (firebaseUser?.isAnonymous == true ||
            user?.directoryRole?.trim().toLowerCase() == 'guest' ||
            ((firebaseUser?.email ?? user?.email ?? '').trim().isEmpty &&
                user?.fullName.trim().toLowerCase() == 'guest'));

    var changed = false;
    final wasNewUid = _activeUid != uid;
    _activeUid = uid;
    if (_isGuest != resolvedIsGuest) {
      _isGuest = resolvedIsGuest;
      changed = true;
    }

    final nextEmail = (firebaseUser?.email?.trim().isNotEmpty == true)
        ? firebaseUser!.email!.trim()
        : (user?.email.trim() ?? '');
    if (!_isGuest && nextEmail.isNotEmpty && _email != nextEmail) {
      _email = nextEmail;
      changed = true;
    }

    final candidatePhoto = (firebaseUser?.photoURL?.trim().isNotEmpty == true)
        ? firebaseUser!.photoURL!.trim()
        : (user?.photoUrl?.trim() ?? '');
    final validPhoto =
        candidatePhoto.startsWith('https://') ? candidatePhoto : null;
    if (!_isGuest && validPhoto != null && _photoUrl != validPhoto) {
      _photoUrl = validPhoto;
      changed = true;
    }

    if (!_isGuest && !_hasCustomProfile) {
      final resolvedName = _firstNonEmpty(<String?>[
        user?.fullName,
        firebaseUser?.displayName,
        nextEmail.isNotEmpty ? nextEmail.split('@').first : null,
      ]);
      if (resolvedName != null && _fullName != resolvedName) {
        _fullName = resolvedName;
        changed = true;
      }
    }

    if (!_isGuest && !_hasCustomProfile) {
      final remotePhone = user?.phone.trim() ?? '';
      if (remotePhone.isNotEmpty && _phone.isEmpty) {
        _phone = remotePhone;
        changed = true;
      }
    }

    if (!_isGuest) {
      final normalizedPlate = user?.plateNumber.trim().toUpperCase() ?? '';
      if (normalizedPlate.isNotEmpty &&
          !_vehicles.any((v) => v.plateNumber == normalizedPlate)) {
        _vehicles = <SavedVehicle>[
          SavedVehicle(
            id: 'veh_account_${normalizedPlate.toLowerCase()}',
            plateNumber: normalizedPlate,
            label: 'Account Vehicle',
            isDefault: _vehicles.isEmpty,
          ),
          ..._vehicles,
        ];
        _ensureSingleDefaultVehicle();
        changed = true;
      }
    }

    if (wasNewUid && !_isGuest) {
      unawaited(loadUserScopedData(uid));
    }

    if (changed && notify) {
      notifyListeners();
    }
  }

  static String? _firstNonEmpty(List<String?> candidates) {
    for (final value in candidates) {
      final trimmed = value?.trim();
      if (trimmed != null && trimmed.isNotEmpty) {
        return trimmed;
      }
    }
    return null;
  }

  /// Updates the user's profile fields and optionally sets their default vehicle plate
  /// and local avatar photo bytes.
  void updateProfile({
    required String fullName,
    required String phone,
    String? defaultPlateNumber,
    bool allowEmptyPhone = true,
    Uint8List? avatarBytes,
    bool clearAvatar = false,
  }) {
    final trimmedName = fullName.trim();
    final trimmedPhone = phone.trim();
    if (trimmedName.isNotEmpty) {
      _fullName = trimmedName;
    }
    if (allowEmptyPhone || trimmedPhone.isNotEmpty) {
      _phone = trimmedPhone;
    }
    if (clearAvatar) {
      _avatarBytes = null;
    } else if (avatarBytes != null && avatarBytes.isNotEmpty) {
      _avatarBytes = avatarBytes;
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

  String get defaultPlateNumber => defaultVehicle?.plateNumber ?? '';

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

  SavedPaymentMethod? get defaultPaymentMethod {
    for (final method in _paymentMethods) {
      if (method.isDefault) {
        return method;
      }
    }
    return _paymentMethods.isEmpty ? null : _paymentMethods.first;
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

  /// Removes a saved payment method (allowing the list to return to empty).
  void removePaymentMethod(String id) {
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

  /// Loads the persisted language preference (`'auto'`, `'tr'`, `'en'`, `'ar'`)
  /// from [SharedPreferences], falling back to the device locale (`tr`/`ar`/`en`).
  Future<void> loadPersistedLanguage({Locale? deviceLocale}) async {
    final activeLocale =
        deviceLocale ?? WidgetsBinding.instance.platformDispatcher.locale;
    _deviceLanguageCode = normalizeLanguageCode(activeLocale.languageCode);

    String? savedCode;
    try {
      final prefs = await SharedPreferences.getInstance();
      savedCode = prefs.getString(languageCodePrefsKey);
    } catch (_) {
      return;
    }
    if (_userChangedLanguage) {
      return;
    }
    final normalizedPref = normalizeLanguagePreference(savedCode);
    final resolved = resolveInitialLanguageCode(
      savedCode: savedCode,
      deviceLocale: activeLocale,
    );
    final nextDisplay = displayNameForCode(resolved);
    final changed =
        _languagePreference != normalizedPref || _selectedLanguage != nextDisplay;
    _languagePreference = normalizedPref;
    _selectedLanguage = nextDisplay;
    if (changed) {
      notifyListeners();
    }
  }

  /// Updates the active device locale when following system language (`'auto'`).
  void syncDeviceLocale(Locale? deviceLocale) {
    if (deviceLocale == null) {
      return;
    }
    final nextDeviceCode = normalizeLanguageCode(deviceLocale.languageCode);
    if (_deviceLanguageCode == nextDeviceCode) {
      return;
    }
    _deviceLanguageCode = nextDeviceCode;
    if (_languagePreference == 'auto') {
      final nextDisplay = displayNameForCode(nextDeviceCode);
      if (_selectedLanguage != nextDisplay) {
        _selectedLanguage = nextDisplay;
        notifyListeners();
      }
    }
  }

  Future<void> _persistLanguageCode(String code) async {
    if (!persistToStorage) {
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(languageCodePrefsKey, code);
    } catch (_) {}
  }

  /// Stored language preference (`'auto'`, `'tr'`, `'en'`, or `'ar'`).
  String get languagePreference => _languagePreference;

  /// Whether the app currently tracks the device's system locale automatically.
  bool get isAutoLanguage => _languagePreference == 'auto';

  /// Active ISO language code (`en`, `ar`, or `tr`).
  String get languageCode => _languagePreference == 'auto'
      ? _deviceLanguageCode
      : normalizeLanguageCode(_selectedLanguage);

  /// Whether Arabic (`ar`) is currently active.
  bool get isArabic => languageCode == 'ar';

  /// Whether Turkish (`tr`) is currently active.
  bool get isTurkish => languageCode == 'tr';

  /// Active [Locale] bound to [MaterialApp.locale].
  Locale get locale => Locale(languageCode);

  /// Active [TextDirection] (`rtl` for Arabic, `ltr` for English/Turkish).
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

  /// Updates the active language using an ISO code (`en`, `ar`, `tr`) and
  /// persists it when [persistToStorage] is enabled.
  void setLanguageCode(String code, {Locale? deviceLocale}) {
    final cleaned = code.trim().toLowerCase();
    _userChangedLanguage = true;
    if (cleaned == 'auto') {
      if (deviceLocale != null) {
        _deviceLanguageCode = normalizeLanguageCode(deviceLocale.languageCode);
      } else {
        _deviceLanguageCode = normalizeLanguageCode(
          WidgetsBinding.instance.platformDispatcher.locale.languageCode,
        );
      }
      final display = displayNameForCode(_deviceLanguageCode);
      final changed =
          _languagePreference != 'auto' || _selectedLanguage != display;
      _languagePreference = 'auto';
      _selectedLanguage = display;
      _persistPrefs();
      unawaited(_persistLanguageCode('auto'));
      if (changed) {
        notifyListeners();
      }
      return;
    }

    final normalized = normalizeLanguageCode(code);
    final display = displayNameForCode(normalized);
    final changed =
        _languagePreference != normalized || _selectedLanguage != display;
    _languagePreference = normalized;
    _selectedLanguage = display;
    _persistPrefs();
    unawaited(_persistLanguageCode(normalized));
    if (changed) {
      notifyListeners();
    }
  }

  /// Updates the active language using either a native display name
  /// (`English`, `العربية`, `Türkçe`) or ISO code (`en`, `ar`, `tr`).
  void setSelectedLanguage(String language) {
    setLanguageCode(language);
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
      .where((r) =>
          r.booking.bookingStatus != BookingStatus.active &&
          !r.booking.hiddenByUser)
      .toList();

  /// Soft-deletes (hides) or restores terminal bookings in local memory
  /// without ever deleting records from [allBookings].
  void setBookingsHiddenByUser(
    Iterable<String> bookingIds, {
    required bool hidden,
  }) {
    final targetIds = bookingIds.toSet();
    if (targetIds.isEmpty) {
      return;
    }
    var changed = false;
    final nowUtc = DateTime.now().toUtc();
    for (var i = 0; i < _bookings.length; i++) {
      final current = _bookings[i];
      if (!targetIds.contains(current.booking.bookingId) ||
          !current.booking.isTerminal) {
        continue;
      }
      _bookings[i] = current.copyWith(
        booking: current.booking.copyWith(
          hiddenByUser: hidden,
          hiddenAt: hidden ? nowUtc : null,
          clearHiddenAt: !hidden,
        ),
      );
      changed = true;
    }
    if (changed) {
      notifyListeners();
    }
  }

  /// Updates only `userNote` on a terminal booking in local memory without
  /// modifying financial, spot, plate, status, or timestamp fields.
  void updateBookingUserNote({
    required String bookingId,
    required String note,
  }) {
    final cleaned = note.replaceAll(RegExp(r'[\x00-\x1F\x7F]+'), ' ').trim();
    final capped =
        cleaned.length <= 120 ? cleaned : cleaned.substring(0, 120).trimRight();
    for (var i = 0; i < _bookings.length; i++) {
      final current = _bookings[i];
      if (current.booking.bookingId == bookingId &&
          current.booking.isTerminal) {
        _bookings[i] = current.copyWith(
          booking: current.booking.copyWith(userNote: capped),
        );
        notifyListeners();
        return;
      }
    }
  }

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

  /// Removes non-active bookings matching [bookingIds] from local in-memory
  /// state so cleared history never re-enters dashboards from local cache.
  /// Active bookings are never removed.
  void removeBookingsByIds(Iterable<String> bookingIds) {
    final targetIds = bookingIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (targetIds.isEmpty) {
      return;
    }
    final beforeCount = _bookings.length;
    _bookings.removeWhere(
      (record) =>
          targetIds.contains(record.booking.bookingId) &&
          record.booking.bookingStatus != BookingStatus.active,
    );
    if (_bookings.length != beforeCount) {
      notifyListeners();
    }
  }

  void _clearUserScopedFieldsInMemory() {
    _userLoadToken++;
    _activeUid = null;
    _fullName = '';
    _email = '';
    _phone = '';
    _photoUrl = null;
    _avatarBytes = null;
    _isGuest = false;
    _hasCustomProfile = false;
    _vehicles = <SavedVehicle>[];
    _paymentMethods = <SavedPaymentMethod>[];
    _bookings.clear();
    _previewSlotOverrides.clear();
  }

  /// Clears user-scoped session state (profile, vehicles, masked payment cards,
  /// local bookings, and slot overrides) on sign-out or account switch while
  /// preserving language (`parq_language_code`) and theme preferences.
  void resetUserSession() {
    _clearUserScopedFieldsInMemory();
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
