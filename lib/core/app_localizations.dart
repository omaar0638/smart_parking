import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app_state_controller.dart';

/// Lightweight frontend localization helper providing English (`en`) and
/// Arabic (`ar`) UI translations plus RTL/LTR locale delegates without
/// modifying `pubspec.yaml` or backend services.
class AppLocalizations {
  /// Active ISO language code (`en` or `ar`).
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
  ];

  /// Lightweight built-in localization delegates supporting `en` and `ar` (RTL).
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    _AppMaterialLocalizationsDelegate(),
    _AppCupertinoLocalizationsDelegate(),
    _AppWidgetsLocalizationsDelegate(),
  ];

  /// Whether the active language is Arabic.
  bool get isArabic => languageCode == 'ar';

  /// Active text direction (`rtl` for Arabic, `ltr` for English).
  TextDirection get textDirection =>
      isArabic ? TextDirection.rtl : TextDirection.ltr;

  /// Translates [key] into the active language, falling back to English.
  String t(String key) {
    return _strings[languageCode]?[key] ?? _strings['en']?[key] ?? key;
  }

  /// Formats `{available}/{total} Free` in the active language.
  String freeSlotsLabel(int available, int total) {
    return isArabic ? '$available/$total متاح' : '$available/$total Free';
  }

  /// Formats `Finding parking near {place}...` in the active language.
  String findingParkingNear(String? placeTitle) {
    final resolved = (placeTitle == null || placeTitle.trim().isEmpty)
        ? t('thisPlace')
        : placeTitle.trim();
    return isArabic
        ? 'جارٍ البحث عن مواقف قرب $resolved...'
        : 'Finding parking near $resolved...';
  }

  /// Formats `{count} Active` badge in `My Bookings`.
  String activeCountBadge(int count) {
    return isArabic ? '$count نشط' : '$count Active';
  }

  /// Formats `All ({count})` filter chip in `My Bookings`.
  String allCountChip(int count) {
    return isArabic ? 'الكل ($count)' : 'All ($count)';
  }

  /// Formats `Active ({count})` filter chip in `My Bookings`.
  String activeCountChip(int count) {
    return isArabic ? 'نشطة ($count)' : 'Active ($count)';
  }

  /// Formats `Past ({count})` filter chip in `My Bookings`.
  String pastCountChip(int count) {
    return isArabic ? 'سابقة ($count)' : 'Past ($count)';
  }

  /// Formats `Default Plate: {plate}` in Account & Settings.
  String defaultPlateLabel(String plate) {
    return isArabic
        ? 'اللوحة الافتراضية: $plate'
        : 'Default Plate: $plate';
  }

  /// Formats `Expires {expiry}` for saved payment cards.
  String expiresLabel(String expiry) {
    return isArabic ? 'تنتهي في $expiry' : 'Expires $expiry';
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
      'locationUnavailable':
          'Current location unavailable. Keeping Ankara center active.',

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

      // Settings / Account Hub
      'settingsTitle': 'Account & Settings',
      'profile': 'Profile',
      'editProfile': 'Edit Profile',
      'myVehicles': 'My Vehicles',
      'addVehicle': 'Add Vehicle',
      'noVehicles':
          'No saved vehicles yet. Add a license plate for faster booking.',
      'useVehicle': 'Use',
      'paymentMethods': 'Payment Methods',
      'addCard': 'Add Card',
      'defaultBadge': 'Default',
      'appearance': 'Appearance',
      'themeDescription':
          'Switch appearance immediately across maps, bookings, and settings.',
      'themeLight': 'Light',
      'themeDark': 'Dark',
      'themeSystem': 'System',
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
      'logOut': 'Log Out',
      'logOutConfirm':
          'Are you sure you want to log out of your Smart Parking session?',
      'saveChanges': 'Save Changes',
      'fullName': 'Full Name',
      'phoneNumber': 'Phone Number',
      'defaultVehiclePlate': 'Default Vehicle Plate',

      // Parq Manager Dashboard
      'managerDashboard': 'Parq Manager',
      'switchToDriverView': 'Driver View',
      'settingsManagerTitle': 'Manager Dashboard',
      'settingsManagerSubtitle':
          'Open live KPIs, bookings, QR gate & bay control',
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
      'demoMode': 'DEMO SYNC',
      'recentReservations': 'Recent & Completed',
      'noActiveBookings': 'No active reservations at the moment.',
      'forceEndReleaseBay': 'Force End & Release Bay',
      'confirmForceReleaseTitle': 'Force End & Release Bay?',
      'confirmForceReleaseBody':
          'This will complete the booking and immediately reset the sensor bay to VACANT.',
      'confirmRelease': 'Force Release',
      'bayReleasedMessage': 'Booking completed and bay released to VACANT.',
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
      'locationUnavailable':
          'تعذر تحديد موقعك الحالي. سيتم الإبقاء على مركز أنقرة.',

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

      // Settings / Account Hub
      'settingsTitle': 'الحساب والإعدادات',
      'profile': 'الملف الشخصي',
      'editProfile': 'تعديل الملف الشخصي',
      'myVehicles': 'مركباتي',
      'addVehicle': 'إضافة مركبة',
      'noVehicles':
          'لا توجد مركبات محفوظة بعد. أضف رقم لوحة لحجز أسرع.',
      'useVehicle': 'استخدام',
      'paymentMethods': 'طرق الدفع',
      'addCard': 'إضافة بطاقة',
      'defaultBadge': 'افتراضي',
      'appearance': 'المظهر',
      'themeDescription':
          'تغيير المظهر فوراً في الخرائط والحجوزات والإعدادات.',
      'themeLight': 'فاتح',
      'themeDark': 'داكن',
      'themeSystem': 'النظام',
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
      'logOut': 'تسجيل الخروج',
      'logOutConfirm':
          'هل أنت متأكد من رغبتك في تسجيل الخروج من جلسة المواقف الذكية؟',
      'saveChanges': 'حفظ التغييرات',
      'fullName': 'الاسم الكامل',
      'phoneNumber': 'رقم الهاتف',
      'defaultVehiclePlate': 'لوحة المركبة الافتراضية',

      // Parq Manager Dashboard
      'managerDashboard': 'لوحة تحكم المدير',
      'switchToDriverView': 'واجهة السائق',
      'settingsManagerTitle': 'لوحة تحكم المدير',
      'settingsManagerSubtitle':
          'التبديل إلى المؤشرات الحية، الحجوزات، بوابة QR وإدارة الخانات',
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
      'demoMode': 'وضع تجريبي',
      'recentReservations': 'الحجوزات السابقة والمكتملة',
      'noActiveBookings': 'لا توجد حجوزات نشطة حالياً.',
      'forceEndReleaseBay': 'إنهاء وتحرير الخانة',
      'confirmForceReleaseTitle': 'تأكيد إنهاء وتحرير الخانة؟',
      'confirmForceReleaseBody':
          'سيتم إنهاء الحجز وإعادة حالة الخانة فوراً إلى متاح.',
      'confirmRelease': 'تأكيد التحرير',
      'bayReleasedMessage': 'تم إنهاء الحجز وتحرير الخانة إلى متاح.',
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
    },
  };
}

class _RtlWidgetsLocalizations extends DefaultWidgetsLocalizations {
  const _RtlWidgetsLocalizations();

  @override
  TextDirection get textDirection => TextDirection.rtl;
}

class _AppWidgetsLocalizationsDelegate
    extends LocalizationsDelegate<WidgetsLocalizations> {
  const _AppWidgetsLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'ar';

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
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'ar';

  @override
  Future<MaterialLocalizations> load(Locale locale) {
    return SynchronousFuture<MaterialLocalizations>(
      const DefaultMaterialLocalizations(),
    );
  }

  @override
  bool shouldReload(covariant _AppMaterialLocalizationsDelegate old) => false;
}

class _AppCupertinoLocalizationsDelegate
    extends LocalizationsDelegate<CupertinoLocalizations> {
  const _AppCupertinoLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'ar';

  @override
  Future<CupertinoLocalizations> load(Locale locale) {
    return SynchronousFuture<CupertinoLocalizations>(
      const DefaultCupertinoLocalizations(),
    );
  }

  @override
  bool shouldReload(covariant _AppCupertinoLocalizationsDelegate old) => false;
}
