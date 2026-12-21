import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_localizations.dart';
import '../../core/app_state_controller.dart';
import '../../models/booking_model.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/booking_service.dart';
import '../../services/parking_service.dart';
import '../../widgets/app_theme.dart';
import '../auth/login_screen.dart';
import '../my_bookings_screen.dart';
import '../settings/settings_screen.dart';
import 'map_screen.dart';

/// Exposes tab-switching and sign-in controls from [MainShellScreen] to nested navigators.
class MainShellScope extends InheritedWidget {
  /// Switches the active bottom navigation tab to [index].
  final ValueChanged<int> openTab;

  /// Optional callback routing a Guest user to the Sign In screen.
  final VoidCallback? requestSignIn;

  /// Creates a [MainShellScope].
  const MainShellScope({
    super.key,
    required this.openTab,
    this.requestSignIn,
    required super.child,
  });

  /// Returns the nearest [MainShellScope], or `null` if absent.
  static MainShellScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<MainShellScope>();
  }

  @override
  bool updateShouldNotify(covariant MainShellScope oldWidget) => false;
}

/// Persistent Material 3 3-tab navigation shell hosting:
/// 0) Map / Parking (nested navigator keeping bottom navigation visible)
/// 1) My Bookings (active and past reservations)
/// 2) Settings (profile, vehicles, payment methods, theme mode, preferences)
class MainShellScreen extends StatefulWidget {
  /// Optional injected [ParkingService] forwarded to [MapScreen] and bookings.
  final ParkingService? parkingService;

  /// Optional injected [BookingService] forwarded to [MyBookingsScreen].
  final BookingService? bookingService;

  /// Optional injected [AuthService] forwarded to [MapScreen] and [SettingsScreen].
  final AuthService? authService;

  /// Whether Firebase is initialized and available on this device.
  final bool firebaseAvailable;

  /// Optional signed-in or demo [UserModel] profile.
  final UserModel? currentUserProfile;

  /// Optional live [FirebaseAuth] user used to hydrate display name, email, and photo.
  final User? currentFirebaseUser;

  /// Optional callback invoked when the user signs out.
  final VoidCallback? onSignedOut;

  /// Controls whether the native [GoogleMap] platform widget mounts on [MapScreen].
  final bool enableNativeMapView;

  /// Optional deterministic clock callback for double-back-to-exit handling.
  final DateTime Function()? nowProvider;

  /// Optional callback invoked when the user confirms exiting from root Home.
  final VoidCallback? onExitApp;

  /// Creates a [MainShellScreen].
  const MainShellScreen({
    super.key,
    this.parkingService,
    this.bookingService,
    this.authService,
    this.firebaseAvailable = true,
    this.currentUserProfile,
    this.currentFirebaseUser,
    this.onSignedOut,
    this.enableNativeMapView = true,
    this.nowProvider,
    this.onExitApp,
  });

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  final GlobalKey<NavigatorState> _parkingNavigatorKey =
      GlobalKey<NavigatorState>();
  final MapBackController _mapBackController = MapBackController();
  int _selectedIndex = 0;
  DateTime? _lastBackPressedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      AppStateScope.maybeOf(context)?.syncFromUser(
        widget.currentUserProfile,
        firebaseUser: widget.currentFirebaseUser,
      );
    });
  }

  @override
  void didUpdateWidget(covariant MainShellScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentUserProfile?.uid != widget.currentUserProfile?.uid ||
        oldWidget.currentUserProfile?.fullName !=
            widget.currentUserProfile?.fullName ||
        oldWidget.currentUserProfile?.phone !=
            widget.currentUserProfile?.phone ||
        oldWidget.currentUserProfile?.plateNumber !=
            widget.currentUserProfile?.plateNumber ||
        oldWidget.currentFirebaseUser?.uid != widget.currentFirebaseUser?.uid ||
        oldWidget.currentFirebaseUser?.displayName !=
            widget.currentFirebaseUser?.displayName ||
        oldWidget.currentFirebaseUser?.photoURL !=
            widget.currentFirebaseUser?.photoURL) {
      AppStateScope.maybeOf(context)?.syncFromUser(
        widget.currentUserProfile,
        firebaseUser: widget.currentFirebaseUser,
      );
    }
  }

  void _onDestinationSelected(int index) {
    if (index == 0 && _selectedIndex == 0) {
      _parkingNavigatorKey.currentState?.popUntil((route) => route.isFirst);
      return;
    }
    if (index != _selectedIndex) {
      ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    }
    setState(() {
      _selectedIndex = index;
    });
  }

  void _openTab(int index) {
    if (_selectedIndex == index) {
      return;
    }
    ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    setState(() {
      _selectedIndex = index;
      _lastBackPressedAt = null;
    });
  }

  void _handleRebook(BookingModel booking) {
    _openTab(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _mapBackController.openLotForRebook(booking);
    });
  }

  void _handleBackPress(bool didPop, Object? result) {
    if (didPop) {
      return;
    }

    if (_selectedIndex == 0) {
      final nestedNavigator = _parkingNavigatorKey.currentState;
      if (nestedNavigator != null && nestedNavigator.canPop()) {
        nestedNavigator.maybePop();
        return;
      }
      if (_mapBackController.dismissActiveOverlay()) {
        return;
      }
    }

    final rootNavigator = Navigator.maybeOf(context);
    if (rootNavigator != null && rootNavigator.canPop()) {
      rootNavigator.maybePop();
      return;
    }

    if (_selectedIndex != 0) {
      setState(() {
        _selectedIndex = 0;
        _lastBackPressedAt = null;
      });
      return;
    }

    final now = (widget.nowProvider ?? DateTime.now)();
    final previous = _lastBackPressedAt;
    if (previous != null &&
        now.difference(previous) <= const Duration(seconds: 2)) {
      _lastBackPressedAt = null;
      ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
      (widget.onExitApp ?? SystemNavigator.pop)();
      return;
    }

    _lastBackPressedAt = now;
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.t('pressBackAgainToExit')),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<void> _handleRequestSignIn() async {
    _parkingNavigatorKey.currentState?.popUntil((route) => route.isFirst);
    if (widget.authService != null ||
        (widget.firebaseAvailable && Firebase.apps.isNotEmpty)) {
      try {
        await (widget.authService ?? AuthService()).signOut();
      } catch (_) {}
    }
    if (!mounted) {
      return;
    }
    AppStateScope.maybeOf(context)?.resetUserSession();
    if (widget.onSignedOut != null) {
      widget.onSignedOut!.call();
      return;
    }
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => LoginScreen(
          authService: widget.authService,
          firebaseAvailable: widget.firebaseAvailable,
          enableNativeMapView: widget.enableNativeMapView,
        ),
      ),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final l10n = AppLocalizations.of(context);
    final activeBookingCount = appState.activeBookings.length;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final navTopBorder = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : AppTheme.lightHairline;
    final navBg = isDark ? const Color(0xFF0B0C12) : AppTheme.lightSurface;

    return MainShellScope(
      openTab: _openTab,
      requestSignIn: _handleRequestSignIn,
      child: PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: _handleBackPress,
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          body: IndexedStack(
            index: _selectedIndex,
            children: <Widget>[
              Navigator(
                key: _parkingNavigatorKey,
                onGenerateRoute: (settings) => MaterialPageRoute<void>(
                  settings: settings,
                  builder: (context) => MapScreen(
                    parkingService: widget.parkingService,
                    authService: widget.authService,
                    firebaseAvailable: widget.firebaseAvailable,
                    currentUserProfile: widget.currentUserProfile,
                    onSignedOut: _handleRequestSignIn,
                    onOpenBookings: () => _openTab(1),
                    onOpenSettings: () => _openTab(2),
                    enableNativeMapView: widget.enableNativeMapView,
                    backController: _mapBackController,
                  ),
                ),
              ),
              MyBookingsScreen(
                embeddedInTab: false,
                initialUserId: widget.currentFirebaseUser?.uid,
                bookingService: widget.bookingService,
                parkingService: widget.parkingService,
                firebaseAvailable: widget.firebaseAvailable,
                onBrowseParking: () => _openTab(0),
                onRebook: _handleRebook,
              ),
              SettingsScreen(
                authService: widget.authService,
                parkingService: widget.parkingService,
                bookingService: widget.bookingService,
                firebaseAvailable: widget.firebaseAvailable,
                currentUserProfile: widget.currentUserProfile,
                onSignedOut: _handleRequestSignIn,
              ),
            ],
          ),
          bottomNavigationBar: DecoratedBox(
            decoration: BoxDecoration(
              color: navBg,
              border: Border(
                top: BorderSide(color: navTopBorder, width: 1),
              ),
            ),
            child: NavigationBar(
              key: const Key('main_bottom_navigation'),
              selectedIndex: _selectedIndex,
              onDestinationSelected: _onDestinationSelected,
              destinations: <NavigationDestination>[
                NavigationDestination(
                  icon: const Icon(Icons.explore_outlined),
                  selectedIcon: const Icon(Icons.explore_rounded),
                  label: l10n.t('navMap'),
                ),
                NavigationDestination(
                  icon: activeBookingCount > 0
                      ? Badge.count(
                          count: activeBookingCount,
                          backgroundColor: AppTheme.availableColor,
                          textColor: const Color(0xFF060A0B),
                          child: const Icon(Icons.confirmation_number_outlined),
                        )
                      : const Icon(Icons.confirmation_number_outlined),
                  selectedIcon: activeBookingCount > 0
                      ? Badge.count(
                          count: activeBookingCount,
                          backgroundColor: AppTheme.availableColor,
                          textColor: const Color(0xFF060A0B),
                          child: const Icon(Icons.confirmation_number_rounded),
                        )
                      : const Icon(Icons.confirmation_number_rounded),
                  label: l10n.t('navBookings'),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.settings_outlined),
                  selectedIcon: const Icon(Icons.settings_rounded),
                  label: l10n.t('navSettings'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
