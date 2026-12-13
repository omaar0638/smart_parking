import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../models/user_model.dart';

/// Handles Firebase Authentication and user profile management in Firestore.
class AuthService {
  /// Firestore collection name storing user profiles.
  static const String usersCollection = 'users';

  final FirebaseAuth? _injectedAuth;
  final FirebaseFirestore? _injectedFirestore;
  final FirebaseMessaging? _injectedMessaging;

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

  /// Registers a new user with Firebase Auth and creates their Firestore profile.
  Future<UserModel> signUp({
    required String email,
    required String password,
    required String fullName,
    required String phone,
    required String plateNumber,
    UserRole role = UserRole.driver,
  }) async {
    final trimmedEmail = email.trim();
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
    final userModel = UserModel(
      uid: firebaseUser.uid,
      fullName: trimmedName,
      email: trimmedEmail,
      phone: trimmedPhone,
      plateNumber: normalizedPlate,
      role: role,
      fcmToken: fcmToken,
      createdAt: DateTime.now().toUtc(),
    );

    await createUserProfile(userModel);
    return userModel;
  }

  /// Creates or merges a user profile document in the Firestore `users` collection.
  Future<void> createUserProfile(UserModel user) async {
    await _firestore
        .collection(usersCollection)
        .doc(user.uid)
        .set(user.toMap(), SetOptions(merge: true));
  }

  /// Signs in an existing user and returns their Firestore [UserModel] profile.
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

    final profile = await getUserProfile(firebaseUser.uid);
    if (profile == null) {
      return null;
    }

    final refreshedToken = await _tryGetFcmToken();
    if (refreshedToken != null && refreshedToken != profile.fcmToken) {
      await _firestore
          .collection(usersCollection)
          .doc(firebaseUser.uid)
          .update(<String, dynamic>{'fcmToken': refreshedToken});
      return profile.copyWith(fcmToken: refreshedToken);
    }

    return profile;
  }

  /// Signs out the current user from Firebase Authentication.
  Future<void> signOut() async {
    await _auth.signOut();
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

  /// Maps a [FirebaseAuthException] code to a clear English user-facing message.
  static String getReadableErrorMessage(FirebaseAuthException error) {
    switch (error.code) {
      case 'email-already-in-use':
        return 'An account already exists for this email address.';
      case 'invalid-email':
        return 'The email address format is invalid.';
      case 'operation-not-allowed':
        return 'Email and password sign-in is not enabled for this project.';
      case 'weak-password':
        return 'Please choose a stronger password (at least 6 characters).';
      case 'user-disabled':
        return 'This user account has been disabled.';
      case 'user-not-found':
        return 'No account was found with this email address.';
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect email address or password.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      case 'network-request-failed':
        return 'Network error. Please check your internet connection.';
      default:
        return error.message ?? 'An unexpected authentication error occurred.';
    }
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
