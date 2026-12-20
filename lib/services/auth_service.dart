import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../core/app_config.dart';
import '../models/user_model.dart';

/// Handles Firebase Authentication (Google, Anonymous Guest, Email/Password),
/// Firestore `users/{uid}` directory sync, and presence updates.
class AuthService {
  /// Firestore collection name storing user profiles.
  static const String usersCollection = 'users';

  static const Duration _presenceWriteCooldown = Duration(seconds: 30);

  final FirebaseAuth? _injectedAuth;
  final FirebaseFirestore? _injectedFirestore;
  final FirebaseMessaging? _injectedMessaging;

  bool _googleSignInInitialized = false;
  DateTime? _lastPresenceWriteAt;
  bool? _lastPresenceOnline;

  /// Creates an [AuthService] with optional dependency overrides for testing.
  AuthService({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    FirebaseMessaging? messaging,
  })  : _injectedAuth = auth,
        _injectedFirestore = firestore,
        _injectedMessaging = messaging;

  FirebaseAuth get _auth => _injectedAuth ?? FirebaseAuth.instance;
  FirebaseFirestore get _firestore =>
      _injectedFirestore ?? FirebaseFirestore.instance;
  FirebaseMessaging get _messaging =>
      _injectedMessaging ?? FirebaseMessaging.instance;

  /// Emits authentication state changes whenever the signed-in user updates.
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  /// Returns the currently authenticated Firebase [User], or `null` if signed out.
  User? get currentUser => _auth.currentUser;

  /// Signs in with Google (popup on Web, Credential Manager via `google_sign_in`
  /// on Android/iOS) and upserts the user's directory profile in Firestore.
  ///
  /// Returns `null` if the user cancels the Google account picker.
  Future<UserModel?> signInWithGoogle() async {
    User? firebaseUser;

    if (kIsWeb) {
      final provider = GoogleAuthProvider();
      provider.setCustomParameters(<String, String>{'prompt': 'select_account'});
      final credential = await _auth.signInWithPopup(provider);
      firebaseUser = credential.user;
      if (firebaseUser == null) {
        return null;
      }
      return upsertUserDirectoryProfile(firebaseUser);
    }

    if (!_googleSignInInitialized) {
      await GoogleSignIn.instance.initialize();
      _googleSignInInitialized = true;
    }

    late final GoogleSignInAccount googleUser;
    try {
      googleUser = await GoogleSignIn.instance.authenticate();
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        return null;
      }
      rethrow;
    }

    final googleAuth = googleUser.authentication;
    final idToken = googleAuth.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw FirebaseAuthException(
        code: 'missing-google-id-token',
        message: 'Google Sign-In did not return a valid ID token.',
      );
    }

    final credential = GoogleAuthProvider.credential(idToken: idToken);
    final userCredential = await _auth.signInWithCredential(credential);
    firebaseUser = userCredential.user;
    if (firebaseUser == null) {
      return null;
    }

    return upsertUserDirectoryProfile(
      firebaseUser,
      displayName: googleUser.displayName,
      photoUrl: googleUser.photoUrl,
    );
  }

  /// Signs in anonymously as a Guest user and upserts a `role: 'guest'`
  /// profile in the Firestore `users` directory.
  Future<UserModel> signInAsGuest() async {
    final credential = await _auth.signInAnonymously();
    final firebaseUser = credential.user;
    if (firebaseUser == null) {
      throw StateError('Anonymous sign-in did not return a Firebase user.');
    }
    return upsertUserDirectoryProfile(
      firebaseUser,
      displayName: 'Guest',
    );
  }

  /// Registers a new user with Firebase Auth and creates their Firestore profile.
  ///
  /// Non-owner accounts can never self-assign owner privileges.
  Future<UserModel> signUp({
    required String email,
    required String password,
    required String fullName,
    required String phone,
    required String plateNumber,
    UserRole role = UserRole.driver,
  }) async {
    final trimmedEmail = email.trim().toLowerCase();
    final trimmedName = fullName.trim();
    final trimmedPhone = phone.trim();
    final normalizedPlate = plateNumber.trim().toUpperCase();

    final credential = await _auth.createUserWithEmailAndPassword(
      email: trimmedEmail,
      password: password,
    );

    final firebaseUser = credential.user;
    if (firebaseUser == null) {
      throw StateError('Firebase Authentication did not return a user record.');
    }

    await firebaseUser.updateDisplayName(trimmedName);

    final fcmToken = await _tryGetFcmToken();
    return upsertUserDirectoryProfile(
      firebaseUser,
      displayName: trimmedName,
      phone: trimmedPhone,
      plateNumber: normalizedPlate,
      fcmToken: fcmToken,
    );
  }

  /// Creates or merges a user profile document in the Firestore `users` collection.
  ///
  /// Enforces that non-owner emails cannot write `role: 'owner'`.
  Future<void> createUserProfile(UserModel user) async {
    final safeRole = AppConfig.isOwnerEmail(user.email)
        ? 'owner'
        : (user.directoryRole == 'guest' ? 'guest' : 'user');
    final map = user.toMap()
      ..['role'] = safeRole
      ..['email'] = user.email.trim().toLowerCase();
    await _firestore
        .collection(usersCollection)
        .doc(user.uid)
        .set(map, SetOptions(merge: true));
  }

  /// Upserts `users/{uid}` in Firestore for Google, Email, or Guest sign-ins
  /// while preserving any existing `createdAt` timestamp and preventing
  /// non-owner accounts from gaining `role: 'owner'`.
  Future<UserModel> upsertUserDirectoryProfile(
    User firebaseUser, {
    String? displayName,
    String? photoUrl,
    String? phone,
    String? plateNumber,
    String? fcmToken,
  }) async {
    final docRef = _firestore.collection(usersCollection).doc(firebaseUser.uid);

    Map<String, dynamic>? existingData;
    try {
      final existingSnap = await docRef.get();
      if (existingSnap.exists) {
        existingData = existingSnap.data();
      }
    } catch (_) {
      // Proceed with best-effort merge if pre-read fails offline.
    }

    final normalizedEmail = (firebaseUser.email ?? '').trim().toLowerCase();
    final isOwnerAccount = AppConfig.isOwnerEmail(normalizedEmail);
    final directoryRole = isOwnerAccount
        ? 'owner'
        : (firebaseUser.isAnonymous ? 'guest' : 'user');

    final resolvedName = _firstNonEmpty(<String?>[
          displayName,
          firebaseUser.displayName,
          existingData?['displayName']?.toString(),
          existingData?['fullName']?.toString(),
        ]) ??
        (firebaseUser.isAnonymous
            ? 'Guest'
            : (normalizedEmail.isNotEmpty
                ? normalizedEmail.split('@').first
                : 'Parq Driver'));

    final resolvedPhoto = _firstNonEmpty(<String?>[
          photoUrl,
          firebaseUser.photoURL,
          existingData?['photoUrl']?.toString(),
        ]) ??
        '';

    final existingCreatedAt = existingData?['createdAt'];
    final nowUtc = DateTime.now().toUtc();

    final payload = <String, dynamic>{
      'uid': firebaseUser.uid,
      'displayName': resolvedName,
      'fullName': resolvedName,
      'email': normalizedEmail,
      'photoUrl': resolvedPhoto,
      'role': directoryRole,
      'isOnline': true,
      'lastActiveAt': FieldValue.serverTimestamp(),
    };

    if (existingCreatedAt == null) {
      payload['createdAt'] = FieldValue.serverTimestamp();
    }
    if (phone != null && phone.trim().isNotEmpty) {
      payload['phone'] = phone.trim();
    }
    if (plateNumber != null && plateNumber.trim().isNotEmpty) {
      payload['plateNumber'] = plateNumber.trim().toUpperCase();
    }
    if (fcmToken != null && fcmToken.trim().isNotEmpty) {
      payload['fcmToken'] = fcmToken.trim();
    }

    try {
      await docRef.set(payload, SetOptions(merge: true));
      _lastPresenceOnline = true;
      _lastPresenceWriteAt = DateTime.now();
    } catch (_) {
      // Do not block sign-in if Firestore directory sync is temporarily offline.
    }

    final resolvedPhone = phone?.trim().isNotEmpty == true
        ? phone!.trim()
        : (existingData?['phone']?.toString() ?? '');
    final resolvedPlate = plateNumber?.trim().isNotEmpty == true
        ? plateNumber!.trim().toUpperCase()
        : (existingData?['plateNumber']?.toString() ?? '');
    final resolvedFcm = fcmToken?.trim().isNotEmpty == true
        ? fcmToken!.trim()
        : existingData?['fcmToken']?.toString();

    return UserModel(
      uid: firebaseUser.uid,
      fullName: resolvedName,
      email: normalizedEmail,
      phone: resolvedPhone,
      plateNumber: resolvedPlate,
      role: UserRole.driver,
      fcmToken: resolvedFcm,
      photoUrl: resolvedPhoto.isEmpty ? null : resolvedPhoto,
      isOnline: true,
      lastActiveAt: nowUtc,
      directoryRole: directoryRole,
      createdAt: _parseExistingTimestamp(existingCreatedAt) ?? nowUtc,
    );
  }

  /// Signs in an existing user with Email/Password and updates their Firestore
  /// directory profile and presence.
  Future<UserModel?> signIn({
    required String email,
    required String password,
  }) async {
    final credential = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    final firebaseUser = credential.user;
    if (firebaseUser == null) {
      return null;
    }

    final refreshedToken = await _tryGetFcmToken();
    return upsertUserDirectoryProfile(
      firebaseUser,
      fcmToken: refreshedToken,
    );
  }

  /// Updates editable profile fields (`fullName`, `displayName`, `phone`,
  /// `plateNumber`) on `users/{uid}` in Firestore using `SetOptions(merge: true)`
  /// while honoring existing `createdAt` and role restrictions.
  Future<void> updateUserProfileFields({
    required String uid,
    String? fullName,
    String? phone,
    String? plateNumber,
  }) async {
    final targetUid = uid.trim();
    if (targetUid.isEmpty) {
      return;
    }
    final payload = <String, dynamic>{
      'lastActiveAt': FieldValue.serverTimestamp(),
    };
    if (fullName != null) {
      final cleanName = fullName.trim();
      if (cleanName.isNotEmpty) {
        final capped =
            cleanName.length > 120 ? cleanName.substring(0, 120) : cleanName;
        payload['fullName'] = capped;
        payload['displayName'] = capped;
      }
    }
    if (phone != null) {
      final cleanPhone = phone.trim();
      payload['phone'] =
          cleanPhone.length > 40 ? cleanPhone.substring(0, 40) : cleanPhone;
    }
    if (plateNumber != null) {
      final cleanPlate = plateNumber.trim().toUpperCase();
      payload['plateNumber'] =
          cleanPlate.length > 24 ? cleanPlate.substring(0, 24) : cleanPlate;
    }
    await _firestore
        .collection(usersCollection)
        .doc(targetUid)
        .set(payload, SetOptions(merge: true));
  }

  /// Updates the signed-in user's online presence and `lastActiveAt` heartbeat
  /// in Firestore, throttled to prevent write spam during lifecycle events.
  Future<void> updatePresence({
    required bool isOnline,
    String? uid,
    bool force = false,
  }) async {
    final targetUid = uid ?? _safeCurrentUserUid();
    if (targetUid == null || targetUid.isEmpty) {
      return;
    }

    final now = DateTime.now();
    if (!force &&
        _lastPresenceOnline == isOnline &&
        _lastPresenceWriteAt != null &&
        now.difference(_lastPresenceWriteAt!) < _presenceWriteCooldown) {
      return;
    }

    try {
      await _firestore.collection(usersCollection).doc(targetUid).set(
        <String, dynamic>{
          'isOnline': isOnline,
          'lastActiveAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      _lastPresenceOnline = isOnline;
      _lastPresenceWriteAt = now;
    } catch (_) {
      // Gracefully ignore offline/permission failures for presence heartbeats.
    }
  }

  /// Signs out the current user from Firebase Authentication and Google Sign-In,
  /// marking presence offline best-effort first.
  Future<void> signOut() async {
    await updatePresence(isOnline: false, force: true);
    await _auth.signOut();
    if (!kIsWeb && _googleSignInInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
  }

  /// Fetches a user's profile from Firestore by [uid].
  Future<UserModel?> getUserProfile(String uid) async {
    final doc = await _firestore.collection(usersCollection).doc(uid).get();
    if (!doc.exists || doc.data() == null) {
      return null;
    }
    return UserModel.fromFirestore(doc);
  }

  /// Streams real-time updates for a user's Firestore profile.
  Stream<UserModel?> streamUserProfile(String uid) {
    return _firestore.collection(usersCollection).doc(uid).snapshots().map(
      (doc) {
        if (!doc.exists || doc.data() == null) {
          return null;
        }
        return UserModel.fromFirestore(doc);
      },
    );
  }

  /// Streams the Firestore `users` directory ordered by latest activity
  /// descending without dropping legacy documents that lack `lastActiveAt`.
  Stream<List<UserModel>> streamUsersDirectory() {
    return _firestore.collection(usersCollection).snapshots().map((snapshot) {
      final users = snapshot.docs
          .map(UserModel.fromFirestore)
          .toList(growable: false);
      final sorted = List<UserModel>.from(users)
        ..sort((a, b) {
          final aStamp = a.lastActiveAt ?? a.createdAt;
          final bStamp = b.lastActiveAt ?? b.createdAt;
          return bStamp.compareTo(aStamp);
        });
      return sorted;
    });
  }

  /// Maps a [FirebaseAuthException] code to a clear localized user-facing
  /// message (`en`, `ar`, or `tr`).
  static String getReadableErrorMessage(
    FirebaseAuthException error, {
    String languageCode = 'en',
  }) {
    final isAr = languageCode == 'ar';
    final isTr = languageCode == 'tr';
    String pick(String en, String ar, String tr) {
      if (isAr) return ar;
      if (isTr) return tr;
      return en;
    }

    switch (error.code) {
      case 'email-already-in-use':
        return pick(
          'An account already exists for this email address.',
          'يوجد حساب مسجل بالفعل بهذا البريد الإلكتروني.',
          'Bu e-posta adresiyle zaten bir hesap mevcut.',
        );
      case 'invalid-email':
        return pick(
          'The email address format is invalid.',
          'صيغة البريد الإلكتروني غير صالحة.',
          'E-posta adresi biçimi geçersiz.',
        );
      case 'operation-not-allowed':
      case 'admin-restricted-operation':
        return pick(
          'This sign-in method is currently disabled in Firebase Console.',
          'طريقة تسجيل الدخول هذه معطّلة حالياً في Firebase Console.',
          'Bu giriş yöntemi Firebase Console’da şu anda devre dışı.',
        );
      case 'weak-password':
        return pick(
          'Please choose a stronger password (at least 6 characters).',
          'يرجى اختيار كلمة مرور أقوى (6 أحرف على الأقل).',
          'Lütfen daha güçlü bir şifre seçin (en az 6 karakter).',
        );
      case 'user-disabled':
        return pick(
          'This user account has been disabled.',
          'تم تعطيل حساب المستخدم هذا.',
          'Bu kullanıcı hesabı devre dışı bırakılmış.',
        );
      case 'user-not-found':
        return pick(
          'No account was found with this email address.',
          'لم يتم العثور على حساب بهذا البريد الإلكتروني.',
          'Bu e-posta adresiyle kayıtlı hesap bulunamadı.',
        );
      case 'wrong-password':
      case 'invalid-credential':
        return pick(
          'Incorrect email address or password.',
          'البريد الإلكتروني أو كلمة المرور غير صحيحة.',
          'E-posta adresi veya şifre hatalı.',
        );
      case 'popup-closed-by-user':
      case 'cancelled-popup-request':
        return pick(
          'Google sign-in popup was closed before completing.',
          'تم إغلاق نافذة تسجيل الدخول بحساب Google قبل الإكمال.',
          'Google giriş penceresi tamamlanmadan kapatıldı.',
        );
      case 'missing-google-id-token':
        return pick(
          'Google Sign-In did not return a valid ID token.',
          'لم يُرجع تسجيل الدخول بحساب Google رمز تعريف صالح.',
          'Google ile giriş geçerli bir kimlik belirteci döndürmedi.',
        );
      case 'too-many-requests':
        return pick(
          'Too many attempts. Please wait a moment and try again.',
          'محاولات كثيرة جداً. يرجى الانتظار قليلاً ثم المحاولة مرة أخرى.',
          'Çok fazla deneme yapıldı. Lütfen biraz bekleyip tekrar deneyin.',
        );
      case 'network-request-failed':
        return pick(
          'Network error. Please check your internet connection.',
          'خطأ في الشبكة. يرجى التحقق من اتصالك بالإنترنت.',
          'Ağ hatası. Lütfen internet bağlantınızı kontrol edin.',
        );
      default:
        return error.message ??
            pick(
              'An unexpected authentication error occurred.',
              'حدث خطأ غير متوقع أثناء المصادقة.',
              'Beklenmeyen bir kimlik doğrulama hatası oluştu.',
            );
    }
  }

  String? _safeCurrentUserUid() {
    try {
      return _auth.currentUser?.uid;
    } catch (_) {
      return null;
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

  static DateTime? _parseExistingTimestamp(dynamic value) {
    if (value is Timestamp) return value.toDate().toUtc();
    if (value is DateTime) return value.toUtc();
    if (value is String) return DateTime.tryParse(value)?.toUtc();
    return null;
  }

  Future<String?> _tryGetFcmToken() async {
    StreamSubscription<String>? subscription;
    try {
      final completer = Completer<String?>();
      subscription = _messaging.onRegistered.listen(
        (token) {
          if (!completer.isCompleted) {
            completer.complete(token);
          }
        },
        onError: (_) {
          if (!completer.isCompleted) {
            completer.complete(null);
          }
        },
      );
      await _messaging.register();
      return await completer.future.timeout(
        const Duration(seconds: 3),
        onTimeout: () => null,
      );
    } catch (_) {
      return null;
    } finally {
      await subscription?.cancel();
    }
  }
}
