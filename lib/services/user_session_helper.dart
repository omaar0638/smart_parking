import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// Resolves a consistent user identifier across checkout and booking history,
/// falling back cleanly when Firebase Auth is unavailable or anonymous auth is disabled.
class UserSessionHelper {
  UserSessionHelper._();

  /// Fallback demo UID used when no Firebase user is signed in and anonymous sign-in fails.
  static const String fallbackDemoUid = 'demo_driver_01';

  /// Returns the active Firebase Auth UID, signing in anonymously if needed,
  /// or [fallbackDemoUid] if Firebase is not initialized or anonymous auth fails.
  static Future<String> ensureUserId() async {
    if (Firebase.apps.isEmpty) {
      return fallbackDemoUid;
    }

    try {
      final auth = FirebaseAuth.instance;
      final existingUid = auth.currentUser?.uid;
      if (existingUid != null && existingUid.isNotEmpty) {
        return existingUid;
      }

      final credential = await auth
          .signInAnonymously()
          .timeout(const Duration(seconds: 4));
      final anonUid = credential.user?.uid;
      if (anonUid != null && anonUid.isNotEmpty) {
        return anonUid;
      }
    } catch (_) {
      // Fall back to deterministic demo UID if anonymous auth is disabled or offline.
    }

    return fallbackDemoUid;
  }
}
