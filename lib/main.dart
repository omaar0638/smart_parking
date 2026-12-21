import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/app_config.dart';
import 'core/app_localizations.dart';
import 'core/app_state_controller.dart';
import 'firebase_options.dart';
import 'models/user_model.dart';
import 'screens/auth/login_screen.dart';
import 'screens/home/main_shell_screen.dart';
import 'screens/owner/owner_dashboard_screen.dart';
import 'screens/splash_screen.dart';
import 'services/auth_service.dart';
import 'widgets/app_theme.dart';

/// Entry point of the Smart Parking Management System Flutter application.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  var firebaseInitialized = false;
  String? initializationError;

  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    firebaseInitialized = true;
  } catch (error) {
    if (Firebase.apps.isNotEmpty) {
      firebaseInitialized = true;
    } else {
      initializationError = error.toString();
    }
  }

  String? savedLanguageCode;
  try {
    final prefs = await SharedPreferences.getInstance();
    savedLanguageCode = prefs.getString(AppStateController.languageCodePrefsKey);
  } catch (_) {}

  final initialLanguageCode = AppStateController.resolveInitialLanguageCode(
    savedCode: savedLanguageCode,
    deviceLocale: WidgetsBinding.instance.platformDispatcher.locale,
  );

  runApp(
    SmartParkingApp(
      firebaseInitialized: firebaseInitialized,
      initializationError: initializationError,
      persistPreferences: true,
      initialLanguageCode: initialLanguageCode,
      initialLanguagePreference: savedLanguageCode ?? 'auto',
    ),
  );
}

/// Root application widget routing users between authentication and the parking map.
class SmartParkingApp extends StatefulWidget {
  /// Indicates whether Firebase initialized successfully at startup.
  final bool firebaseInitialized;

  /// Optional startup error message when Firebase initialization fails.
  final String? initializationError;

  /// Optional flag passed down to map views for test environments without native platform views.
  final bool enableNativeMapView;

  /// Whether theme and user preferences persist to local storage.
  final bool persistPreferences;

  /// Optional resolved startup language code (`en`, `ar`, or `tr`).
  final String? initialLanguageCode;

  /// Optional stored language preference (`'auto'`, `'en'`, `'ar'`, or `'tr'`).
  final String? initialLanguagePreference;

  /// Optional injected [AuthService] for deterministic tests.
  final AuthService? authService;

  /// Creates the root [SmartParkingApp] widget.
  const SmartParkingApp({
    super.key,
    this.firebaseInitialized = false,
    this.initializationError,
    this.enableNativeMapView = true,
    this.persistPreferences = false,
    this.initialLanguageCode,
    this.initialLanguagePreference,
    this.authService,
  });

  @override
  State<SmartParkingApp> createState() => _SmartParkingAppState();
}

class _SmartParkingAppState extends State<SmartParkingApp>
    with WidgetsBindingObserver {
  late final AppStateController _appStateController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appStateController = AppStateController(
      persistToStorage: widget.persistPreferences,
      initialLanguageCode: widget.initialLanguageCode,
      initialLanguagePreference: widget.initialLanguagePreference,
    );
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    final activeLocale = (locales != null && locales.isNotEmpty)
        ? locales.first
        : WidgetsBinding.instance.platformDispatcher.locale;
    _appStateController.syncDeviceLocale(activeLocale);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _appStateController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasActiveFirebaseApp =
        widget.firebaseInitialized && Firebase.apps.isNotEmpty;

    final authGate = AuthRoutingGate(
      firebaseAvailable: hasActiveFirebaseApp,
      authService: widget.authService,
      enableNativeMapView: widget.enableNativeMapView,
    );

    return AppStateScope(
      controller: _appStateController,
      child: ListenableBuilder(
        listenable: _appStateController,
        builder: (context, _) {
          final l10n = AppLocalizations(_appStateController.languageCode);
          return MaterialApp(
            title: l10n.t('appTitle'),
            debugShowCheckedModeBanner: false,
            theme: AppTheme.themeFor(
              Brightness.light,
              languageCode: _appStateController.languageCode,
            ),
            darkTheme: AppTheme.themeFor(
              Brightness.dark,
              languageCode: _appStateController.languageCode,
            ),
            themeMode: _appStateController.themeMode,
            locale: _appStateController.locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            builder: (context, child) {
              return Directionality(
                textDirection: _appStateController.textDirection,
                child: child ?? const SizedBox.shrink(),
              );
            },
            home: ParqSplashScreen(nextScreen: authGate),
          );
        },
      ),
    );
  }
}

/// Listens to Firebase Authentication state changes, manages app-lifecycle
/// presence updates, and routes authenticated users by centralized owner check.
class AuthRoutingGate extends StatefulWidget {
  /// Whether a live [FirebaseApp] instance is initialized.
  final bool firebaseAvailable;

  /// Optional injected [AuthService] instance.
  final AuthService? authService;

  /// Whether map views should mount the native map view.
  final bool enableNativeMapView;

  /// Creates an [AuthRoutingGate].
  const AuthRoutingGate({
    super.key,
    required this.firebaseAvailable,
    this.authService,
    this.enableNativeMapView = true,
  });

  @override
  State<AuthRoutingGate> createState() => _AuthRoutingGateState();
}

class _AuthRoutingGateState extends State<AuthRoutingGate>
    with WidgetsBindingObserver {
  UserModel? _localSessionUser;
  UserModel? _localGuestUser;
  String? _syncedPresenceUid;
  String? _lastAuthUid;
  AuthService? _ownedAuthService;
  String? _profileFutureUid;
  Future<UserModel?>? _profileFuture;

  void _scheduleSessionResetIfUserChanged(String? nextUid) {
    if (_lastAuthUid == nextUid) {
      return;
    }
    final hadPreviousUser = _lastAuthUid != null;
    _lastAuthUid = nextUid;
    if (!hadPreviousUser) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      AppStateScope.maybeOf(context)?.resetUserSession();
    });
  }

  AuthService get _authService =>
      widget.authService ?? (_ownedAuthService ??= AuthService());
  bool get _hasAuthBackend =>
      widget.firebaseAvailable || widget.authService != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_hasAuthBackend) {
      return;
    }
    String? uid;
    try {
      uid = _authService.currentUser?.uid;
    } catch (_) {
      uid = null;
    }
    if (uid == null || uid.isEmpty) {
      return;
    }

    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(_authService.updatePresence(isOnline: true, uid: uid));
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        unawaited(_authService.updatePresence(isOnline: false, uid: uid));
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _syncInitialPresence(User firebaseUser) {
    if (_syncedPresenceUid == firebaseUser.uid) {
      return;
    }
    _syncedPresenceUid = firebaseUser.uid;
    unawaited(_authService.updatePresence(isOnline: true, uid: firebaseUser.uid));
  }

  Widget _buildRoleDestination({
    required bool firebaseAvailable,
    User? firebaseUser,
    UserModel? userProfile,
    String? fallbackEmail,
    VoidCallback? onSignedOut,
  }) {
    final showOwnerDashboard = AppConfig.isOwner(
      firebaseUser: firebaseUser,
      userProfile: userProfile,
      email: fallbackEmail,
    );

    if (showOwnerDashboard) {
      return OwnerDashboardScreen(
        authService: _hasAuthBackend ? _authService : null,
        firebaseAvailable: firebaseAvailable,
        currentUserProfile: userProfile,
        onSignedOut: onSignedOut,
      );
    }

    return MainShellScreen(
      key: ValueKey<String>(firebaseUser?.uid ?? userProfile?.uid ?? 'local'),
      authService: _hasAuthBackend ? _authService : null,
      firebaseAvailable: firebaseAvailable,
      currentUserProfile: userProfile,
      currentFirebaseUser: firebaseUser,
      enableNativeMapView: widget.enableNativeMapView,
      onSignedOut: onSignedOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasAuthBackend) {
      if (_localSessionUser != null) {
        return _buildRoleDestination(
          firebaseAvailable: false,
          userProfile: _localSessionUser,
          fallbackEmail: _localSessionUser?.email,
          onSignedOut: () {
            setState(() {
              _localSessionUser = null;
            });
          },
        );
      }

      return LoginScreen(
        firebaseAvailable: false,
        enableNativeMapView: widget.enableNativeMapView,
        onSignedIn: (user) {
          if (user == null) return;
          setState(() {
            _localSessionUser = user;
          });
        },
        onGuestSignedIn: (guest) {
          setState(() {
            _localSessionUser = guest;
          });
        },
      );
    }

    return StreamBuilder<User?>(
      stream: _authService.authStateChanges,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            _authService.currentUser == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final firebaseUser = snapshot.data;
        if (firebaseUser == null) {
          _scheduleSessionResetIfUserChanged(null);
          _syncedPresenceUid = null;
          _profileFutureUid = null;
          _profileFuture = null;
          if (_localGuestUser != null) {
            return MainShellScreen(
              key: ValueKey<String>(_localGuestUser!.uid),
              authService: _authService,
              firebaseAvailable: widget.firebaseAvailable,
              currentUserProfile: _localGuestUser,
              enableNativeMapView: widget.enableNativeMapView,
              onSignedOut: () {
                AppStateScope.maybeOf(context)?.resetUserSession();
                setState(() {
                  _localGuestUser = null;
                });
              },
            );
          }
          return LoginScreen(
            authService: _authService,
            firebaseAvailable: widget.firebaseAvailable,
            enableNativeMapView: widget.enableNativeMapView,
            onGuestSignedIn: (guest) {
              setState(() {
                _localGuestUser = guest;
              });
            },
          );
        }

        _localGuestUser = null;

        _scheduleSessionResetIfUserChanged(firebaseUser.uid);
        _syncInitialPresence(firebaseUser);
        if (_profileFutureUid != firebaseUser.uid || _profileFuture == null) {
          _profileFutureUid = firebaseUser.uid;
          _profileFuture = _authService.getUserProfile(firebaseUser.uid);
        }

        return FutureBuilder<UserModel?>(
          future: _profileFuture,
          builder: (context, profileSnapshot) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) {
                return;
              }
              if (_authService.currentUser?.uid != firebaseUser.uid) {
                return;
              }
              AppStateScope.maybeOf(context)?.syncFromUser(
                profileSnapshot.data,
                firebaseUser: firebaseUser,
              );
            });
            return _buildRoleDestination(
              firebaseAvailable: widget.firebaseAvailable,
              firebaseUser: firebaseUser,
              userProfile: profileSnapshot.data,
              fallbackEmail: firebaseUser.email,
              onSignedOut: () {
                AppStateScope.maybeOf(context)?.resetUserSession();
                _syncedPresenceUid = null;
                _profileFutureUid = null;
                _profileFuture = null;
                unawaited(_authService.signOut().catchError((_) {}));
                if (mounted) {
                  setState(() {
                    _localGuestUser = null;
                    _localSessionUser = null;
                  });
                }
              },
            );
          },
        );
      },
    );
  }
}
