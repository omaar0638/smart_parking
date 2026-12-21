import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app_state_controller.dart';

/// Metadata describing one supported app language option.
class AppLanguageOption {
  /// ISO 639-1 language code (`tr`, `en`, or `ar`).
  final String code;

  /// Compact uppercase display code (`TR`, `EN`, or `AR`).
  final String shortCode;

  /// Native display name (`Türkçe`, `English`, or `العربية`).
  final String nativeName;

  /// Creates an [AppLanguageOption].
  const AppLanguageOption({
    required this.code,
    required this.shortCode,
    required this.nativeName,
  });
}

/// Lightweight frontend localization helper providing English (`en`),
/// Arabic (`ar`), and Turkish (`tr`) UI translations plus RTL/LTR locale
/// delegates without adding conflicting `intl` dependency constraints.
class AppLocalizations {
  /// Active ISO language code (`en`, `ar`, or `tr`).
  final String languageCode;

  /// Creates an [AppLocalizations] for [languageCode].
  const AppLocalizations(this.languageCode);

  /// Resolves [AppLocalizations] from the nearest [AppStateScope], defaulting to English.
  static AppLocalizations of(BuildContext context) {
    final code = AppStateScope.maybeOf(context)?.languageCode ?? 'en';
    return AppLocalizations(code);
  }

  /// Supported application locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ar'),
    Locale('tr'),
  ];

  /// Supported language options for switchers across the app.
  static const List<AppLanguageOption> supportedLanguages =
      <AppLanguageOption>[
    AppLanguageOption(code: 'tr', shortCode: 'TR', nativeName: 'Türkçe'),
    AppLanguageOption(code: 'en', shortCode: 'EN', nativeName: 'English'),
    AppLanguageOption(code: 'ar', shortCode: 'AR', nativeName: 'العربية'),
  ];

  /// Lightweight built-in localization delegates supporting `en`, `ar` (RTL),
  /// and `tr` (Turkish Material/Cupertino widget strings).
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    _AppMaterialLocalizationsDelegate(),
    _AppCupertinoLocalizationsDelegate(),
    _AppWidgetsLocalizationsDelegate(),
  ];

  /// Returns an unmodifiable view of the raw translation table for [code].
  static Map<String, String> stringsForLanguage(String code) {
    final map = _strings[code];
    return map == null
        ? const <String, String>{}
        : Map<String, String>.unmodifiable(map);
  }

  /// Returns all translation keys defined for [code].
  static Set<String> keysForLanguage(String code) {
    return _strings[code]?.keys.toSet() ?? const <String>{};
  }

  /// Total number of translation keys defined in the primary (`en`) table.
  static int get keyCount => _strings['en']?.length ?? 0;

  /// Whether the active language is Arabic.
  bool get isArabic => languageCode == 'ar';

  /// Whether the active language is Turkish.
  bool get isTurkish => languageCode == 'tr';

  /// Active text direction (`rtl` for Arabic, `ltr` for English/Turkish).
  TextDirection get textDirection =>
      isArabic ? TextDirection.rtl : TextDirection.ltr;

  /// Translates [key] into the active language.
  String t(String key) {
    final activeMap = _strings[languageCode];
    if (activeMap != null && activeMap.containsKey(key)) {
      return activeMap[key]!;
    }
    return _strings['en']?[key] ?? key;
  }

  /// Formats `{available}/{total} Free` in the active language.
  String freeSlotsLabel(int available, int total) {
    if (isArabic) return '$available/$total متاح';
    if (isTurkish) return '$available/$total Boş';
    return '$available/$total Free';
  }

  /// Formats `Finding parking near {place}...` in the active language.
  String findingParkingNear(String? placeTitle) {
    final resolved = (placeTitle == null || placeTitle.trim().isEmpty)
        ? t('thisPlace')
        : placeTitle.trim();
    if (isArabic) return 'جارٍ البحث عن مواقف قرب $resolved...';
    if (isTurkish) return '$resolved yakınında otopark aranıyor...';
    return 'Finding parking near $resolved...';
  }

  /// Formats `{count} Active` badge in `My Bookings`.
  String activeCountBadge(int count) {
    if (isArabic) return '$count نشط';
    if (isTurkish) return '$count Aktif';
    return '$count Active';
  }

  /// Formats `All ({count})` filter chip in `My Bookings`.
  String allCountChip(int count) {
    if (isArabic) return 'الكل ($count)';
    if (isTurkish) return 'Tümü ($count)';
    return 'All ($count)';
  }

  /// Formats `Active ({count})` filter chip in `My Bookings`.
  String activeCountChip(int count) {
    if (isArabic) return 'نشطة ($count)';
    if (isTurkish) return 'Aktif ($count)';
    return 'Active ($count)';
  }

  /// Formats `Past ({count})` filter chip in `My Bookings`.
  String pastCountChip(int count) {
    if (isArabic) return 'سابقة ($count)';
    if (isTurkish) return 'Geçmiş ($count)';
    return 'Past ($count)';
  }

  /// Formats `Active Passes ({count})` section header in `My Bookings`.
  String activePassesHeader(int count) {
    if (isArabic) return 'التصاريح النشطة ($count)';
    if (isTurkish) return 'Aktif Kartlar ($count)';
    return 'Active Passes ($count)';
  }

  /// Formats `Completed & Past ({count})` section header in `My Bookings`.
  String completedPastHeader(int count) {
    if (isArabic) return 'المكتملة والسابقة ($count)';
    if (isTurkish) return 'Tamamlanan ve Geçmiş ($count)';
    return 'Completed & Past ($count)';
  }

  /// Formats `Default Plate: {plate}` in Account & Settings.
  String defaultPlateLabel(String plate) {
    if (isArabic) return 'اللوحة الافتراضية: $plate';
    if (isTurkish) return 'Varsayılan Plaka: $plate';
    return 'Default Plate: $plate';
  }

  /// Formats `Parking ended. Spot {slotId} is now available.` SnackBar.
  String spotReleasedMessage(String slotId) {
    if (isArabic) return 'انتهى الوقوف. الموقف $slotId متاح الآن.';
    if (isTurkish) return 'Park sona erdi. $slotId alanı artık müsait.';
    return 'Parking ended. Spot $slotId is now available.';
  }

  /// Formats `Could not release spot: {error}` error message.
  String releaseSpotError(Object error) {
    if (isArabic) return 'تعذر تحرير الموقف: $error';
    if (isTurkish) return 'Park alanı boşaltılamadı: $error';
    return 'Could not release spot: $error';
  }

  /// Formats `Booking ID: {id}` label.
  String bookingIdLabel(String bookingId) {
    if (isArabic) return 'رقم الحجز: $bookingId';
    if (isTurkish) return 'Rezervasyon No: $bookingId';
    return 'Booking ID: $bookingId';
  }

  /// Formats `Spot {slotId}` tile title.
  String spotLabel(String slotId) {
    if (isArabic) return 'موقف $slotId';
    if (isTurkish) return 'Alan $slotId';
    return 'Spot $slotId';
  }

  /// Formats `Ended {time} • {status}` subtitle for past bookings.
  String endedSubtitle(String formattedTime, String statusLabel) {
    if (isArabic) return 'انتهى $formattedTime • $statusLabel';
    if (isTurkish) return 'Bitiş: $formattedTime • $statusLabel';
    return 'Ended $formattedTime • $statusLabel';
  }

  /// Formats a concise localized date-time string (e.g., `19 Ara 2026, 20:35`).
  String formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    const enMonths = <String>[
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
    const trMonths = <String>[
      'Oca',
      'Şub',
      'Mar',
      'Nis',
      'May',
      'Haz',
      'Tem',
      'Ağu',
      'Eyl',
      'Eki',
      'Kas',
      'Ara',
    ];
    const arMonths = <String>[
      'يناير',
      'فبراير',
      'مارس',
      'أبريل',
      'مايو',
      'يونيو',
      'يوليو',
      'أغسطس',
      'سبتمبر',
      'أكتوبر',
      'نوفمبر',
      'ديسمبر',
    ];
    final months = isArabic
        ? arMonths
        : isTurkish
            ? trMonths
            : enMonths;
    final month = months[local.month - 1];
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day $month ${local.year}, $hour:$minute';
  }

  /// Formats a concise relative timestamp (e.g., `Just now`, `3m ago`, `3 dk önce`, `منذ 3 د`).
  String formatRelativeTime(DateTime? timestamp, {DateTime? now}) {
    if (timestamp == null) {
      return t('inactiveLabel');
    }
    final referenceUtc = (now ?? DateTime.now()).toUtc();
    final elapsed = referenceUtc.difference(timestamp.toUtc());
    if (elapsed.isNegative || elapsed.inMinutes < 1) {
      return t('justNow');
    }
    if (elapsed.inMinutes < 60) {
      final mins = elapsed.inMinutes;
      if (isArabic) return 'منذ $mins د';
      if (isTurkish) return '$mins dk önce';
      return '${mins}m ago';
    }
    if (elapsed.inHours < 24) {
      final hours = elapsed.inHours;
      if (isArabic) return 'منذ $hours س';
      if (isTurkish) return '$hours sa önce';
      return '${hours}h ago';
    }
    final days = elapsed.inDays;
    if (isArabic) return 'منذ $days ي';
    if (isTurkish) return '$days gün önce';
    return '${days}d ago';
  }

  /// Formats `Expires {expiry}` for saved payment cards.
  String expiresLabel(String expiry) {
    if (isArabic) return 'تنتهي في $expiry';
    if (isTurkish) return 'Son kullanma: $expiry';
    return 'Expires $expiry';
  }

  /// Formats `Ended {time}` label for past bookings without a dangling bullet.
  String endedAtLabel(String formattedTime) {
    if (isArabic) return 'انتهى $formattedTime';
    if (isTurkish) return 'Bitiş: $formattedTime';
    return 'Ended $formattedTime';
  }

  /// Formats `{count} selected` in past bookings selection mode.
  String selectedCountLabel(int count) {
    if (isArabic) return '$count محدد';
    if (isTurkish) return '$count seçili';
    return '$count selected';
  }

  /// Formats confirmation message after archiving [count] past bookings.
  String archivedCountMessage(int count) {
    if (count == 1) return t('archivedSuccessSingular');
    if (isArabic) return 'تمت إزالة $count من الحجوزات من السجل.';
    if (isTurkish) return '$count rezervasyon geçmişten kaldırıldı.';
    return 'Removed $count bookings from history.';
  }

  /// Formats localized payment status labels.
  String paymentStatusText(String statusValue) {
    switch (statusValue.toLowerCase()) {
      case 'paid_demo':
      case 'paid':
        return t('paidLabel');
      case 'refunded':
        return isArabic
            ? 'مسترد'
            : (isTurkish ? 'İade Edildi' : 'Refunded');
      default:
        return isArabic
            ? 'قيد الانتظار'
            : (isTurkish ? 'Beklemede' : 'Pending');
    }
  }

  /// Formats a masked card payment summary (e.g., `Card •••• 1234 • Paid`).
  String maskedCardPaymentStatus({
    required String cardLast4,
    bool isDemoPaid = true,
    String? fallbackStatusValue,
  }) {
    final digits = cardLast4.replaceAll(RegExp(r'[^0-9]'), '');
    final statusText = isDemoPaid
        ? t('paidLabel')
        : paymentStatusText(fallbackStatusValue ?? 'paid');
    if (digits.isEmpty) {
      return isDemoPaid ? t('cardMaskedFallback') : statusText;
    }
    final last4 =
        digits.length >= 4 ? digits.substring(digits.length - 4) : digits;
    return '${t('cardLabel')} •••• $last4 • $statusText';
  }

  /// Formats `{count} hr` / `{count} hrs` compactly (`5 sa`, `5 س`, `5 hrs`).
  String hourUnitLabel(int hours) {
    if (isArabic) return '$hours س';
    if (isTurkish) return '$hours sa';
    return '$hours ${hours == 1 ? 'hr' : 'hrs'}';
  }

  /// Formats `{count} Hour` / `{count} Hours` (`5 Saat`, `5 ساعات`, `5 Hours`).
  String hoursFullLabel(int hours) {
    if (isArabic) return hours == 1 ? 'ساعة واحدة' : '$hours ساعات';
    if (isTurkish) return '$hours Saat';
    return '$hours ${hours == 1 ? 'Hour' : 'Hours'}';
  }

  /// Formats `Total ({hours} hrs)` footer label in booking checkout.
  String bookingTotalHoursLabel(int hours) {
    if (isArabic) return 'الإجمالي ($hours س)';
    if (isTurkish) return 'Toplam ($hours sa)';
    return 'Total ($hours ${hours == 1 ? 'hr' : 'hrs'})';
  }

  /// Formats the arrival window and 15-minute grace period notice.
  String bookingWindowGraceLabel(String start, String end) {
    if (isArabic) return 'الفترة: $start – $end • مهلة وصول 15 دقيقة';
    if (isTurkish) return 'Aralık: $start – $end • 15 dk varış süresi';
    return 'Window: $start – $end • 15-min arrival grace period';
  }

  /// Formats the confirmation hero subtitle when a bay is reserved.
  String slotReservedSubtitle(String slotId) {
    if (isArabic) return 'تم حجز الخانة $slotId لوصولك.';
    if (isTurkish) return '$slotId alanı varışınız için ayrıldı.';
    return 'Slot $slotId is now reserved for your arrival.';
  }

  /// Formats the confirmation hero subtitle when a reservation is cancelled.
  String slotCancelledSubtitle(String slotId) {
    if (isArabic) return 'تم تحرير الخانة $slotId وإعادتها للمواقف المتاحة.';
    if (isTurkish) return '$slotId alanı yeniden müsait duruma getirildi.';
    return 'Slot $slotId has been released back to vacant inventory.';
  }

  /// Formats the SnackBar message after cancelling a reservation.
  String bookingCancelledMessage(String slotId) {
    if (isArabic) return 'تم إلغاء حجز الخانة $slotId.';
    if (isTurkish) return '$slotId alanı için rezervasyon iptal edildi.';
    return 'Reservation for slot $slotId has been cancelled.';
  }

  /// Formats the SnackBar error when cancelling a reservation fails.
  String cancelBookingError(Object error) {
    if (isArabic) return 'تعذر إلغاء الحجز: $error';
    if (isTurkish) return 'Rezervasyon iptal edilemedi: $error';
    return 'Unable to cancel reservation: $error';
  }

  /// Formats the confirmation dialog body for permanently clearing expired bookings.
  String clearExpiredConfirmBody(int count) {
    if (isArabic) {
      return 'سيؤدي هذا إلى حذف $count حجز منتهٍ أو ملغى أو مكتمل نهائياً من قاعدة البيانات. لن تتأثر الحجوزات النشطة.';
    }
    if (isTurkish) {
      return 'Bu işlem, $count süresi dolmuş, iptal edilmiş veya tamamlanmış rezervasyonu veritabanından kalıcı olarak silecektir. Aktif rezervasyonlar etkilenmez.';
    }
    return 'This will permanently delete $count expired, cancelled, or completed ${count == 1 ? 'booking' : 'bookings'} from the database. Active bookings will not be affected.';
  }

  /// Formats the SnackBar message after permanently clearing expired bookings.
  String expiredBookingsClearedMessage(int count) {
    if (isArabic) {
      return 'تم حذف $count من الحجوزات المنتهية نهائياً.';
    }
    if (isTurkish) {
      return '$count süresi dolan rezervasyon kalıcı olarak silindi.';
    }
    return 'Permanently cleared $count expired ${count == 1 ? 'booking' : 'bookings'}.';
  }

  /// Formats the SnackBar error when clearing expired bookings fails.
  String clearExpiredBookingsError(Object error) {
    if (isArabic) return 'تعذر مسح الحجوزات المنتهية: $error';
    if (isTurkish) return 'Süresi dolan rezervasyonlar temizlenemedi: $error';
    return 'Unable to clear expired bookings: $error';
  }

  /// Formats localized booking status badges (`ACTIVE`, `COMPLETED`, `CANCELLED`, `EXPIRED`).
  String bookingStatusLabel(String statusValue) {
    switch (statusValue.toLowerCase()) {
      case 'active':
        return t('statusActiveBadge');
      case 'completed':
        return t('statusCompletedBadge');
      case 'cancelled':
        return t('statusCancelledBadge');
      case 'expired':
        return t('statusExpiredBadge');
      default:
        return statusValue.toUpperCase();
    }
  }

  static const Map<String, Map<String, String>> _strings =
      <String, Map<String, String>>{
    'en': <String, String>{
      // Brand
      'appName': 'Parq',
      'appTagline': 'Smart Parking',
      'appTitle': 'Parq',

      // Bottom Navigation
      'navMap': 'Map',
      'navBookings': 'My Bookings',
      'navSettings': 'Settings',

      // Map Screen
      'searchHint': 'Search here or Ankara places...',
      'filterAll': 'All',
      'filterPrice': 'Price',
      'filterDistance': 'Distance',
      'filterEv': 'EV Charging',
      'filterDisabled': 'Disabled',
      'centerOnAnkara': 'Center on Ankara',
      'myLocation': 'My Location',
      'directions': 'Directions',
      'hideRoute': 'Close Route',
      'closeRoute': 'Close Route',
      'clearSearch': 'Clear search',
      'search': 'Search',
      'back': 'Back',
      'account': 'Account',
      'accountSettings': 'Account & Settings',
      'signOut': 'Sign Out',
      'start': 'Start',
      'viewSlots': 'View Slots',
      'free': 'Free',
      'calculatingRoute': 'Calculating route...',
      'ev': 'EV',
      'accessible': 'Accessible',
      'loadingLots': 'Loading parking lots...',
      'thisPlace': 'this place',
      'noLotsMatch': 'No parking lots match your search or filters.',
      'reset': 'Reset',
      'searchingAnkara': 'Searching Ankara...',
      'noPlaces': 'No matching places in Ankara.',
      'retry': 'Retry',
      'locationShown': 'Showing your current location.',
      'locationDenied':
          'Location permission denied. Keeping Ankara center active.',
      'locationDeniedForever':
          'Location permission is permanently denied. Enable it in browser or device settings.',
      'locationServicesDisabled':
          'Location services are turned off. Please enable GPS to locate yourself.',
      'locationUnavailable':
          'Current location unavailable. Keeping Ankara center active.',
      'locationTimedOut':
          'Location request timed out. Keeping Ankara center active.',

      // My Bookings
      'bookingsTitle': 'My Bookings',
      'activeReservations': 'Active Reservations',
      'pastReservations': 'Past Reservations',
      'noActive': 'No active reservations',
      'noActiveSubtitle':
          'Select a vacant bay on the live LOT-01 CAD floorplan to reserve your spot.',
      'findParkingSlot': 'Find Parking Slot',
      'noPast': 'No past reservations yet',
      'noPastSubtitle':
          'Completed or cancelled parking sessions will appear here.',
      'gatePass': 'Gate Pass',
      'cancel': 'Cancel',
      'cancelling': 'Cancelling...',
      'close': 'Close',
      'firebaseNotConnectedTitle': 'Firebase Not Connected',
      'firebaseNotConnectedBookingsSub':
          'Connect Firebase configuration to stream live bookings and QR passes.',
      'noBookingsYetTitle': 'No Bookings Yet',
      'noBookingsYetSub':
          'Reserve an available parking spot to generate your Smart Entry/Exit QR Pass.',
      'findParkingSpot': 'Find Parking Spot',
      'activeReservationEmptySub':
          'Select an available parking spot to generate your Smart Entry/Exit QR Pass.',
      'smartQrPassTitle': 'Smart Entry/Exit QR Pass',
      'statusActiveBadge': 'ACTIVE',
      'statusCompletedBadge': 'COMPLETED',
      'statusCancelledBadge': 'CANCELLED',
      'statusExpiredBadge': 'EXPIRED',
      'select': 'Select',
      'done': 'Done',
      'selectAll': 'Select All',
      'deselectAll': 'Deselect All',
      'removeSelected': 'Remove Selected',
      'archiveConfirmTitle': 'Remove from History?',
      'archiveConfirmBody':
          'Selected bookings will be hidden from your My Bookings list. Official receipts and facility records remain intact.',
      'clearHistoryConfirmTitle': 'Clear Past History?',
      'clearHistoryConfirmBody':
          'All visible past bookings will be hidden from your history list. Facility audit records remain intact.',
      'remove': 'Remove',
      'undo': 'Undo',
      'archivedSuccessSingular': 'Removed 1 booking from history.',
      'receiptTitle': 'Booking Receipt',
      'bookAgain': 'Book Again',
      'rebookLotUnavailable':
          'This parking lot is no longer available for re-booking.',
      'lotLabel': 'Parking Lot',
      'startTimeLabel': 'Start Time',
      'endTimeLabel': 'End Time',
      'durationLabel': 'Duration',
      'totalPriceLabel': 'Total Price',
      'statusLabel': 'Status',
      'paymentStatusLabel': 'Payment',
      'personalNoteLabel': 'Personal Note',
      'personalNoteHint': 'Add a personal reminder (e.g. Pillar B2, mall visit)',
      'editNote': 'Edit Note',
      'addNote': 'Add Note',
      'saveNote': 'Save Note',
      'clearNote': 'Clear Note',
      'noteSaved': 'Personal note saved.',
      'noteCleared': 'Personal note cleared.',
      'noteSaveError': 'Could not save personal note. Please try again.',
      'archiveError': 'Could not update booking history. Please try again.',
      'hoursShortUnit': 'h',
      'vacantAwaitingVehicle': 'Vacant • Awaiting Vehicle',
      'timeExpired': 'Time Expired',
      'spotIdLabel': 'Spot ID',
      'licensePlateLabel': 'License Plate',
      'expiryTimeLabel': 'Expiry Time',
      'paidAmountLabel': 'Paid Amount',
      'releasingSpot': 'Releasing Spot...',
      'endParkingReleaseSpot': 'End Parking & Release Spot',

      // Settings / Account Hub
      'settingsTitle': 'Account & Settings',
      'profile': 'Profile',
      'editProfile': 'Edit Profile',
      'profileUpdated': 'Profile updated.',
      'myVehicles': 'My Vehicles',
      'addVehicle': 'Add Vehicle',
      'editVehicle': 'Edit Vehicle',
      'saveVehicle': 'Save Vehicle',
      'vehicleAdded': 'Vehicle added.',
      'vehicleUpdated': 'Vehicle updated.',
      'deleteVehicle': 'Delete vehicle',
      'vehicleLabel': 'Vehicle Label',
      'vehicleLabelHint': 'e.g. Family SUV',
      'licensePlateHint': 'e.g. 06 ANK 550',
      'setAsDefaultVehicle': 'Set as default vehicle',
      'noVehicles':
          'No saved vehicles yet. Add a license plate for faster booking.',
      'useVehicle': 'Use',
      'paymentMethods': 'Payment Methods',
      'addCard': 'Add Card',
      'addPaymentCard': 'Add Payment Card',
      'saveCard': 'Save Card',
      'cardAdded': 'Payment card added.',
      'removePaymentMethod': 'Remove payment method',
      'cardNetwork': 'Card Network',
      'cardNumberOrLast4': 'Card Number or Last 4 Digits',
      'cardNumberHint': 'e.g. 5512',
      'cardNumberMinDigits': 'Enter at least 4 digits.',
      'expiryMmYy': 'Expiry (MM/YY)',
      'useAsDefaultPayment': 'Use as default payment method',
      'defaultBadge': 'Default',
      'appearance': 'Appearance',
      'themeDescription':
          'Switch appearance immediately across maps, bookings, and settings.',
      'themeLight': 'Light',
      'themeDark': 'Dark',
      'themeSystem': 'System',
      'lightModeTooltip': 'Light Mode',
      'darkModeTooltip': 'Dark Mode',
      'preferences': 'Preferences',
      'bookingReminders': 'Booking Reminders',
      'bookingRemindersSub': 'Notify before reservation start and end times',
      'graceAlerts': '15-Min Grace Period Alerts',
      'graceAlertsSub': 'Warn when arrival grace window is almost over',
      'evUpdates': 'EV Charging Updates',
      'evUpdatesSub': 'Status alerts for 22kW EV charging bays',
      'language': 'Language',
      'helpAbout': 'Help & About',
      'helpAboutSub': 'Support info, LOT-01 guide, and Parq version',
      'aboutTitle': 'About Parq',
      'aboutVersionHeading': 'Parq — Smart Parking (v1.0.0)',
      'aboutBulletCad':
          '• Live LOT-01 Architectural CAD floorplan synced via Firebase Realtime Database.',
      'aboutBulletGrace':
          '• 15-minute arrival grace period included on every active bay reservation.',
      'aboutBulletSupport':
          '• Support hours: 24/7 Gate Control Desk (SEC-NW) & EV 22kW monitoring.',
      'logOut': 'Log Out',
      'logOutConfirm':
          'Are you sure you want to log out of your Smart Parking session?',
      'saveChanges': 'Save Changes',
      'fullName': 'Full Name',
      'fullNameRequired': 'Please enter your name.',
      'phoneNumber': 'Phone Number',
      'defaultVehiclePlate': 'Default Vehicle Plate',
      'plateMinChars': 'Plate must be at least 3 characters.',
      'minThreeChars': 'Enter at least 3 characters.',

      // Parq Manager Dashboard
      'managerDashboard': 'Parq Manager',
      'managerTabOverview': 'Overview',
      'managerTabBookings': 'Live Bookings',
      'managerTabQrGate': 'QR Gate',
      'managerTabBayControl': 'Bay Control',
      'allLots': 'All Lots',
      'totalRevenue': 'Total Revenue',
      'activeBookings': 'Active Bookings',
      'liveOccupancyRate': 'Live Occupancy Rate',
      'availableEvAdaBays': 'Available EV & ADA Bays',
      'facilityOccupancyBreakdown': 'Facility Occupancy Breakdown',
      'vacant': 'Vacant',
      'occupied': 'Occupied',
      'reserved': 'Reserved',
      'maintenance': 'Maintenance',
      'liveSync': 'LIVE RTDB',
      'offlineStatus': 'OFFLINE',
      'recentReservations': 'Recent & Completed',
      'noActiveBookings': 'No active reservations at the moment.',
      'forceEndReleaseBay': 'Force End & Release Bay',
      'confirmForceReleaseTitle': 'Force End & Release Bay?',
      'confirmForceReleaseBody':
          'This will complete the booking and immediately reset the sensor bay to VACANT.',
      'confirmRelease': 'Force Release',
      'bayReleasedMessage': 'Booking completed and bay released to VACANT.',
      'forceReleaseFailed': 'Force release failed',
      'rtdbUpdateFailed': 'RTDB update failed',
      'reservedAwaitingArrival': 'Reserved • Awaiting Arrival',
      'parkedSensorActive': 'Parked • Sensor Active',
      'timeRemaining': 'Time Remaining',
      'expired': 'Expired',
      'qrGateTitle': 'Gate Entry QR Validator',
      'qrGateSubtitle':
          'Scan or enter a Booking ID / SPMS QR payload to authorize barrier entry.',
      'qrGateHint': 'Booking ID or SPMS|...|lot_01|A01|... payload',
      'quickPickActiveBooking': 'Quick-Pick Active Booking',
      'validateTicket': 'Validate Ticket',
      'clear': 'Clear',
      'accessGranted': 'ACCESS GRANTED',
      'invalidOrExpired': 'INVALID / EXPIRED',
      'simulateGateEntry': 'Simulate Gate Entry (Mark Parked)',
      'bayDirections': 'Bay Directions',
      'gateEntryMarkedParked': 'Gate entry simulated. Bay marked OCCUPIED.',
      'qrReasonEmpty': 'Please enter a Booking ID or QR payload to validate.',
      'qrReasonNotFound': 'No matching reservation was found in the system.',
      'qrReasonNotActive':
          'Reservation is no longer active (completed, cancelled, or expired).',
      'qrReasonLotBayMismatch':
          'QR lot or bay code does not match the active reservation.',
      'qrReasonExpired': 'Reservation window has expired.',
      'selectFacility': 'Select Facility',
      'tapBayToManage':
          'Tap any bay to toggle Maintenance or force-clear a sensor.',
      'setMaintenanceMode': 'Set Maintenance Mode',
      'returnToVacant': 'Return Bay to Vacant',
      'forceClearSensor': 'Force-Clear Sensor to Vacant',
      'bayUpdatedMessage': 'Bay status updated.',
      'bayStatus': 'Status',
      'bayType': 'Category',
      'lastUpdated': 'Last Updated',
      'assignedPlate': 'Assigned Plate',
      'assignedBooking': 'Booking Ref',
      'driverLabel': 'Driver',
      'plateLabel': 'Plate',
      'amountPaid': 'Paid',
      'zoneNorthEntry': 'North Perimeter (Entry)',
      'zoneWestAda': 'West ADA Accessible Zone',
      'zoneCentralEv': 'Central Island (EV 22kW)',
      'zoneEastPerimeter': 'East Perimeter',
      'zoneSouthExit': 'South Perimeter (Exit)',

      // Modify Booking Sheet
      'modifyBooking': 'Modify Booking',
      'modifyBookingSubtitle':
          'Extend or adjust duration, or switch to another vacant bay.',
      'durationHoursLabel': 'Total Duration (Hours)',
      'durationHoursHint': '1 to 24 hours',
      'assignedBayLabel': 'Assigned Bay',
      'assignedBayHint': 'e.g. A01 or B04',
      'vacantBaysQuickPick': 'Available Bays',
      'newEndTimeLabel': 'New End Time',
      'updatedTotalLabel': 'Updated Total',
      'saveModification': 'Save Changes',
      'savingModification': 'Updating...',
      'bookingModifiedSuccess': 'Booking updated successfully.',
      'modifyInvalidDuration': 'Enter a valid duration between 1 and 24 hours.',
      'modifyEndTimePast': 'New end time must be in the future.',
      'modifyInvalidSlot': 'Enter a valid bay code (e.g. A01, B04).',
      'modifySlotUnavailable': 'Selected bay is currently unavailable.',
      'modifyNoChanges':
          'Adjust duration or choose a different bay before saving.',

      // Auth, Register & Owner Guard
      'welcomeTitle': 'Welcome to Parq',
      'welcomeSubtitle':
          'Find live parking bays, reserve instantly, and scan in seamlessly.',
      'continueWithGoogle': 'Continue with Google',
      'continueAsGuest': 'Continue as Guest',
      'googleSyncNote':
          'Booking and history synchronization works best when signed in with Google.',
      'signInWithEmail': 'Sign in with Email',
      'hideEmailSignIn': 'Hide Email Sign-In',
      'emailAddress': 'Email Address',
      'emailHint': 'driver@example.com',
      'passwordLabel': 'Password',
      'passwordHint': 'Enter your password',
      'signInButton': 'Sign In',
      'noAccountPrompt': "Don't have an account?",
      'signUpButton': 'Sign Up',
      'createAccount': 'Create Account',
      'joinParq': 'Join Parq',
      'registerSubtitle':
          'Register your driver profile and vehicle license plate for quick gate access.',
      'firebaseLocalPreviewNotice':
          'Firebase is not configured locally. Creating an account will start a local preview session.',
      'registerFailed': 'Registration could not be completed. Please try again.',
      'fullNameHint': 'Alex Morgan',
      'fullNameMinChars': 'Please enter your full name.',
      'registerEmailHint': 'alex.morgan@example.com',
      'registerPhoneHint': '+90 555 019 9000',
      'phoneInvalid': 'Please enter a valid phone number.',
      'vehiclePlateFieldLabel': 'Vehicle Plate Number',
      'vehiclePlateFieldHint': '34ABC123',
      'vehiclePlateRequired': 'Please enter your vehicle license plate.',
      'passwordMinHint': 'At least 6 characters',
      'confirmPasswordLabel': 'Confirm Password',
      'confirmPasswordHint': 'Re-enter your password',
      'passwordsDoNotMatch': 'Passwords do not match.',
      'alreadyRegisteredPrompt': 'Already registered?',
      'emailRequired': 'Please enter your email address.',
      'emailInvalid': 'Please enter a valid email address.',
      'passwordRequired': 'Please enter your password.',
      'passwordTooShort': 'Password must be at least 6 characters.',
      'guestAuthDisabledError':
          'Guest access is currently disabled in Firebase Console (enable Anonymous Sign-In).',
      'googleSignInFailed':
          'Google Sign-In could not be completed. Please try again.',
      'signInGenericError': 'Unable to sign in right now. Please try again.',
      'showPassword': 'Show password',
      'hidePassword': 'Hide password',
      'ownerAccessDeniedTitle': 'Owner Access Required',
      'ownerAccessDeniedBody':
          'This console is restricted to the authorized Parq owner account.',
      'guestProfileName': 'Guest',

      // Owner Control Center & Users Directory
      'ownerDashboardTitle': 'Owner Control Center',
      'ownerDashboardSubtitle':
          'Users directory, live activity & parking operations',
      'openOwnerDashboard': 'Owner Dashboard',
      'openOwnerDashboardSubtitle':
          'Manage users, live activity, bookings & bays',
      'parkingOperations': 'Parking Operations',
      'parkingOperationsSubtitle': 'Live KPIs, bookings, QR gate & bay control',
      'openOperations': 'Open Console',
      'kpiTotalUsers': 'Total Users',
      'kpiActiveNow': 'Active Now',
      'kpiGuests': 'Guests',
      'filterAllUsers': 'All Users',
      'filterActiveNow': 'Active Now',
      'filterGuests': 'Guests',
      'searchUsersHint': 'Search by name, email, or UID...',
      'roleOwner': 'Owner',
      'roleUser': 'User',
      'roleGuest': 'Guest',
      'guestSessionBadge': 'Guest account',
      'loadingUsers': 'Loading user directory...',
      'noUsersFound': 'No matching users found.',
      'noUsersYet': 'No registered users yet.',
      'usersLoadErrorTitle': 'Unable to load users',
      'usersLoadErrorBody':
          'Check your connection or Firestore rules and try again.',
      'justNow': 'Just now',
      'inactiveLabel': 'Inactive',
      'pressBackAgainToExit': 'Press back again to exit',

      // Expandable Search & History
      'recentSearches': 'Recent Searches',
      'clearHistory': 'Clear History',
      'removeFromHistory': 'Remove from history',
      'historyItemRemoved': 'Removed from recent searches.',
      'historyCleared': 'Search history cleared.',
      'searchFilterParqLots': 'Parq Lots',
      'searchFilterAvailableNow': 'Available Now',
      'searchFilterNearbyParking': 'Nearby Parking',
      'parqBadge': 'Parq',
      'localParqResults': 'Parq Live Facilities',
      'externalPlaceResults': 'Places & Addresses',
      'searchingPlaces': 'Searching places...',
      'noSearchResults': 'No matching parking lots or places found.',
      'searchRateLimited':
          'Search is temporarily rate-limited. Showing local matches.',
      'typeToSearchHint': 'Search Parq lots, districts, or landmarks',

      // Offline Cache & Retry States
      'offlineBannerText': 'No internet connection — showing cached data',
      'cachedDataLabel': 'Cached data',
      'cachedUpdatedPrefix': 'Cached • Updated',
      'searchErrorTitle': 'Address search failed',
      'overpassErrorMessage': 'Nearby parking unavailable. Showing saved lots.',
      'osrmErrorMessage':
          'Route service unavailable — showing estimated distance.',
      'tileLoadWarning': 'Some map tiles failed to load.',
      'gpsErrorBanner': 'Unable to get GPS location.',
      'firebaseLotsError': 'Unable to sync live parking lots.',
      'bookingsLoadError': 'Unable to load live bookings.',
      'couldNotOpenNavigation': 'Could not open navigation.',
      'navigationUnavailable': 'Navigation is unavailable on this device.',
      'noPhoneAdded': 'No phone number added',
      'noDefaultPlate': 'No default plate yet',
      'noPaymentMethods':
          'No saved payment methods yet. Add a card for faster checkout.',
      'accountEmailReadOnly': 'Account Email',
      'noSavedPaymentYet': 'No saved card',
      'bookingPermissionDenied':
          'Permission denied while reserving this spot. Please sign in and make sure the spot is available.',
      'bookingSignInRequired':
          'Please sign in to confirm your parking reservation.',
      'bookingSlotUnavailable':
          'This spot is no longer available. Please choose another vacant bay.',
      'bookingNetworkError':
          'Network error while confirming your booking. Please try again.',
      'languageAuto': 'System / Auto',
      'languageAutoSub': 'Follow device language',
      'taglineFindReservePark': 'Find • Reserve • Park',
      'getStarted': 'Get Started',
      'skip': 'Skip',
      'next': 'Next',
      'onboardingTitle1': 'Live bay availability',
      'onboardingSub1':
          'See real-time vacant, EV, and accessible stalls before you arrive.',
      'onboardingTitle2': 'Reserve & scan in seconds',
      'onboardingSub2':
          'Lock your bay cleanly and open the barrier with an instant QR pass.',
      'selectBay': 'Select bay',
      'adminTitle': 'Admin',
      'kpiUsersShort': 'Users',
      'kpiOnlineShort': 'Online',
      'kpiGuestsShort': 'Guests',
      'operationsConsole': 'Operations console',
      'bookingsActiveTab': 'Active',
      'bookingsExpiredTab': 'Expired',
      'clearExpired': 'Clear expired',
      'clearExpiredConfirmTitle': 'Clear Expired Bookings?',
      'clearingExpired': 'Clearing...',
      'noExpiredBookings': 'No expired or completed reservations.',
      'recentChecks': 'Recent checks',
      'noRecentChecks':
          'Validated gate passes from this session appear here.',
      'copyId': 'Copy ID',
      'copiedId': 'Booking ID copied',
      'onboardingHeadline1': 'Find Parking\nNear You',
      'onboardingSubhead1':
          'Discover available parking\nin real-time around you.',
      'onboardingHeadline2': 'Reserve in Seconds',
      'onboardingSubhead2':
          'Lock your bay cleanly with transparent ₺ pricing before you arrive.',
      'onboardingHeadline3': 'Scan & Park Effortlessly',
      'onboardingSubhead3':
          'Open the gate barrier immediately with your digital QR pass.',
      'welcomeBack': 'Welcome Back',
      'signInToContinue': 'Sign in to continue',
      'orDivider': 'or',
      'changePhoto': 'Change Photo',
      'removePhoto': 'Remove Photo',
      'photoPickFailed':
          'Could not load the selected photo. Please try again.',
      'guestBookingRequiredTitle': 'Account Required',
      'guestBookingRequiredMessage':
          'Sign in to reserve a parking spot, save your vehicles, and access your digital gate pass.',
      'continueBrowsing': 'Continue Browsing',
      'guestModeBadge': 'Guest',
      'guestProfileHint':
          'Sign in to edit your profile, save vehicles, and book parking spots.',
      'paymentDetailsSection': 'PAYMENT DETAILS',
      'cardholderNameLabel': 'Cardholder Name',
      'cardholderNameHint': 'e.g. Alex Morgan',
      'cardholderNameRequired': 'Enter the cardholder name.',
      'cardNumberLabel': 'Card Number',
      'cardNumberPlaceholder': '0000 0000 0000 0000',
      'cardExpiryLabel': 'Expiry (MM/YY)',
      'cardExpiryPlaceholder': '12/28',
      'cardCvvLabel': 'CVV',
      'cardCvvPlaceholder': '123',
      'showCvv': 'Show CVV',
      'hideCvv': 'Hide CVV',
      'cardNumberRequired': 'Enter the full 16-digit card number.',
      'cardExpiryRequired': 'Enter the full expiry date (MM/YY).',
      'cardCvvRequired': 'Enter the full 3-digit CVV.',
      'paymentMissingSummary':
          'Please complete all required payment card fields to confirm your booking.',
      'paidLabel': 'Paid',
      'cardMaskedFallback': 'Card • Paid',
      'cardLabel': 'Card',
      'reserveParkingSlot': 'Reserve Parking Slot',
      'bookingDurationSection': 'BOOKING DURATION',
      'customHoursTitle': 'Custom Hours',
      'decreaseHoursTooltip': 'Decrease hours',
      'increaseHoursTooltip': 'Increase hours',
      'vehicleDetailsSection': 'VEHICLE DETAILS',
      'vehiclePlatePlaceholder': 'Enter license plate (e.g. 06 ANK 101)',
      'vehiclePlateEmptyError': 'Please enter your vehicle plate number.',
      'vehiclePlateMinError': 'Plate number must be at least 3 characters.',
      'notesOptionalLabel': 'Notes (Optional)',
      'notesOptionalHint': 'Optional instructions or EV charging notes',
      'confirmBookingButton': 'Confirm Booking',
      'confirmingBooking': 'Confirming...',
      'bookingTimeoutCheckBookings':
          'Request timed out. Please check My Bookings before trying again.',
      'slotTypeStandardBay': 'Standard Bay',
      'slotTypeEvBay': 'EV 22kW',
      'slotTypeEvBayFull': 'EV 22kW Bay',
      'slotTypeAdaBay': 'ADA Accessible',
      'bookingConfirmationTitle': 'Booking Confirmation',
      'bookingConfirmedTitle': 'Booking Confirmed',
      'bookingCancelledTitle': 'Booking Cancelled',
      'reservationSummarySection': 'RESERVATION SUMMARY',
      'bookingIdFieldLabel': 'Booking ID',
      'facilityLabel': 'Facility',
      'lotIdFieldLabel': 'Lot ID',
      'slotTypeFieldLabel': 'Slot Type',
      'vehiclePlateLabel': 'Vehicle Plate',
      'notesFieldLabel': 'Notes',
      'timeWindowLabel': 'Time Window',
      'digitalGatePassSection': 'DIGITAL GATE PASS',
      'scanAtGateHint':
          'Scan at GATE IN (SEC-NW) • 15-min arrival grace period',
      'viewActiveBookingButton': 'View Active Booking',
      'returnToSlotsButton': 'Return to Parking Slots',
      'activeBookingPassTitle': 'Active Booking Pass',
      'facilityAndBayLabel': 'Facility & Bay',
      'arrivalWindowLabel': 'Arrival Window',
      'gracePeriodLabel': 'Grace Period',
      'graceActiveLabel': '15 min active',
      'graceExpiredLabel': 'Expired (>15 min)',
      'cancelledStatusWord': 'Cancelled',
      'gateTokenLabel': 'Gate Token',
      'cancelReservationButton': 'Cancel Reservation',
      'backToSlotsTooltip': 'Back to parking slots',
      'cancelBookingConfirmTitle': 'Cancel Reservation?',
      'cancelBookingConfirmBody':
          'This will cancel your reservation, mark the payment as refunded, and release the bay immediately.',
      'keepBookingButton': 'Keep',
      'resetZoomTooltip': 'Reset Zoom',
      'standardLabel': 'Standard',
      'adaShortLabel': 'ADA',
      'liveBadge': 'LIVE',
      'seedBadge': 'SEED',
      'tapVacantBayHint': 'TAP ANY GREEN VACANT BAY TO SELECT • PINCH TO ZOOM',
      'clearSelectionTooltip': 'Clear Selection',
      'bookSlotButton': 'Book Slot',
      'readyToReserveLabel': 'Ready to reserve',
      'noLiveBaysTitle': 'No Live Bays Detected',
      'architecturalDeckSubtitle': 'ARCHITECTURAL DECK',
    },
    'ar': <String, String>{
      // Brand
      'appName': 'Parq',
      'appTagline': 'مواقف ذكية',
      'appTitle': 'Parq — مواقف ذكية',

      // Bottom Navigation
      'navMap': 'الخريطة',
      'navBookings': 'حجوزاتي',
      'navSettings': 'الإعدادات',

      // Map Screen
      'searchHint': 'ابحث هنا أو عن أماكن في أنقرة...',
      'filterAll': 'الكل',
      'filterPrice': 'السعر',
      'filterDistance': 'المسافة',
      'filterEv': 'شحن كهربائي',
      'filterDisabled': 'ذوو الإعاقة',
      'centerOnAnkara': 'التوسيط على أنقرة',
      'myLocation': 'موقعي الحالي',
      'directions': 'الاتجاهات',
      'hideRoute': 'إغلاق المسار',
      'closeRoute': 'إغلاق المسار',
      'clearSearch': 'مسح البحث',
      'search': 'بحث',
      'back': 'رجوع',
      'account': 'الحساب',
      'accountSettings': 'الحساب والإعدادات',
      'signOut': 'تسجيل الخروج',
      'start': 'ابدأ',
      'viewSlots': 'عرض المواقف',
      'free': 'مجاني',
      'calculatingRoute': 'جارٍ حساب المسار...',
      'ev': 'شحن',
      'accessible': 'مجهز',
      'loadingLots': 'جارٍ تحميل المواقف...',
      'thisPlace': 'هذا المكان',
      'noLotsMatch': 'لا توجد مواقف تطابق البحث أو عوامل التصفية.',
      'reset': 'إعادة ضبط',
      'searchingAnkara': 'جارٍ البحث في أنقرة...',
      'noPlaces': 'لا توجد أماكن مطابقة في أنقرة.',
      'retry': 'إعادة المحاولة',
      'locationShown': 'تم تحديد موقعك الحالي.',
      'locationDenied':
          'تم رفض إذن الموقع. سيتم الإبقاء على مركز أنقرة.',
      'locationDeniedForever':
          'تم رفض إذن الموقع بشكل دائم. يرجى تفعيله من إعدادات المتصفح أو الجهاز.',
      'locationServicesDisabled':
          'خدمات الموقع متوقفة. يرجى تفعيل GPS لتحديد موقعك.',
      'locationUnavailable':
          'تعذر تحديد موقعك الحالي. سيتم الإبقاء على مركز أنقرة.',
      'locationTimedOut':
          'انتهت مهلة طلب الموقع. سيتم الإبقاء على مركز أنقرة.',

      // My Bookings
      'bookingsTitle': 'حجوزاتي',
      'activeReservations': 'الحجوزات النشطة',
      'pastReservations': 'الحجوزات السابقة',
      'noActive': 'لا توجد حجوزات نشطة',
      'noActiveSubtitle':
          'اختر موقفاً شاغراً على مخطط LOT-01 المباشر لحجز مكانك.',
      'findParkingSlot': 'البحث عن موقف',
      'noPast': 'لا توجد حجوزات سابقة بعد',
      'noPastSubtitle': 'ستظهر جلسات الوقوف المكتملة أو الملغاة هنا.',
      'gatePass': 'تصريح البوابة',
      'cancel': 'إلغاء',
      'cancelling': 'جارٍ الإلغاء...',
      'close': 'إغلاق',
      'firebaseNotConnectedTitle': 'Firebase غير متصل',
      'firebaseNotConnectedBookingsSub':
          'اربط إعدادات Firebase لعرض الحجوزات وتصاريح QR المباشرة.',
      'noBookingsYetTitle': 'لا توجد حجوزات بعد',
      'noBookingsYetSub':
          'احجز موقفاً متاحاً لإنشاء تصريح الدخول/الخروج الذكي QR.',
      'findParkingSpot': 'ابحث عن موقف',
      'activeReservationEmptySub':
          'اختر موقفاً متاحاً لإنشاء تصريح الدخول/الخروج الذكي QR.',
      'smartQrPassTitle': 'تصريح الدخول/الخروج الذكي QR',
      'statusActiveBadge': 'نشط',
      'statusCompletedBadge': 'مكتمل',
      'statusCancelledBadge': 'ملغى',
      'statusExpiredBadge': 'منتهي',
      'select': 'تحديد',
      'done': 'تم',
      'selectAll': 'تحديد الكل',
      'deselectAll': 'إلغاء التحديد',
      'removeSelected': 'إزالة المحدد',
      'archiveConfirmTitle': 'إزالة من السجل؟',
      'archiveConfirmBody':
          'سيتم إخفاء الحجوزات المحددة من قائمة حجوزاتك. تبقى الإيصالات الرسمية وسجلات المواقف محفوظة.',
      'clearHistoryConfirmTitle': 'مسح السجل السابق؟',
      'clearHistoryConfirmBody':
          'سيتم إخفاء جميع الحجوزات السابقة الظاهرة من قائمتك. تبقى سجلات التدقيق محفوظة.',
      'remove': 'إزالة',
      'undo': 'تراجع',
      'archivedSuccessSingular': 'تمت إزالة حجز واحد من السجل.',
      'receiptTitle': 'إيصال الحجز',
      'bookAgain': 'احجز مجدداً',
      'rebookLotUnavailable':
          'هذا الموقف لم يعد متاحاً لإعادة الحجز.',
      'lotLabel': 'الموقف',
      'startTimeLabel': 'وقت البدء',
      'endTimeLabel': 'وقت الانتهاء',
      'durationLabel': 'المدة',
      'totalPriceLabel': 'السعر الإجمالي',
      'statusLabel': 'الحالة',
      'paymentStatusLabel': 'الدفع',
      'personalNoteLabel': 'ملاحظة شخصية',
      'personalNoteHint': 'أضف تذكيراً شخصياً (مثال: عمود B2، زيارة المول)',
      'editNote': 'تعديل الملاحظة',
      'addNote': 'إضافة ملاحظة',
      'saveNote': 'حفظ الملاحظة',
      'clearNote': 'مسح الملاحظة',
      'noteSaved': 'تم حفظ الملاحظة الشخصية.',
      'noteCleared': 'تم مسح الملاحظة الشخصية.',
      'noteSaveError': 'تعذر حفظ الملاحظة. يرجى المحاولة مجدداً.',
      'archiveError': 'تعذر تحديث سجل الحجوزات. يرجى المحاولة مجدداً.',
      'hoursShortUnit': 'س',
      'vacantAwaitingVehicle': 'شاغر • بانتظار المركبة',
      'timeExpired': 'انتهى الوقت',
      'spotIdLabel': 'رقم الموقف',
      'licensePlateLabel': 'رقم اللوحة',
      'expiryTimeLabel': 'وقت الانتهاء',
      'paidAmountLabel': 'المبلغ المدفوع',
      'releasingSpot': 'جارٍ تحرير الموقف...',
      'endParkingReleaseSpot': 'إنهاء الوقوف وتحرير الموقف',

      // Settings / Account Hub
      'settingsTitle': 'الحساب والإعدادات',
      'profile': 'الملف الشخصي',
      'editProfile': 'تعديل الملف الشخصي',
      'profileUpdated': 'تم تحديث الملف الشخصي.',
      'myVehicles': 'مركباتي',
      'addVehicle': 'إضافة مركبة',
      'editVehicle': 'تعديل المركبة',
      'saveVehicle': 'حفظ المركبة',
      'vehicleAdded': 'تمت إضافة المركبة.',
      'vehicleUpdated': 'تم تحديث المركبة.',
      'deleteVehicle': 'حذف المركبة',
      'vehicleLabel': 'اسم المركبة',
      'vehicleLabelHint': 'مثال: سيارة العائلة',
      'licensePlateHint': 'مثال: 06 ANK 550',
      'setAsDefaultVehicle': 'تعيين كمركبة افتراضية',
      'noVehicles':
          'لا توجد مركبات محفوظة بعد. أضف رقم لوحة لحجز أسرع.',
      'useVehicle': 'استخدام',
      'paymentMethods': 'طرق الدفع',
      'addCard': 'إضافة بطاقة',
      'addPaymentCard': 'إضافة بطاقة دفع',
      'saveCard': 'حفظ البطاقة',
      'cardAdded': 'تمت إضافة بطاقة الدفع.',
      'removePaymentMethod': 'إزالة طريقة الدفع',
      'cardNetwork': 'شبكة البطاقة',
      'cardNumberOrLast4': 'رقم البطاقة أو آخر 4 أرقام',
      'cardNumberHint': 'مثال: 5512',
      'cardNumberMinDigits': 'أدخل 4 أرقام على الأقل.',
      'expiryMmYy': 'الانتهاء (MM/YY)',
      'useAsDefaultPayment': 'استخدام كطريقة دفع افتراضية',
      'defaultBadge': 'افتراضي',
      'appearance': 'المظهر',
      'themeDescription':
          'تغيير المظهر فوراً في الخرائط والحجوزات والإعدادات.',
      'themeLight': 'فاتح',
      'themeDark': 'داكن',
      'themeSystem': 'النظام',
      'lightModeTooltip': 'الوضع الفاتح',
      'darkModeTooltip': 'الوضع الداكن',
      'preferences': 'التفضيلات',
      'bookingReminders': 'تذكيرات الحجز',
      'bookingRemindersSub': 'التنبيه قبل وقت بدء الحجز وانتهائه',
      'graceAlerts': 'تنبيهات مهلة الـ 15 دقيقة',
      'graceAlertsSub': 'التنبيه عند اقتراب انتهاء مهلة الوصول',
      'evUpdates': 'تحديثات الشحن الكهربائي',
      'evUpdatesSub': 'تنبيهات حالة مواقف الشحن الكهربائي 22kW',
      'language': 'اللغة',
      'helpAbout': 'المساعدة وحول التطبيق',
      'helpAboutSub': 'معلومات الدعم ودليل LOT-01 وإصدار Parq',
      'aboutTitle': 'حول Parq',
      'aboutVersionHeading': 'Parq — المواقف الذكية (v1.0.0)',
      'aboutBulletCad':
          '• مخطط LOT-01 المعماري المباشر متزامن عبر Firebase Realtime Database.',
      'aboutBulletGrace':
          '• مهلة وصول 15 دقيقة مشمولة في كل حجز نشط.',
      'aboutBulletSupport':
          '• ساعات الدعم: مكتب التحكم بالبوابة (SEC-NW) 24/7 ومراقبة شحن EV 22kW.',
      'logOut': 'تسجيل الخروج',
      'logOutConfirm':
          'هل أنت متأكد من رغبتك في تسجيل الخروج من جلسة المواقف الذكية؟',
      'saveChanges': 'حفظ التغييرات',
      'fullName': 'الاسم الكامل',
      'fullNameRequired': 'يرجى إدخال اسمك.',
      'phoneNumber': 'رقم الهاتف',
      'defaultVehiclePlate': 'لوحة المركبة الافتراضية',
      'plateMinChars': 'يجب أن تتكون اللوحة من 3 أحرف على الأقل.',
      'minThreeChars': 'أدخل 3 أحرف على الأقل.',

      // Parq Manager Dashboard
      'managerDashboard': 'لوحة تحكم المدير',
      'managerTabOverview': 'نظرة عامة',
      'managerTabBookings': 'الحجوزات الحية',
      'managerTabQrGate': 'فحص تذاكر الدخول',
      'managerTabBayControl': 'إدارة الخانات',
      'allLots': 'جميع المواقف',
      'totalRevenue': 'إجمالي الإيرادات',
      'activeBookings': 'الحجوزات النشطة',
      'liveOccupancyRate': 'نسبة الإشغال الحية',
      'availableEvAdaBays': 'خانات الشحن وذوي الهمم المتاحة',
      'facilityOccupancyBreakdown': 'توزيع الإشغال حسب الموقف',
      'vacant': 'متاح',
      'occupied': 'مشغول',
      'reserved': 'محجوز',
      'maintenance': 'صيانة',
      'liveSync': 'مباشر',
      'offlineStatus': 'غير متصل',
      'recentReservations': 'الحجوزات السابقة والمكتملة',
      'noActiveBookings': 'لا توجد حجوزات نشطة حالياً.',
      'forceEndReleaseBay': 'إنهاء وتحرير الخانة',
      'confirmForceReleaseTitle': 'تأكيد إنهاء وتحرير الخانة؟',
      'confirmForceReleaseBody':
          'سيتم إنهاء الحجز وإعادة حالة الخانة فوراً إلى متاح.',
      'confirmRelease': 'تأكيد التحرير',
      'bayReleasedMessage': 'تم إنهاء الحجز وتحرير الخانة إلى متاح.',
      'forceReleaseFailed': 'فشل تحرير الخانة',
      'rtdbUpdateFailed': 'فشل تحديث RTDB',
      'reservedAwaitingArrival': 'محجوز • بانتظار الوصول',
      'parkedSensorActive': 'متوقف • الحساس نشط',
      'timeRemaining': 'الوقت المتبقي',
      'expired': 'منتهي',
      'qrGateTitle': 'فحص تذاكر الدخول بالبوابة',
      'qrGateSubtitle':
          'امسح أو أدخل رقم الحجز أو رمز QR للتحقق من صلاحية الدخول.',
      'qrGateHint': 'رقم الحجز أو رمز SPMS|...',
      'quickPickActiveBooking': 'اختيار سريع من الحجوزات النشطة',
      'validateTicket': 'فحص التذكرة',
      'clear': 'مسح',
      'accessGranted': 'دخول مصرح',
      'invalidOrExpired': 'تذكرة غير صالحة',
      'simulateGateEntry': 'محاكاة دخول البوابة (تسجيل الوقوف)',
      'bayDirections': 'اتجاهات الخانة',
      'gateEntryMarkedParked': 'تمت محاكاة الدخول وتحديث الخانة إلى مشغول.',
      'qrReasonEmpty': 'يرجى إدخال رقم الحجز أو رمز التذكرة.',
      'qrReasonNotFound': 'لم يتم العثور على حجز مطابق في النظام.',
      'qrReasonNotActive':
          'الحجز غير نشط حالياً (مكتمل أو ملغى أو منتهي).',
      'qrReasonLotBayMismatch':
          'رمز الموقف أو الخانة لا يطابق الحجز النشط.',
      'qrReasonExpired': 'انتهت مدة صلاحية الحجز.',
      'selectFacility': 'اختر الموقف',
      'tapBayToManage':
          'اضغط على أي خانة لتبديل الصيانة أو تصفير الحساس.',
      'setMaintenanceMode': 'تحويل إلى وضع الصيانة',
      'returnToVacant': 'إعادة الخانة إلى متاح',
      'forceClearSensor': 'تصفير الحساس وإتاحة الخانة',
      'bayUpdatedMessage': 'تم تحديث حالة الخانة.',
      'bayStatus': 'الحالة',
      'bayType': 'الفئة',
      'lastUpdated': 'آخر تحديث',
      'assignedPlate': 'رقم اللوحة',
      'assignedBooking': 'مرجع الحجز',
      'driverLabel': 'السائق',
      'plateLabel': 'اللوحة',
      'amountPaid': 'المدفوع',
      'zoneNorthEntry': 'الصف الشمالي (الدخول)',
      'zoneWestAda': 'منطقة ذوي الهمم الغربية',
      'zoneCentralEv': 'الجزيرة الوسطى (شحن كهربائي 22kW)',
      'zoneEastPerimeter': 'الصف الشرقي',
      'zoneSouthExit': 'الصف الجنوبي (الخروج)',

      // Modify Booking Sheet
      'modifyBooking': 'تعديل الحجز',
      'modifyBookingSubtitle':
          'مدّد أو عدّل مدة الحجز، أو بدّل إلى خانة شاغرة أخرى.',
      'durationHoursLabel': 'المدة الإجمالية (ساعات)',
      'durationHoursHint': 'من 1 إلى 24 ساعة',
      'assignedBayLabel': 'الخانة المخصصة',
      'assignedBayHint': 'مثال: A01 أو B04',
      'vacantBaysQuickPick': 'الخانات المتاحة',
      'newEndTimeLabel': 'وقت الانتهاء الجديد',
      'updatedTotalLabel': 'الإجمالي المحدّث',
      'saveModification': 'حفظ التعديلات',
      'savingModification': 'جارٍ التحديث...',
      'bookingModifiedSuccess': 'تم تحديث الحجز بنجاح.',
      'modifyInvalidDuration': 'أدخل مدة صالحة بين 1 و24 ساعة.',
      'modifyEndTimePast': 'يجب أن يكون وقت الانتهاء الجديد في المستقبل.',
      'modifyInvalidSlot': 'أدخل رمز خانة صالحاً (مثل A01 أو B04).',
      'modifySlotUnavailable': 'الخانة المختارة غير متاحة حالياً.',
      'modifyNoChanges': 'عدّل المدة أو اختر خانة مختلفة قبل الحفظ.',

      // Auth, Register & Owner Guard
      'welcomeTitle': 'مرحباً بك في Parq',
      'welcomeSubtitle':
          'اعثر على المواقف الشاغرة مباشرة، احجز فوراً، وادخل بكل سهولة.',
      'continueWithGoogle': 'المتابعة بحساب Google',
      'continueAsGuest': 'الدخول كزائر',
      'googleSyncNote':
          'تعمل مزامنة الحجوزات والسجل بأفضل شكل عند تسجيل الدخول بحساب Google.',
      'signInWithEmail': 'تسجيل الدخول بالبريد الإلكتروني',
      'hideEmailSignIn': 'إخفاء تسجيل الدخول بالبريد',
      'emailAddress': 'البريد الإلكتروني',
      'emailHint': 'driver@example.com',
      'passwordLabel': 'كلمة المرور',
      'passwordHint': 'أدخل كلمة المرور',
      'signInButton': 'تسجيل الدخول',
      'noAccountPrompt': 'ليس لديك حساب؟',
      'signUpButton': 'إنشاء حساب',
      'createAccount': 'إنشاء حساب',
      'joinParq': 'انضم إلى Parq',
      'registerSubtitle':
          'سجّل ملف السائق ورقم لوحة المركبة للدخول السريع عبر البوابة.',
      'firebaseLocalPreviewNotice':
          'Firebase غير مهيأ محلياً. سيؤدي إنشاء حساب إلى بدء جلسة معاينة محلية.',
      'registerFailed': 'تعذر إتمام التسجيل. يرجى المحاولة مرة أخرى.',
      'fullNameHint': 'أحمد علي',
      'fullNameMinChars': 'يرجى إدخال الاسم الكامل.',
      'registerEmailHint': 'driver@example.com',
      'registerPhoneHint': '+90 555 019 9000',
      'phoneInvalid': 'يرجى إدخال رقم هاتف صالح.',
      'vehiclePlateFieldLabel': 'رقم لوحة المركبة',
      'vehiclePlateFieldHint': '34ABC123',
      'vehiclePlateRequired': 'يرجى إدخال رقم لوحة المركبة.',
      'passwordMinHint': '6 أحرف على الأقل',
      'confirmPasswordLabel': 'تأكيد كلمة المرور',
      'confirmPasswordHint': 'أعد إدخال كلمة المرور',
      'passwordsDoNotMatch': 'كلمتا المرور غير متطابقتين.',
      'alreadyRegisteredPrompt': 'لديك حساب بالفعل؟',
      'emailRequired': 'يرجى إدخال البريد الإلكتروني.',
      'emailInvalid': 'يرجى إدخال بريد إلكتروني صالح.',
      'passwordRequired': 'يرجى إدخال كلمة المرور.',
      'passwordTooShort': 'يجب أن تتكون كلمة المرور من 6 أحرف على الأقل.',
      'guestAuthDisabledError':
          'الدخول كزائر معطّل حالياً في Firebase Console (يرجى تفعيل Anonymous Sign-In).',
      'googleSignInFailed':
          'تعذر إتمام تسجيل الدخول بحساب Google. يرجى المحاولة مرة أخرى.',
      'signInGenericError': 'تعذر تسجيل الدخول حالياً. يرجى المحاولة مرة أخرى.',
      'showPassword': 'إظهار كلمة المرور',
      'hidePassword': 'إخفاء كلمة المرور',
      'ownerAccessDeniedTitle': 'صلاحية المالك مطلوبة',
      'ownerAccessDeniedBody':
          'هذه اللوحة مخصصة لحساب مالك Parq المصرّح به فقط.',
      'guestProfileName': 'زائر',

      // Owner Control Center & Users Directory
      'ownerDashboardTitle': 'لوحة تحكم المالك',
      'ownerDashboardSubtitle':
          'دليل المستخدمين والنشاط المباشر وإدارة المواقف',
      'openOwnerDashboard': 'لوحة المالك',
      'openOwnerDashboardSubtitle':
          'إدارة المستخدمين والنشاط المباشر والحجوزات والمواقف',
      'parkingOperations': 'إدارة المواقف',
      'parkingOperationsSubtitle':
          'المؤشرات الحية والحجوزات وبوابة QR والتحكم بالمواقف',
      'openOperations': 'فتح اللوحة',
      'kpiTotalUsers': 'إجمالي المستخدمين',
      'kpiActiveNow': 'النشطون الآن',
      'kpiGuests': 'الزوار',
      'filterAllUsers': 'الكل',
      'filterActiveNow': 'النشطون الآن',
      'filterGuests': 'الزوار',
      'searchUsersHint': 'ابحث بالاسم أو البريد أو المعرف...',
      'roleOwner': 'المالك',
      'roleUser': 'مستخدم',
      'roleGuest': 'زائر',
      'guestSessionBadge': 'حساب زائر',
      'loadingUsers': 'جارٍ تحميل دليل المستخدمين...',
      'noUsersFound': 'لم يتم العثور على مستخدمين مطابقين.',
      'noUsersYet': 'لا يوجد مستخدمون مسجلون بعد.',
      'usersLoadErrorTitle': 'تعذر تحميل قائمة المستخدمين',
      'usersLoadErrorBody':
          'تحقق من الاتصال أو قواعد Firestore ثم أعد المحاولة.',
      'justNow': 'الآن',
      'inactiveLabel': 'غير نشط',
      'pressBackAgainToExit': 'اضغط مرة أخرى للخروج',

      // Expandable Search & History
      'recentSearches': 'عمليات البحث الأخيرة',
      'clearHistory': 'مسح السجل',
      'removeFromHistory': 'إزالة من السجل',
      'historyItemRemoved': 'تمت الإزالة من عمليات البحث الأخيرة.',
      'historyCleared': 'تم مسح سجل البحث.',
      'searchFilterParqLots': 'مواقف Parq',
      'searchFilterAvailableNow': 'متاح الآن',
      'searchFilterNearbyParking': 'مواقف قريبة',
      'parqBadge': 'Parq',
      'localParqResults': 'مواقف Parq المباشرة',
      'externalPlaceResults': 'الأماكن والعناوين',
      'searchingPlaces': 'جارٍ البحث عن الأماكن...',
      'noSearchResults': 'لم يتم العثور على مواقف أو أماكن مطابقة.',
      'searchRateLimited':
          'تم تقييد البحث مؤقتاً. يتم عرض النتائج المحلية.',
      'typeToSearchHint': 'ابحث عن مواقف Parq أو الأحياء أو المعالم',

      // Offline Cache & Retry States
      'offlineBannerText': 'لا يوجد اتصال بالإنترنت — يتم عرض آخر بيانات محفوظة',
      'cachedDataLabel': 'بيانات محفوظة',
      'cachedUpdatedPrefix': 'بيانات محفوظة • آخر تحديث',
      'searchErrorTitle': 'تعذر البحث عن العناوين',
      'overpassErrorMessage': 'تعذر تحميل المواقف القريبة. يتم عرض المواقف المحفوظة.',
      'osrmErrorMessage': 'خدمة المسار غير متاحة — يتم عرض المسافة التقديرية.',
      'tileLoadWarning': 'تعذر تحميل بعض أجزاء الخريطة.',
      'gpsErrorBanner': 'تعذر تحديد الموقع الجغرافي.',
      'firebaseLotsError': 'تعذر مزامنة المواقف المباشرة.',
      'bookingsLoadError': 'تعذر تحميل الحجوزات المباشرة.',
      'couldNotOpenNavigation': 'تعذر فتح تطبيق الملاحة.',
      'navigationUnavailable': 'الملاحة غير متاحة على هذا الجهاز.',
      'noPhoneAdded': 'لم تتم إضافة رقم هاتف',
      'noDefaultPlate': 'لا توجد لوحة افتراضية بعد',
      'noPaymentMethods':
          'لا توجد طرق دفع محفوظة بعد. أضف بطاقة لدفع أسرع.',
      'accountEmailReadOnly': 'البريد الإلكتروني للحساب',
      'noSavedPaymentYet': 'لا توجد بطاقة محفوظة',
      'bookingPermissionDenied':
          'تم رفض الإذن أثناء حجز هذا الموقف. يرجى تسجيل الدخول والتأكد من أن الموقف متاح.',
      'bookingSignInRequired':
          'يرجى تسجيل الدخول لتأكيد حجز الموقف.',
      'bookingSlotUnavailable':
          'هذا الموقف لم يعد متاحاً. يرجى اختيار موقف فارغ آخر.',
      'bookingNetworkError':
          'حدث خطأ في الشبكة أثناء تأكيد الحجز. يرجى المحاولة مرة أخرى.',
      'languageAuto': 'النظام / تلقائي',
      'languageAutoSub': 'اتّباع لغة الجهاز',
      'taglineFindReservePark': 'ابحث · احجز · اركن',
      'getStarted': 'ابدأ الآن',
      'skip': 'تخطي',
      'next': 'التالي',
      'onboardingTitle1': 'حالة الخانات لحظياً',
      'onboardingSub1':
          'تعرّف على المواقف المتاحة ومحطات الشحن الكهربائي قبل وصولك.',
      'onboardingTitle2': 'احجز وادخل خلال ثوانٍ',
      'onboardingSub2':
          'أكّد خانتك فوراً وافتح البوابة باستخدام تصريح QR الرقمي.',
      'selectBay': 'اختر الخانة',
      'adminTitle': 'الإدارة',
      'kpiUsersShort': 'المستخدمون',
      'kpiOnlineShort': 'متصلون',
      'kpiGuestsShort': 'الزوار',
      'operationsConsole': 'لوحة العمليات',
      'bookingsActiveTab': 'النشطة',
      'bookingsExpiredTab': 'المنتهية',
      'clearExpired': 'مسح المنتهية',
      'clearExpiredConfirmTitle': 'مسح الحجوزات المنتهية؟',
      'clearingExpired': 'جارٍ المسح...',
      'noExpiredBookings': 'لا توجد حجوزات منتهية أو مكتملة.',
      'recentChecks': 'الفحوصات الأخيرة',
      'noRecentChecks':
          'تظهر تذاكر البوابة التي تم فحصها خلال هذه الجلسة هنا.',
      'copyId': 'نسخ المعرف',
      'copiedId': 'تم نسخ معرف الحجز',
      'onboardingHeadline1': 'ابحث عن مواقف قريبة منك',
      'onboardingSubhead1':
          'حالة المستشعرات الحية عبر المواقف الذكية وخانات الشحن وذوي الهمم.',
      'onboardingHeadline2': 'احجز خلال ثوانٍ',
      'onboardingSubhead2':
          'ثبّت موقفك قبل الوصول بتسعيرة ₺ واضحة وشفافة.',
      'onboardingHeadline3': 'امسح الرمز واركن بسهولة',
      'onboardingSubhead3':
          'افتح بوابة الدخول فوراً باستخدام تصريح QR الرقمي.',
      'welcomeBack': 'مرحباً بعودتك',
      'signInToContinue': 'سجّل الدخول للمتابعة',
      'orDivider': 'أو',
      'changePhoto': 'تغيير الصورة',
      'removePhoto': 'إزالة الصورة',
      'photoPickFailed':
          'تعذّر تحميل الصورة المختارة. يرجى المحاولة مرة أخرى.',
      'guestBookingRequiredTitle': 'مطلوب حساب',
      'guestBookingRequiredMessage':
          'سجّل الدخول لحجز موقف سيارة وحفظ مركباتك والوصول إلى بطاقة البوابة الرقمية.',
      'continueBrowsing': 'متابعة التصفح',
      'guestModeBadge': 'ضيف',
      'guestProfileHint':
          'سجّل الدخول لتعديل ملفك الشخصي وحفظ مركباتك وحجز المواقف.',
      'paymentDetailsSection': 'بيانات الدفع',
      'cardholderNameLabel': 'اسم حامل البطاقة',
      'cardholderNameHint': 'مثال: أحمد علي',
      'cardholderNameRequired': 'أدخل اسم حامل البطاقة.',
      'cardNumberLabel': 'رقم البطاقة',
      'cardNumberPlaceholder': '0000 0000 0000 0000',
      'cardExpiryLabel': 'الانتهاء (MM/YY)',
      'cardExpiryPlaceholder': '12/28',
      'cardCvvLabel': 'CVV',
      'cardCvvPlaceholder': '123',
      'showCvv': 'إظهار رمز الأمان',
      'hideCvv': 'إخفاء رمز الأمان',
      'cardNumberRequired': 'أدخل رقم البطاقة الكامل المكون من 16 رقماً.',
      'cardExpiryRequired': 'أدخل تاريخ الانتهاء كاملاً (MM/YY).',
      'cardCvvRequired': 'أدخل رمز CVV المكون من 3 أرقام.',
      'paymentMissingSummary':
          'يرجى إكمال جميع حقول بطاقة الدفع المطلوبة لتأكيد الحجز.',
      'paidLabel': 'مدفوع',
      'cardMaskedFallback': 'بطاقة • مدفوع',
      'cardLabel': 'بطاقة',
      'reserveParkingSlot': 'حجز موقف سيارة',
      'bookingDurationSection': 'مدة الحجز',
      'customHoursTitle': 'ساعات مخصصة',
      'decreaseHoursTooltip': 'تقليل الساعات',
      'increaseHoursTooltip': 'زيادة الساعات',
      'vehicleDetailsSection': 'بيانات المركبة',
      'vehiclePlatePlaceholder': 'أدخل رقم اللوحة (مثال: 06 ANK 101)',
      'vehiclePlateEmptyError': 'يرجى إدخال رقم لوحة المركبة.',
      'vehiclePlateMinError': 'يجب أن يتكون رقم اللوحة من 3 أحرف على الأقل.',
      'notesOptionalLabel': 'ملاحظات (اختياري)',
      'notesOptionalHint': 'تعليمات إضافية أو ملاحظات الشحن الكهربائي',
      'confirmBookingButton': 'تأكيد الحجز',
      'confirmingBooking': 'جارٍ التأكيد...',
      'bookingTimeoutCheckBookings':
          'انتهت مهلة الطلب. يرجى التحقق من حجوزاتي قبل المحاولة مرة أخرى.',
      'slotTypeStandardBay': 'موقف عادي',
      'slotTypeEvBay': 'شحن EV 22kW',
      'slotTypeEvBayFull': 'موقف شحن EV 22kW',
      'slotTypeAdaBay': 'موقف ذوي الإعاقة',
      'bookingConfirmationTitle': 'تأكيد الحجز',
      'bookingConfirmedTitle': 'تم تأكيد الحجز',
      'bookingCancelledTitle': 'تم إلغاء الحجز',
      'reservationSummarySection': 'ملخص الحجز',
      'bookingIdFieldLabel': 'رقم الحجز',
      'facilityLabel': 'المرفق',
      'lotIdFieldLabel': 'رمز الموقف',
      'slotTypeFieldLabel': 'نوع الموقف',
      'vehiclePlateLabel': 'لوحة المركبة',
      'notesFieldLabel': 'ملاحظات',
      'timeWindowLabel': 'الفترة الزمنية',
      'digitalGatePassSection': 'تصريح البوابة الرقمي',
      'scanAtGateHint': 'امسح عند بوابة الدخول (SEC-NW) • مهلة وصول 15 دقيقة',
      'viewActiveBookingButton': 'عرض الحجز النشط',
      'returnToSlotsButton': 'العودة إلى المواقف',
      'activeBookingPassTitle': 'بطاقة الحجز النشط',
      'facilityAndBayLabel': 'المرفق والخانة',
      'arrivalWindowLabel': 'نافذة الوصول',
      'gracePeriodLabel': 'فترة السماح',
      'graceActiveLabel': '15 دقيقة نشطة',
      'graceExpiredLabel': 'منتهية (>15 دقيقة)',
      'cancelledStatusWord': 'ملغى',
      'gateTokenLabel': 'رمز البوابة',
      'cancelReservationButton': 'إلغاء الحجز',
      'backToSlotsTooltip': 'العودة إلى المواقف',
      'cancelBookingConfirmTitle': 'إلغاء الحجز؟',
      'cancelBookingConfirmBody':
          'سيؤدي هذا إلى إلغاء الحجز واسترداد المبلغ وتحرير الموقف فوراً.',
      'keepBookingButton': 'إبقاء',
      'resetZoomTooltip': 'إعادة ضبط التكبير',
      'standardLabel': 'عادي',
      'adaShortLabel': 'ذوو الإعاقة',
      'liveBadge': 'مباشر',
      'seedBadge': 'محلي',
      'tapVacantBayHint':
          'اضغط على أي موقف أخضر متاح للاختيار • قرّب بإصبعين للتكبير',
      'clearSelectionTooltip': 'إلغاء التحديد',
      'bookSlotButton': 'احجز الموقف',
      'readyToReserveLabel': 'جاهز للحجز',
      'noLiveBaysTitle': 'لا توجد مواقف مباشرة',
      'architecturalDeckSubtitle': 'مخطط الطابق الذكي',
    },
    'tr': <String, String>{
      // Brand
      'appName': 'Parq',
      'appTagline': 'Akıllı Otopark',
      'appTitle': 'Parq — Akıllı Otopark',

      // Bottom Navigation
      'navMap': 'Harita',
      'navBookings': 'Rezervasyonlar',
      'navSettings': 'Ayarlar',

      // Map Screen
      'searchHint': 'Burada veya Ankara’da yer ara...',
      'filterAll': 'Tümü',
      'filterPrice': 'Fiyat',
      'filterDistance': 'Mesafe',
      'filterEv': 'EV Şarj',
      'filterDisabled': 'Engelli',
      'centerOnAnkara': 'Ankara’ya Odakla',
      'myLocation': 'Konumum',
      'directions': 'Yol Tarifi',
      'hideRoute': 'Rotayı Kapat',
      'closeRoute': 'Rotayı Kapat',
      'clearSearch': 'Aramayı temizle',
      'search': 'Ara',
      'back': 'Geri',
      'account': 'Hesap',
      'accountSettings': 'Hesap ve Ayarlar',
      'signOut': 'Çıkış Yap',
      'start': 'Başla',
      'viewSlots': 'Alanları Gör',
      'free': 'Ücretsiz',
      'calculatingRoute': 'Rota hesaplanıyor...',
      'ev': 'EV',
      'accessible': 'Engelli',
      'loadingLots': 'Otoparklar yükleniyor...',
      'thisPlace': 'bu yer',
      'noLotsMatch': 'Arama veya filtrelerle eşleşen otopark bulunamadı.',
      'reset': 'Sıfırla',
      'searchingAnkara': 'Ankara’da aranıyor...',
      'noPlaces': 'Ankara’da eşleşen yer bulunamadı.',
      'retry': 'Tekrar Dene',
      'locationShown': 'Mevcut konumunuz gösteriliyor.',
      'locationDenied':
          'Konum izni reddedildi. Ankara merkezi aktif tutuluyor.',
      'locationDeniedForever':
          'Konum izni kalıcı olarak reddedildi. Tarayıcı veya cihaz ayarlarından etkinleştirin.',
      'locationServicesDisabled':
          'Konum servisleri kapalı. Konumunuzu bulmak için lütfen GPS özelliğini açın.',
      'locationUnavailable':
          'Mevcut konum alınamadı. Ankara merkezi aktif tutuluyor.',
      'locationTimedOut':
          'Konum isteği zaman aşımına uğradı. Ankara merkezi aktif tutuluyor.',

      // My Bookings
      'bookingsTitle': 'Rezervasyonlarım',
      'activeReservations': 'Aktif Rezervasyonlar',
      'pastReservations': 'Geçmiş Rezervasyonlar',
      'noActive': 'Aktif rezervasyon yok',
      'noActiveSubtitle':
          'Yerinizi ayırtmak için canlı LOT-01 CAD planından boş bir alan seçin.',
      'findParkingSlot': 'Park Alanı Bul',
      'noPast': 'Henüz geçmiş rezervasyon yok',
      'noPastSubtitle':
          'Tamamlanan veya iptal edilen park oturumları burada görünür.',
      'gatePass': 'Giriş Kartı',
      'cancel': 'İptal',
      'cancelling': 'İptal ediliyor...',
      'close': 'Kapat',
      'firebaseNotConnectedTitle': 'Firebase Bağlı Değil',
      'firebaseNotConnectedBookingsSub':
          'Canlı rezervasyonları ve QR kartlarını görmek için Firebase yapılandırmasını bağlayın.',
      'noBookingsYetTitle': 'Henüz Rezervasyon Yok',
      'noBookingsYetSub':
          'Akıllı Giriş/Çıkış QR Kartınızı oluşturmak için uygun bir park alanı rezerve edin.',
      'findParkingSpot': 'Park Alanı Bul',
      'activeReservationEmptySub':
          'Akıllı Giriş/Çıkış QR Kartınızı oluşturmak için uygun bir park alanı seçin.',
      'smartQrPassTitle': 'Akıllı Giriş/Çıkış QR Kartı',
      'statusActiveBadge': 'AKTİF',
      'statusCompletedBadge': 'TAMAMLANDI',
      'statusCancelledBadge': 'İPTAL',
      'statusExpiredBadge': 'SÜRESİ DOLDU',
      'select': 'Seç',
      'done': 'Tamam',
      'selectAll': 'Tümünü Seç',
      'deselectAll': 'Seçimi Kaldır',
      'removeSelected': 'Seçilenleri Kaldır',
      'archiveConfirmTitle': 'Geçmişten Kaldırılsın mı?',
      'archiveConfirmBody':
          'Seçilen rezervasyonlar Rezervasyonlarım listenizden gizlenecek. Resmi makbuzlar ve otopark kayıtları korunur.',
      'clearHistoryConfirmTitle': 'Geçmiş Temizlensin mi?',
      'clearHistoryConfirmBody':
          'Görünür tüm geçmiş rezervasyonlar listenizden gizlenecek. Denetim kayıtları korunur.',
      'remove': 'Kaldır',
      'undo': 'Geri Al',
      'archivedSuccessSingular': '1 rezervasyon geçmişten kaldırıldı.',
      'receiptTitle': 'Rezervasyon Makbuzu',
      'bookAgain': 'Tekrar Rezerve Et',
      'rebookLotUnavailable':
          'Bu otopark artık tekrar rezervasyon için uygun değil.',
      'lotLabel': 'Otopark',
      'startTimeLabel': 'Başlangıç',
      'endTimeLabel': 'Bitiş',
      'durationLabel': 'Süre',
      'totalPriceLabel': 'Toplam Tutar',
      'statusLabel': 'Durum',
      'paymentStatusLabel': 'Ödeme',
      'personalNoteLabel': 'Kişisel Not',
      'personalNoteHint': 'Kısa bir not ekleyin (örn. Sütun B2, AVM ziyareti)',
      'editNote': 'Notu Düzenle',
      'addNote': 'Not Ekle',
      'saveNote': 'Notu Kaydet',
      'clearNote': 'Notu Temizle',
      'noteSaved': 'Kişisel not kaydedildi.',
      'noteCleared': 'Kişisel not temizlendi.',
      'noteSaveError': 'Kişisel not kaydedilemedi. Lütfen tekrar deneyin.',
      'archiveError': 'Rezervasyon geçmişi güncellenemedi. Lütfen tekrar deneyin.',
      'hoursShortUnit': 'sa',
      'vacantAwaitingVehicle': 'Müsait • Araç Bekleniyor',
      'timeExpired': 'Süre Doldu',
      'spotIdLabel': 'Alan No',
      'licensePlateLabel': 'Plaka',
      'expiryTimeLabel': 'Bitiş Saati',
      'paidAmountLabel': 'Ödenen Tutar',
      'releasingSpot': 'Alan Boşaltılıyor...',
      'endParkingReleaseSpot': 'Parkı Bitir ve Alanı Boşalt',

      // Settings / Account Hub
      'settingsTitle': 'Hesap ve Ayarlar',
      'profile': 'Profil',
      'editProfile': 'Profili Düzenle',
      'profileUpdated': 'Profil güncellendi.',
      'myVehicles': 'Araçlarım',
      'addVehicle': 'Araç Ekle',
      'editVehicle': 'Aracı Düzenle',
      'saveVehicle': 'Aracı Kaydet',
      'vehicleAdded': 'Araç eklendi.',
      'vehicleUpdated': 'Araç güncellendi.',
      'deleteVehicle': 'Aracı sil',
      'vehicleLabel': 'Araç Etiketi',
      'vehicleLabelHint': 'örn. Aile SUV',
      'licensePlateHint': 'örn. 06 ANK 550',
      'setAsDefaultVehicle': 'Varsayılan araç olarak ayarla',
      'noVehicles':
          'Henüz kayıtlı araç yok. Hızlı rezervasyon için plaka ekleyin.',
      'useVehicle': 'Kullan',
      'paymentMethods': 'Ödeme Yöntemleri',
      'addCard': 'Kart Ekle',
      'addPaymentCard': 'Ödeme Kartı Ekle',
      'saveCard': 'Kartı Kaydet',
      'cardAdded': 'Ödeme kartı eklendi.',
      'removePaymentMethod': 'Ödeme yöntemini kaldır',
      'cardNetwork': 'Kart Ağı',
      'cardNumberOrLast4': 'Kart Numarası veya Son 4 Hane',
      'cardNumberHint': 'örn. 5512',
      'cardNumberMinDigits': 'En az 4 rakam girin.',
      'expiryMmYy': 'Son Kullanma (AA/YY)',
      'useAsDefaultPayment': 'Varsayılan ödeme yöntemi yap',
      'defaultBadge': 'Varsayılan',
      'appearance': 'Görünüm',
      'themeDescription':
          'Görünümü harita, rezervasyon ve ayarlarda anında değiştirin.',
      'themeLight': 'Açık',
      'themeDark': 'Koyu',
      'themeSystem': 'Sistem',
      'lightModeTooltip': 'Açık Tema',
      'darkModeTooltip': 'Koyu Tema',
      'preferences': 'Tercihler',
      'bookingReminders': 'Rezervasyon Hatırlatıcıları',
      'bookingRemindersSub': 'Rezervasyon başlangıç ve bitiş saatinden önce bildir',
      'graceAlerts': '15 Dk Tolerans Uyarıları',
      'graceAlertsSub': 'Varış tolerans süresi dolmak üzereyken uyar',
      'evUpdates': 'EV Şarj Güncellemeleri',
      'evUpdatesSub': '22kW EV şarj alanları için durum bildirimleri',
      'language': 'Dil',
      'helpAbout': 'Yardım ve Hakkında',
      'helpAboutSub': 'Destek bilgileri, LOT-01 rehberi ve Parq sürümü',
      'aboutTitle': 'Parq Hakkında',
      'aboutVersionHeading': 'Parq — Akıllı Otopark (v1.0.0)',
      'aboutBulletCad':
          '• Firebase Realtime Database ile senkronize canlı LOT-01 mimari CAD planı.',
      'aboutBulletGrace':
          '• Her aktif rezervasyona 15 dakikalık varış tolerans süresi dahildir.',
      'aboutBulletSupport':
          '• Destek saatleri: 7/24 Giriş Kontrol Masası (SEC-NW) ve EV 22kW takibi.',
      'logOut': 'Çıkış Yap',
      'logOutConfirm':
          'Akıllı Otopark oturumunuzdan çıkış yapmak istediğinize emin misiniz?',
      'saveChanges': 'Kaydet',
      'fullName': 'Ad Soyad',
      'fullNameRequired': 'Lütfen adınızı girin.',
      'phoneNumber': 'Telefon Numarası',
      'defaultVehiclePlate': 'Varsayılan Araç Plakası',
      'plateMinChars': 'Plaka en az 3 karakter olmalıdır.',
      'minThreeChars': 'En az 3 karakter girin.',

      // Parq Manager Dashboard
      'managerDashboard': 'Parq Yönetici',
      'managerTabOverview': 'Genel Bakış',
      'managerTabBookings': 'Rezervasyonlar',
      'managerTabQrGate': 'QR Kapı',
      'managerTabBayControl': 'Alan Kontrolü',
      'allLots': 'Tüm Otoparklar',
      'totalRevenue': 'Toplam Gelir',
      'activeBookings': 'Aktif Rezervasyon',
      'liveOccupancyRate': 'Canlı Doluluk Oranı',
      'availableEvAdaBays': 'Müsait EV & Engelli',
      'facilityOccupancyBreakdown': 'Otopark Bazlı Doluluk Dağılımı',
      'vacant': 'Müsait',
      'occupied': 'Dolu',
      'reserved': 'Rezerve',
      'maintenance': 'Bakım',
      'liveSync': 'CANLI RTDB',
      'offlineStatus': 'ÇEVRİMDIŞI',
      'recentReservations': 'Son ve Tamamlanan',
      'noActiveBookings': 'Şu anda aktif rezervasyon bulunmuyor.',
      'forceEndReleaseBay': 'Alanı boşalt',
      'confirmForceReleaseTitle': 'Rezervasyon Bitirilip Alan Boşaltılsın mı?',
      'confirmForceReleaseBody':
          'Bu işlem rezervasyonu tamamlar ve sensör alanını hemen MÜSAİT durumuna sıfırlar.',
      'confirmRelease': 'Boşalt',
      'bayReleasedMessage': 'Rezervasyon tamamlandı ve alan MÜSAİT yapıldı.',
      'forceReleaseFailed': 'Alan boşaltma başarısız oldu',
      'rtdbUpdateFailed': 'RTDB güncellemesi başarısız oldu',
      'reservedAwaitingArrival': 'Rezerve • Varış Bekleniyor',
      'parkedSensorActive': 'Park Edildi • Sensör Aktif',
      'timeRemaining': 'Kalan Süre',
      'expired': 'Süresi Doldu',
      'qrGateTitle': 'Giriş Kapısı QR Doğrulayıcı',
      'qrGateSubtitle':
          'Bariyer geçişine izin vermek için Rezervasyon No veya SPMS QR kodunu okutun/girin.',
      'qrGateHint': 'Rezervasyon No veya SPMS|...|lot_01|A01|...',
      'quickPickActiveBooking': 'Aktif Rezervasyondan Hızlı Seç',
      'validateTicket': 'Bileti Doğrula',
      'clear': 'Temizle',
      'accessGranted': 'GİRİŞ ONAYLANDI',
      'invalidOrExpired': 'GEÇERSİZ / SÜRESİ DOLMUŞ',
      'simulateGateEntry': 'Kapı Girişini Simüle Et (Park Edildi)',
      'bayDirections': 'Alan Yönlendirmesi',
      'gateEntryMarkedParked': 'Kapı girişi simüle edildi. Alan DOLU işaretlendi.',
      'qrReasonEmpty': 'Doğrulamak için bir Rezervasyon No veya QR kodu girin.',
      'qrReasonNotFound': 'Sistemde eşleşen bir rezervasyon bulunamadı.',
      'qrReasonNotActive':
          'Rezervasyon artık aktif değil (tamamlandı, iptal edildi veya süresi doldu).',
      'qrReasonLotBayMismatch':
          'QR otopark veya alan kodu aktif rezervasyonla eşleşmiyor.',
      'qrReasonExpired': 'Rezervasyon süresi dolmuş.',
      'selectFacility': 'Otopark Seçin',
      'tapBayToManage':
          'Bakım modunu değiştirmek veya sensörü sıfırlamak için bir alana dokunun.',
      'setMaintenanceMode': 'Bakım Moduna Al',
      'returnToVacant': 'Alanı Müsaite Döndür',
      'forceClearSensor': 'Sensörü Sıfırla ve Müsait Yap',
      'bayUpdatedMessage': 'Park alanı durumu güncellendi.',
      'bayStatus': 'Durum',
      'bayType': 'Kategori',
      'lastUpdated': 'Son Güncelleme',
      'assignedPlate': 'Atanan Plaka',
      'assignedBooking': 'Rezervasyon Ref',
      'driverLabel': 'Sürücü',
      'plateLabel': 'Plaka',
      'amountPaid': 'Ödenen',
      'zoneNorthEntry': 'Kuzey Çevre (Giriş)',
      'zoneWestAda': 'Batı Engelli Erişim Bölgesi',
      'zoneCentralEv': 'Merkez Ada (EV 22kW)',
      'zoneEastPerimeter': 'Doğu Çevre',
      'zoneSouthExit': 'Güney Çevre (Çıkış)',

      // Modify Booking Sheet
      'modifyBooking': 'Rezervasyonu Düzenle',
      'modifyBookingSubtitle':
          'Süreyi uzatın veya değiştirin ya da başka bir boş alana geçin.',
      'durationHoursLabel': 'Toplam Süre (Saat)',
      'durationHoursHint': '1 ile 24 saat arası',
      'assignedBayLabel': 'Atanan Alan',
      'assignedBayHint': 'örn. A01 veya B04',
      'vacantBaysQuickPick': 'Müsait Alanlar',
      'newEndTimeLabel': 'Yeni Bitiş Saati',
      'updatedTotalLabel': 'Güncel Tutar',
      'saveModification': 'Kaydet',
      'savingModification': 'Güncelleniyor...',
      'bookingModifiedSuccess': 'Rezervasyon başarıyla güncellendi.',
      'modifyInvalidDuration': '1 ile 24 saat arasında geçerli bir süre girin.',
      'modifyEndTimePast': 'Yeni bitiş saati gelecekte olmalıdır.',
      'modifyInvalidSlot': 'Geçerli bir alan kodu girin (örn. A01, B04).',
      'modifySlotUnavailable': 'Seçilen alan şu anda müsait değil.',
      'modifyNoChanges':
          'Kaydetmeden önce süreyi değiştirin veya farklı bir alan seçin.',

      // Auth, Register & Owner Guard
      'welcomeTitle': 'Parq’a Hoş Geldiniz',
      'welcomeSubtitle':
          'Boş park alanlarını anlık görün, hemen ayırtın ve kolayca giriş yapın.',
      'continueWithGoogle': 'Google ile Devam Et',
      'continueAsGuest': 'Misafir Olarak Devam Et',
      'googleSyncNote':
          'Rezervasyon ve geçmiş senkronizasyonu en iyi Google hesabıyla giriş yapıldığında çalışır.',
      'signInWithEmail': 'E-posta ile Giriş Yap',
      'hideEmailSignIn': 'E-posta Girişini Gizle',
      'emailAddress': 'E-posta Adresi',
      'emailHint': 'surucu@ornek.com',
      'passwordLabel': 'Şifre',
      'passwordHint': 'Şifrenizi girin',
      'signInButton': 'Giriş Yap',
      'noAccountPrompt': 'Hesabınız yok mu?',
      'signUpButton': 'Kayıt Ol',
      'createAccount': 'Hesap Oluştur',
      'joinParq': 'Parq’a Katılın',
      'registerSubtitle':
          'Hızlı kapı girişi için sürücü profilinizi ve araç plakanızı kaydedin.',
      'firebaseLocalPreviewNotice':
          'Firebase yerel olarak yapılandırılmamış. Hesap oluşturmak yerel önizleme oturumu başlatır.',
      'registerFailed': 'Kayıt tamamlanamadı. Lütfen tekrar deneyin.',
      'fullNameHint': 'Ahmet Yılmaz',
      'fullNameMinChars': 'Lütfen adınızı ve soyadınızı girin.',
      'registerEmailHint': 'ahmet.yilmaz@ornek.com',
      'registerPhoneHint': '+90 555 019 9000',
      'phoneInvalid': 'Lütfen geçerli bir telefon numarası girin.',
      'vehiclePlateFieldLabel': 'Araç Plaka Numarası',
      'vehiclePlateFieldHint': '34ABC123',
      'vehiclePlateRequired': 'Lütfen araç plakanızı girin.',
      'passwordMinHint': 'En az 6 karakter',
      'confirmPasswordLabel': 'Şifreyi Onayla',
      'confirmPasswordHint': 'Şifrenizi tekrar girin',
      'passwordsDoNotMatch': 'Şifreler eşleşmiyor.',
      'alreadyRegisteredPrompt': 'Zaten hesabınız var mı?',
      'emailRequired': 'Lütfen e-posta adresinizi girin.',
      'emailInvalid': 'Lütfen geçerli bir e-posta adresi girin.',
      'passwordRequired': 'Lütfen şifrenizi girin.',
      'passwordTooShort': 'Şifre en az 6 karakter olmalıdır.',
      'guestAuthDisabledError':
          'Misafir girişi Firebase Console’da devre dışı (Anonim Giriş’i etkinleştirin).',
      'googleSignInFailed':
          'Google ile giriş tamamlanamadı. Lütfen tekrar deneyin.',
      'signInGenericError': 'Şu anda giriş yapılamıyor. Lütfen tekrar deneyin.',
      'showPassword': 'Şifreyi göster',
      'hidePassword': 'Şifreyi gizle',
      'ownerAccessDeniedTitle': 'Yönetici Yetkisi Gerekli',
      'ownerAccessDeniedBody':
          'Bu panel yalnızca yetkili Parq sahip hesabına açıktır.',
      'guestProfileName': 'Misafir',

      // Owner Control Center & Users Directory
      'ownerDashboardTitle': 'Yönetici Kontrol Merkezi',
      'ownerDashboardSubtitle':
          'Kullanıcı rehberi, canlı aktivite ve otopark yönetimi',
      'openOwnerDashboard': 'Yönetici Paneli',
      'openOwnerDashboardSubtitle':
          'Kullanıcıları, canlı aktiviteyi, rezervasyonları ve alanları yönetin',
      'parkingOperations': 'Otopark İşlemleri',
      'parkingOperationsSubtitle':
          'Canlı metrikler, rezervasyonlar, QR kapı ve alan kontrolü',
      'openOperations': 'Paneli Aç',
      'kpiTotalUsers': 'Toplam Kullanıcı',
      'kpiActiveNow': 'Şu An Aktif',
      'kpiGuests': 'Misafirler',
      'filterAllUsers': 'Tümü',
      'filterActiveNow': 'Şu An Aktif',
      'filterGuests': 'Misafirler',
      'searchUsersHint': 'Ad, e-posta veya UID ile ara...',
      'roleOwner': 'Sahip',
      'roleUser': 'Kullanıcı',
      'roleGuest': 'Misafir',
      'guestSessionBadge': 'Misafir hesap',
      'loadingUsers': 'Kullanıcı rehberi yükleniyor...',
      'noUsersFound': 'Eşleşen kullanıcı bulunamadı.',
      'noUsersYet': 'Henüz kayıtlı kullanıcı yok.',
      'usersLoadErrorTitle': 'Kullanıcılar yüklenemedi',
      'usersLoadErrorBody':
          'Bağlantınızı veya Firestore kurallarını kontrol edip tekrar deneyin.',
      'justNow': 'Şimdi',
      'inactiveLabel': 'Pasif',
      'pressBackAgainToExit': 'Çıkmak için tekrar geri basın',

      // Expandable Search & History
      'recentSearches': 'Son Aramalar',
      'clearHistory': 'Geçmişi Temizle',
      'removeFromHistory': 'Geçmişten kaldır',
      'historyItemRemoved': 'Son aramalardan kaldırıldı.',
      'historyCleared': 'Arama geçmişi temizlendi.',
      'searchFilterParqLots': 'Parq Alanları',
      'searchFilterAvailableNow': 'Şimdi Müsait',
      'searchFilterNearbyParking': 'Yakın Otopark',
      'parqBadge': 'Parq',
      'localParqResults': 'Canlı Parq Otoparkları',
      'externalPlaceResults': 'Yerler ve Adresler',
      'searchingPlaces': 'Yerler aranıyor...',
      'noSearchResults': 'Eşleşen otopark veya yer bulunamadı.',
      'searchRateLimited':
          'Arama geçici olarak sınırlandırıldı. Yerel sonuçlar gösteriliyor.',
      'typeToSearchHint': 'Parq otoparkları, semtler veya mekanlar arayın',

      // Offline Cache & Retry States
      'offlineBannerText': 'İnternet bağlantısı yok — önbellek verisi gösteriliyor',
      'cachedDataLabel': 'Önbellek verisi',
      'cachedUpdatedPrefix': 'Önbellek • Güncelleme',
      'searchErrorTitle': 'Adres araması başarısız oldu',
      'overpassErrorMessage':
          'Yakındaki otoparklar alınamadı. Kayıtlı alanlar gösteriliyor.',
      'osrmErrorMessage':
          'Rota hizmeti kullanılamıyor — tahmini mesafe gösteriliyor.',
      'tileLoadWarning': 'Bazı harita kareleri yüklenemedi.',
      'gpsErrorBanner': 'GPS konumu alınamadı.',
      'firebaseLotsError': 'Canlı otoparklar senkronize edilemedi.',
      'bookingsLoadError': 'Canlı rezervasyonlar yüklenemedi.',
      'couldNotOpenNavigation': 'Navigasyon açılamadı.',
      'navigationUnavailable': 'Bu cihazda navigasyon kullanılamıyor.',
      'noPhoneAdded': 'Telefon numarası eklenmedi',
      'noDefaultPlate': 'Varsayılan plaka eklenmedi',
      'noPaymentMethods':
          'Henüz kayıtlı ödeme yöntemi yok. Hızlı ödeme için kart ekleyin.',
      'accountEmailReadOnly': 'Hesap E-postası',
      'noSavedPaymentYet': 'Kayıtlı kart yok',
      'bookingPermissionDenied':
          'Bu alan rezerve edilirken izin reddedildi. Lütfen giriş yapın ve alanın müsait olduğundan emin olun.',
      'bookingSignInRequired':
          'Otopark rezervasyonunuzu onaylamak için lütfen giriş yapın.',
      'bookingSlotUnavailable':
          'Bu alan artık müsait değil. Lütfen başka bir boş alan seçin.',
      'bookingNetworkError':
          'Rezervasyon onaylanırken ağ hatası oluştu. Lütfen tekrar deneyin.',
      'languageAuto': 'Sistem / Otomatik',
      'languageAutoSub': 'Cihaz dilini izle',
      'taglineFindReservePark': 'Bul · Ayırt · Park Et',
      'getStarted': 'Başla',
      'skip': 'Atla',
      'next': 'İleri',
      'onboardingTitle1': 'Anlık park alanı durumu',
      'onboardingSub1':
          'Varmadan önce boş, elektrikli ve engelli alanlarını anlık görün.',
      'onboardingTitle2': 'Saniyeler içinde ayırt ve gir',
      'onboardingSub2':
          'Alanınızı kilitleyin ve QR geçiş kartıyla bariyerden hızlıca geçin.',
      'selectBay': 'Alan seç',
      'adminTitle': 'Yönetim',
      'kpiUsersShort': 'Kullanıcı',
      'kpiOnlineShort': 'Çevrimiçi',
      'kpiGuestsShort': 'Misafir',
      'operationsConsole': 'Operasyon konsolu',
      'bookingsActiveTab': 'Aktif',
      'bookingsExpiredTab': 'Süresi Dolan',
      'clearExpired': 'Süresi dolanları temizle',
      'clearExpiredConfirmTitle': 'Süresi Dolanları Temizle?',
      'clearingExpired': 'Temizleniyor...',
      'noExpiredBookings': 'Süresi dolmuş veya tamamlanmış rezervasyon yok.',
      'recentChecks': 'Son kontroller',
      'noRecentChecks':
          'Bu oturumda doğrulanan kapı geçişleri burada görünür.',
      'copyId': 'Kimliği kopyala',
      'copiedId': 'Rezervasyon no kopyalandı',
      'onboardingHeadline1': 'Yakınındaki Otoparkları Bul',
      'onboardingSubhead1':
          'Akıllı otoparklarda, elektrikli ve engelli alanlarında anlık sensör durumu.',
      'onboardingHeadline2': 'Saniyeler İçinde Ayırt',
      'onboardingSubhead2':
          'Varmadan önce şeffaf ₺ tarifesiyle park alanını anında kilitle.',
      'onboardingHeadline3': 'Okut ve Zahmetsizce Park Et',
      'onboardingSubhead3':
          'Dijital QR geçiş kartınla bariyeri beklemeden hemen aç.',
      'welcomeBack': 'Tekrar Hoş Geldiniz',
      'signInToContinue': 'Devam etmek için giriş yapın',
      'orDivider': 'veya',
      'changePhoto': 'Fotoğrafı Değiştir',
      'removePhoto': 'Fotoğrafı Kaldır',
      'photoPickFailed': 'Seçilen fotoğraf yüklenemedi. Lütfen tekrar deneyin.',
      'guestBookingRequiredTitle': 'Hesap Gerekli',
      'guestBookingRequiredMessage':
          'Park yeri rezerve etmek, araçlarınızı kaydetmek ve dijital kapı geçişinize erişmek için giriş yapın.',
      'continueBrowsing': 'Gezinmeye Devam Et',
      'guestModeBadge': 'Misafir',
      'guestProfileHint':
          'Profilinizi düzenlemek, araçlarınızı kaydetmek ve park yeri rezerve etmek için giriş yapın.',
      'paymentDetailsSection': 'ÖDEME BİLGİLERİ',
      'cardholderNameLabel': 'Kart Sahibi Adı',
      'cardholderNameHint': 'Örn. Ahmet Yılmaz',
      'cardholderNameRequired': 'Kart sahibi adını girin.',
      'cardNumberLabel': 'Kart Numarası',
      'cardNumberPlaceholder': '0000 0000 0000 0000',
      'cardExpiryLabel': 'SKT (AA/YY)',
      'cardExpiryPlaceholder': '12/28',
      'cardCvvLabel': 'CVV',
      'cardCvvPlaceholder': '123',
      'showCvv': 'CVV göster',
      'hideCvv': 'CVV gizle',
      'cardNumberRequired': '16 haneli kart numarasının tamamını girin.',
      'cardExpiryRequired': 'Son kullanma tarihini eksiksiz girin (AA/YY).',
      'cardCvvRequired': '3 haneli CVV kodunu girin.',
      'paymentMissingSummary':
          'Rezervasyonunuzu onaylamak için zorunlu ödeme kartı alanlarının tamamını doldurun.',
      'paidLabel': 'Ödendi',
      'cardMaskedFallback': 'Kart • Ödendi',
      'cardLabel': 'Kart',
      'reserveParkingSlot': 'Park Yeri Ayırt',
      'bookingDurationSection': 'REZERVASYON SÜRESİ',
      'customHoursTitle': 'Özel Saat',
      'decreaseHoursTooltip': 'Saati azalt',
      'increaseHoursTooltip': 'Saati artır',
      'vehicleDetailsSection': 'ARAÇ BİLGİLERİ',
      'vehiclePlatePlaceholder': 'Plaka girin (örn. 06 ANK 101)',
      'vehiclePlateEmptyError': 'Lütfen araç plakanızı girin.',
      'vehiclePlateMinError': 'Plaka en az 3 karakter olmalıdır.',
      'notesOptionalLabel': 'Notlar (İsteğe bağlı)',
      'notesOptionalHint': 'İsteğe bağlı notlar veya EV şarj bilgisi',
      'confirmBookingButton': 'Rezervasyonu Onayla',
      'confirmingBooking': 'Onaylanıyor...',
      'bookingTimeoutCheckBookings':
          'İstek zaman aşımına uğradı. Tekrar denemeden önce Rezervasyonlarım ekranını kontrol edin.',
      'slotTypeStandardBay': 'Standart Alan',
      'slotTypeEvBay': 'EV 22kW',
      'slotTypeEvBayFull': 'EV 22kW Şarj Alanı',
      'slotTypeAdaBay': 'Engelli Erişimli',
      'bookingConfirmationTitle': 'Rezervasyon Onayı',
      'bookingConfirmedTitle': 'Rezervasyon Onaylandı',
      'bookingCancelledTitle': 'Rezervasyon İptal Edildi',
      'reservationSummarySection': 'REZERVASYON ÖZETİ',
      'bookingIdFieldLabel': 'Rezervasyon No',
      'facilityLabel': 'Tesis',
      'lotIdFieldLabel': 'Otopark No',
      'slotTypeFieldLabel': 'Alan Türü',
      'vehiclePlateLabel': 'Araç Plakası',
      'notesFieldLabel': 'Notlar',
      'timeWindowLabel': 'Zaman Aralığı',
      'digitalGatePassSection': 'DİJİTAL KAPI GEÇİŞİ',
      'scanAtGateHint': 'Giriş kapısında okutun (SEC-NW) • 15 dk varış süresi',
      'viewActiveBookingButton': 'Aktif Rezervasyonu Gör',
      'returnToSlotsButton': 'Park Alanlarına Dön',
      'activeBookingPassTitle': 'Aktif Rezervasyon Kartı',
      'facilityAndBayLabel': 'Tesis ve Alan',
      'arrivalWindowLabel': 'Varış Aralığı',
      'gracePeriodLabel': 'Varış Süresi',
      'graceActiveLabel': '15 dk aktif',
      'graceExpiredLabel': 'Süresi doldu (>15 dk)',
      'cancelledStatusWord': 'İptal Edildi',
      'gateTokenLabel': 'Kapı Kodu',
      'cancelReservationButton': 'Rezervasyonu İptal Et',
      'backToSlotsTooltip': 'Park alanlarına dön',
      'cancelBookingConfirmTitle': 'Rezervasyon İptal Edilsin mi?',
      'cancelBookingConfirmBody':
          'Bu işlem rezervasyonunuzu iptal eder, ödemeyi iade olarak işaretler ve alanı hemen boşaltır.',
      'keepBookingButton': 'Vazgeç',
      'resetZoomTooltip': 'Yakınlaştırmayı Sıfırla',
      'standardLabel': 'Standart',
      'adaShortLabel': 'Engelli',
      'liveBadge': 'CANLI',
      'seedBadge': 'YEREL',
      'tapVacantBayHint': 'SEÇMEK İÇİN YEŞİL BOŞ ALANA DOKUNUN • YAKINLAŞTIRIN',
      'clearSelectionTooltip': 'Seçimi Temizle',
      'bookSlotButton': 'Alanı Ayırt',
      'readyToReserveLabel': 'Rezervasyona hazır',
      'noLiveBaysTitle': 'Canlı Alan Bulunamadı',
      'architecturalDeckSubtitle': 'MİMARİ KAT PLANI',
    },
  };
}

class _RtlWidgetsLocalizations extends DefaultWidgetsLocalizations {
  const _RtlWidgetsLocalizations();

  @override
  TextDirection get textDirection => TextDirection.rtl;
}

class _TurkishMaterialLocalizations extends DefaultMaterialLocalizations {
  const _TurkishMaterialLocalizations();

  @override
  String get okButtonLabel => 'Tamam';

  @override
  String get cancelButtonLabel => 'İptal';

  @override
  String get closeButtonLabel => 'Kapat';

  @override
  String get closeButtonTooltip => 'Kapat';

  @override
  String get backButtonTooltip => 'Geri';

  @override
  String get moreButtonTooltip => 'Daha fazla';

  @override
  String get searchFieldLabel => 'Ara';

  @override
  String get copyButtonLabel => 'Kopyala';

  @override
  String get cutButtonLabel => 'Kes';

  @override
  String get pasteButtonLabel => 'Yapıştır';

  @override
  String get selectAllButtonLabel => 'Tümünü seç';

  @override
  String get deleteButtonTooltip => 'Sil';

  @override
  String get saveButtonLabel => 'Kaydet';

  @override
  String get continueButtonLabel => 'Devam';

  @override
  String get modalBarrierDismissLabel => 'Kapat';

  @override
  String get openAppDrawerTooltip => 'Gezinme menüsünü aç';

  @override
  String get showMenuTooltip => 'Menüyü göster';

  @override
  String get refreshIndicatorSemanticLabel => 'Yenile';

  @override
  String get datePickerHelpText => 'Tarih seçin';

  @override
  String get dateInputLabel => 'Tarih girin';

  @override
  String get dateHelpText => 'gg.aa.yyyy';

  @override
  String get timePickerDialHelpText => 'Saat seçin';

  @override
  String get timePickerInputHelpText => 'Saat girin';

  @override
  String get timePickerHourLabel => 'Saat';

  @override
  String get timePickerMinuteLabel => 'Dakika';

  @override
  String get invalidDateFormatLabel => 'Geçersiz tarih biçimi.';

  @override
  String get invalidDateRangeLabel => 'Geçersiz aralık.';

  @override
  String get invalidTimeLabel => 'Geçerli bir saat girin';

  @override
  int get firstDayOfWeekIndex => 1; // Monday

  @override
  String get nextMonthTooltip => 'Sonraki ay';

  @override
  String get previousMonthTooltip => 'Önceki ay';

  @override
  String get nextPageTooltip => 'Sonraki sayfa';

  @override
  String get previousPageTooltip => 'Önceki sayfa';

  @override
  String get clearButtonTooltip => 'Metni temizle';

  @override
  String get hideAccountsLabel => 'Hesapları gizle';

  @override
  String get showAccountsLabel => 'Hesapları göster';

  @override
  String get licensesPageTitle => 'Lisanslar';

  @override
  String get dialogLabel => 'İletişim kutusu';

  @override
  String get alertDialogLabel => 'Uyarı';

  @override
  String get signedInLabel => 'Giriş yapıldı';

  @override
  String get bottomSheetLabel => 'Alt sayfa';

  @override
  String get menuBarMenuLabel => 'Menü çubuğu';

  @override
  String get keyboardKeySelect => 'Seç';

  @override
  String get scrimLabel => 'Örtü';

  @override
  String scrimOnTapHint(String modalRouteContentName) =>
      '$modalRouteContentName öğesini kapat';

  @override
  String tabLabel({required int tabIndex, required int tabCount}) =>
      'Sekme $tabIndex / $tabCount';

  static const List<String> _trMonths = <String>[
    'Ocak',
    'Şubat',
    'Mart',
    'Nisan',
    'Mayıs',
    'Haziran',
    'Temmuz',
    'Ağustos',
    'Eylül',
    'Ekim',
    'Kasım',
    'Aralık',
  ];

  static const List<String> _trShortMonths = <String>[
    'Oca',
    'Şub',
    'Mar',
    'Nis',
    'May',
    'Haz',
    'Tem',
    'Ağu',
    'Eyl',
    'Eki',
    'Kas',
    'Ara',
  ];

  static const List<String> _trWeekdays = <String>[
    'Pazar',
    'Pazartesi',
    'Salı',
    'Çarşamba',
    'Perşembe',
    'Cuma',
    'Cumartesi',
  ];

  @override
  List<String> get narrowWeekdays => const <String>[
        'P',
        'P',
        'S',
        'Ç',
        'P',
        'C',
        'C',
      ];

  @override
  String formatMonthYear(DateTime date) =>
      '${_trMonths[date.month - 1]} ${date.year}';

  @override
  String formatShortMonthDay(DateTime date) =>
      '${date.day} ${_trShortMonths[date.month - 1]}';

  @override
  String formatMediumDate(DateTime date) =>
      '${date.day} ${_trShortMonths[date.month - 1]} ${date.year}';

  @override
  String formatFullDate(DateTime date) =>
      '${date.day} ${_trMonths[date.month - 1]} ${date.year} ${_trWeekdays[date.weekday % 7]}';

  @override
  String formatShortDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';

  @override
  String formatCompactDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
}

class _TurkishCupertinoLocalizations extends DefaultCupertinoLocalizations {
  const _TurkishCupertinoLocalizations();

  @override
  String get alertDialogLabel => 'Uyarı';

  @override
  String get copyButtonLabel => 'Kopyala';

  @override
  String get cutButtonLabel => 'Kes';

  @override
  String get pasteButtonLabel => 'Yapıştır';

  @override
  String get selectAllButtonLabel => 'Tümünü seç';

  @override
  String get todayLabel => 'Bugün';

  @override
  String get modalBarrierDismissLabel => 'Kapat';

  @override
  String get searchTextFieldPlaceholderLabel => 'Ara';

  @override
  String get clearButtonLabel => 'Temizle';

  @override
  String get cancelButtonLabel => 'İptal';

  @override
  String get backButtonLabel => 'Geri';

  @override
  DatePickerDateOrder get datePickerDateOrder => DatePickerDateOrder.dmy;
}

bool _isSupportedCode(String languageCode) =>
    languageCode == 'en' || languageCode == 'ar' || languageCode == 'tr';

class _AppWidgetsLocalizationsDelegate
    extends LocalizationsDelegate<WidgetsLocalizations> {
  const _AppWidgetsLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => _isSupportedCode(locale.languageCode);

  @override
  Future<WidgetsLocalizations> load(Locale locale) {
    return SynchronousFuture<WidgetsLocalizations>(
      locale.languageCode == 'ar'
          ? const _RtlWidgetsLocalizations()
          : const DefaultWidgetsLocalizations(),
    );
  }

  @override
  bool shouldReload(covariant _AppWidgetsLocalizationsDelegate old) => false;
}

class _AppMaterialLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _AppMaterialLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => _isSupportedCode(locale.languageCode);

  @override
  Future<MaterialLocalizations> load(Locale locale) {
    return SynchronousFuture<MaterialLocalizations>(
      locale.languageCode == 'tr'
          ? const _TurkishMaterialLocalizations()
          : const DefaultMaterialLocalizations(),
    );
  }

  @override
  bool shouldReload(covariant _AppMaterialLocalizationsDelegate old) => false;
}

class _AppCupertinoLocalizationsDelegate
    extends LocalizationsDelegate<CupertinoLocalizations> {
  const _AppCupertinoLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => _isSupportedCode(locale.languageCode);

  @override
  Future<CupertinoLocalizations> load(Locale locale) {
    return SynchronousFuture<CupertinoLocalizations>(
      locale.languageCode == 'tr'
          ? const _TurkishCupertinoLocalizations()
          : const DefaultCupertinoLocalizations(),
    );
  }

  @override
  bool shouldReload(covariant _AppCupertinoLocalizationsDelegate old) => false;
}
