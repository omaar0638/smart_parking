import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'core/app_localizations.dart';
import 'core/app_state_controller.dart';
import 'firebase_options.dart';
import 'models/user_model.dart';
import 'screens/auth/login_screen.dart';
import 'screens/home/main_shell_screen.dart';
import 'screens/manager/manager_dashboard_screen.dart';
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

  runApp(
    SmartParkingApp(
      firebaseInitialized: firebaseInitialized,
      initializationError: initializationError,
      persistPreferences: true,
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

  /// Creates the root [SmartParkingApp] widget.
  const SmartParkingApp({
    super.key,
    this.firebaseInitialized = false,
    this.initializationError,
    this.enableNativeMapView = true,
    this.persistPreferences = false,
  });

  @override
  State<SmartParkingApp> createState() => _SmartParkingAppState();
}

class _SmartParkingAppState extends State<SmartParkingApp> {
  late final AppStateController _appStateController;

  @override
  void initState() {
    super.initState();
    _appStateController = AppStateController(
      persistToStorage: widget.persistPreferences,
    );
  }

  @override
  void dispose() {
    _appStateController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasActiveFirebaseApp =
        widget.firebaseInitialized && Firebase.apps.isNotEmpty;

    return AppStateScope(
      controller: _appStateController,
      child: ListenableBuilder(
        listenable: _appStateController,
        builder: (context, _) {
          final l10n = AppLocalizations(_appStateController.languageCode);
          return MaterialApp(
            title: l10n.t('appTitle'),
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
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
            home: SplashScreen(
              nextScreen: AuthRoutingGate(
                firebaseAvailable: hasActiveFirebaseApp,
                enableNativeMapView: widget.enableNativeMapView,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Listens to Firebase Authentication state changes or manages a local preview session
/// when native Firebase configuration is not present yet.
class AuthRoutingGate extends StatefulWidget {
  /// Whether a live [FirebaseApp] instance is initialized.
  final bool firebaseAvailable;

  /// Optional injected [AuthService] instance.
  final AuthService? authService;

  /// Whether map views should mount the native GoogleMap platform widget.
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

class _AuthRoutingGateState extends State<AuthRoutingGate> {
  UserModel? _previewSessionUser;
  bool? _managerViewOverride;

  AuthService get _authService => widget.authService ?? AuthService();

  bool _isAdminUser(UserModel? profile, {String? fallbackEmail}) {
    if (profile?.role == UserRole.admin) {
      return true;
    }
    return LoginScreen.isAdminEmail(profile?.email ?? fallbackEmail);
  }

  Widget _buildRoleDestination({
    required bool firebaseAvailable,
    UserModel? userProfile,
    String? fallbackEmail,
    VoidCallback? onSignedOut,
  }) {
    final showManager = _managerViewOverride ??
        _isAdminUser(userProfile, fallbackEmail: fallbackEmail);
    if (showManager) {
      return ManagerDashboardScreen(
        authService: firebaseAvailable ? _authService : null,
        firebaseAvailable: firebaseAvailable,
        currentUserProfile: userProfile,
        onSwitchToDriverView: () {
          setState(() {
            _managerViewOverride = false;
          });
        },
        onSignedOut: onSignedOut,
      );
    }
    return MainShellScreen(
      authService: firebaseAvailable ? _authService : null,
      firebaseAvailable: firebaseAvailable,
      currentUserProfile: userProfile,
      enableNativeMapView: widget.enableNativeMapView,
      onOpenManagerDashboard: () {
        setState(() {
          _managerViewOverride = true;
        });
      },
      onSignedOut: onSignedOut,
    );
  }

  UserModel _defaultPreviewUser() {
    return UserModel(
      uid: 'preview_driver_01',
      fullName: 'Preview Driver',
      email: 'driver.preview@smartparking.app',
      phone: '+1 555 0142',
      plateNumber: '34SPM101',
      role: UserRole.driver,
      createdAt: DateTime.now().toUtc(),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_previewSessionUser != null) {
      return _buildRoleDestination(
        firebaseAvailable: widget.firebaseAvailable,
        userProfile: _previewSessionUser,
        fallbackEmail: _previewSessionUser?.email,
        onSignedOut: () {
          setState(() {
            _previewSessionUser = null;
            _managerViewOverride = null;
          });
        },
      );
    }

    if (!widget.firebaseAvailable) {
      return LoginScreen(
        firebaseAvailable: false,
        onSignedIn: (previewUser) {
          setState(() {
            _managerViewOverride = null;
            _previewSessionUser = previewUser ?? _defaultPreviewUser();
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
          return LoginScreen(
            authService: _authService,
            firebaseAvailable: true,
            onSignedIn: (user) {
              if (user != null &&
                  (user.uid == 'preview_driver_01' ||
                      user.uid == 'preview_admin_01' ||
                      _isAdminUser(user))) {
                setState(() {
                  _managerViewOverride = null;
                  _previewSessionUser = user;
                });
              }
            },
          );
        }

        return FutureBuilder<UserModel?>(
          future: _authService.getUserProfile(firebaseUser.uid),
          builder: (context, profileSnapshot) {
            return _buildRoleDestination(
              firebaseAvailable: true,
              userProfile: profileSnapshot.data,
              fallbackEmail: firebaseUser.email,
              onSignedOut: () {
                setState(() {
                  _managerViewOverride = null;
                });
              },
            );
          },
        );
      },
    );
  }
}
