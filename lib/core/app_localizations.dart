import 'package:flutter/widgets.dart';

import 'app_state_controller.dart';

/// Lightweight localization helper supporting English and Arabic UI strings.
class AppLocalizations {
  /// Active language label from [AppStateController.selectedLanguage].
  final String language;

  /// Creates an [AppLocalizations] wrapper for [language].
  const AppLocalizations(this.language);

  /// Returns `true` when Arabic is currently selected.
  bool get isArabic => language == 'العربية';

  /// Reads the active [AppLocalizations] from the nearest [AppStateScope].
  static AppLocalizations of(BuildContext context) {
    final lang = AppStateScope.maybeOf(context)?.selectedLanguage ?? 'English';
    return AppLocalizations(lang);
  }

  static const Map<String, Map<String, String>> _strings =
      <String, Map<String, String>>{
    'locationDenied': <String, String>{
      'en': 'Location permission denied. Keeping Ankara center active.',
      'ar': 'تم رفض إذن الموقع. تم الإبقاء على مركز أنقرة.',
    },
    'locationUnavailable': <String, String>{
      'en': 'Location unavailable. Keeping Ankara center active.',
      'ar': 'الموقع غير متاح حالياً. تم الإبقاء على مركز أنقرة.',
    },
    'locationShown': <String, String>{
      'en': 'Centered map on your current location.',
      'ar': 'تم تحديد موقعك الحالي على الخريطة.',
    },
  };

  /// Returns the localized string for [key].
  String t(String key) {
    final entry = _strings[key];
    if (entry == null) {
      return key;
    }
    return isArabic ? (entry['ar'] ?? entry['en'] ?? key) : (entry['en'] ?? key);
  }
}
