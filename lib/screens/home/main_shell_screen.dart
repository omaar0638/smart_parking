import 'package:flutter/material.dart';

import '../../core/app_localizations.dart';
import '../../core/app_state_controller.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/booking_service.dart';
import '../../services/parking_service.dart';
import '../my_bookings_screen.dart';
import '../settings/settings_screen.dart';
import 'map_screen.dart';

/// Exposes tab-switching controls from [MainShellScreen] to nested navigators.
class MainShellScope extends InheritedWidget {
  /// Switches the active bottom navigation tab to [index].
  final ValueChanged<int> openTab;

  /// Creates a [MainShellScope].
  const MainShellScope({
    super.key,
    required this.openTab,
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

  /// Optional callback invoked when the user signs out.
  final VoidCallback? onSignedOut;

  /// Optional callback to switch directly into [ManagerDashboardScreen] during demos.
  final VoidCallback? onOpenManagerDashboard;

  /// Controls whether the native [GoogleMap] platform widget mounts on [MapScreen].
  final bool enableNativeMapView;

  /// Creates a [MainShellScreen].
  const MainShellScreen({
    super.key,
    this.parkingService,
    this.bookingService,
    this.authService,
    this.firebaseAvailable = true,
    this.currentUserProfile,
    this.onSignedOut,
    this.onOpenManagerDashboard,
    this.enableNativeMapView = true,
  });

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  final GlobalKey<NavigatorState> _parkingNavigatorKey =
      GlobalKey<NavigatorState>();
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      AppStateScope.maybeOf(context)?.syncFromUser(widget.currentUserProfile);
    });
  }

  @override
  void didUpdateWidget(covariant MainShellScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentUserProfile?.uid != widget.currentUserProfile?.uid) {
      AppStateScope.maybeOf(context)?.syncFromUser(widget.currentUserProfile);
    }
  }

  void _onDestinationSelected(int index) {
    if (index == 0 && _selectedIndex == 0) {
      _parkingNavigatorKey.currentState?.popUntil((route) => route.isFirst);
      return;
    }
    setState(() {
      _selectedIndex = index;
    });
  }

  void _openTab(int index) {
    if (_selectedIndex == index) {
      return;
    }
    setState(() {
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final l10n = AppLocalizations.of(context);
    final activeBookingCount = appState.activeBookings.length;

    return MainShellScope(
      openTab: _openTab,
      child: PopScope<Object?>(
        canPop: _selectedIndex != 0 ||
            !(_parkingNavigatorKey.currentState?.canPop() ?? false),
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && _selectedIndex == 0) {
            _parkingNavigatorKey.currentState?.maybePop();
          }
        },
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
                    onSignedOut: widget.onSignedOut,
                    onOpenBookings: () => _openTab(1),
                    onOpenSettings: () => _openTab(2),
                    enableNativeMapView: widget.enableNativeMapView,
                  ),
                ),
              ),
              MyBookingsScreen(
                embeddedInTab: false,
                bookingService: widget.bookingService,
                parkingService: widget.parkingService,
                firebaseAvailable: widget.firebaseAvailable,
                onBrowseParking: () => _openTab(0),
              ),
              SettingsScreen(
                authService: widget.authService,
                firebaseAvailable: widget.firebaseAvailable,
                onSignedOut: widget.onSignedOut,
                onOpenManagerDashboard: widget.onOpenManagerDashboard,
              ),
            ],
          ),
        bottomNavigationBar: NavigationBar(
          key: const Key('main_bottom_navigation'),
          selectedIndex: _selectedIndex,
          onDestinationSelected: _onDestinationSelected,
          destinations: <NavigationDestination>[
            NavigationDestination(
              icon: const Icon(Icons.map_outlined),
              selectedIcon: const Icon(Icons.map_rounded),
              label: l10n.t('navMap'),
            ),
            NavigationDestination(
              icon: activeBookingCount > 0
                  ? Badge.count(
                      count: activeBookingCount,
                      child: const Icon(Icons.confirmation_number_outlined),
                    )
                  : const Icon(Icons.confirmation_number_outlined),
              selectedIcon: activeBookingCount > 0
                  ? Badge.count(
                      count: activeBookingCount,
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
    );
  }
}
