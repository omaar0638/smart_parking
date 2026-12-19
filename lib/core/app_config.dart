import 'package:firebase_auth/firebase_auth.dart';

import '../models/user_model.dart';

/// Centralized application configuration, owner authorization, and presence helpers.
class AppConfig {
  AppConfig._();

  /// Normalized email address of the authorized Parq owner account.
  static const String ownerEmail = 'adminparq@gmail.com';

  /// Window within which a user's `lastActiveAt` timestamp counts as "Active Now".
  static const Duration activePresenceWindow = Duration(minutes: 5);

  /// Returns `true` when [email] matches [ownerEmail] after trimming and lowercasing.
  static bool isOwnerEmail(String? email) {
    final normalized = email?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) {
      return false;
    }
    return normalized == ownerEmail;
  }

  /// Centralized owner check evaluating normalized email across Firebase Auth,
  /// [UserModel], or an explicit [email] string.
  static bool isOwner({
    User? firebaseUser,
    UserModel? userProfile,
    String? email,
  }) {
    if (isOwnerEmail(firebaseUser?.email)) {
      return true;
    }
    if (isOwnerEmail(userProfile?.email)) {
      return true;
    }
    return isOwnerEmail(email);
  }

  /// Returns `true` when [lastActiveAt] falls within [window] (default 5 minutes)
  /// of [referenceTime] (or `DateTime.now().toUtc()`).
  static bool isActiveNow(
    DateTime? lastActiveAt, {
    DateTime? referenceTime,
    Duration window = activePresenceWindow,
  }) {
    if (lastActiveAt == null) {
      return false;
    }
    final nowUtc = (referenceTime ?? DateTime.now()).toUtc();
    final elapsed = nowUtc.difference(lastActiveAt.toUtc());
    return !elapsed.isNegative && elapsed <= window;
  }
}

/// Top-level convenience wrapper around [AppConfig.isOwner].
bool isOwner({
  User? firebaseUser,
  UserModel? userProfile,
  String? email,
}) {
  return AppConfig.isOwner(
    firebaseUser: firebaseUser,
    userProfile: userProfile,
    email: email,
  );
}
