import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_config.dart';
import '../../core/app_localizations.dart';
import '../../core/app_state_controller.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/booking_service.dart';
import '../../services/parking_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/language_switcher.dart';
import '../manager/manager_dashboard_screen.dart';

/// Filter criteria for the Users Directory in [OwnerDashboardScreen].
enum OwnerUserFilter {
  all,
  activeNow,
  guests,
}

/// Centralized Owner Control Center providing live Users Directory telemetry,
/// active presence KPIs, filtering/search, and direct navigation to the
/// 4-module [ManagerDashboardScreen] parking operations console.
class OwnerDashboardScreen extends StatefulWidget {
  /// Optional injected [AuthService] instance.
  final AuthService? authService;

  /// Optional injected [ParkingService] forwarded to [ManagerDashboardScreen].
  final ParkingService? parkingService;

  /// Optional injected [BookingService] forwarded to [ManagerDashboardScreen].
  final BookingService? bookingService;

  /// Whether Firebase is initialized and live streams are available.
  final bool firebaseAvailable;

  /// Optional signed-in owner profile passed from the routing gate.
  final UserModel? currentUserProfile;

  /// Optional callback invoked after signing out.
  final VoidCallback? onSignedOut;

  /// Optional users stream override for deterministic tests.
  final Stream<List<UserModel>>? usersStreamOverride;

  /// Optional clock callback for deterministic 5-minute active-window evaluation.
  final DateTime Function()? nowProvider;

  /// Optional callback invoked on confirmed root double-back exit.
  final VoidCallback? onExitApp;

  /// Creates an [OwnerDashboardScreen].
  const OwnerDashboardScreen({
    super.key,
    this.authService,
    this.parkingService,
    this.bookingService,
    this.firebaseAvailable = true,
    this.currentUserProfile,
    this.onSignedOut,
    this.usersStreamOverride,
    this.nowProvider,
    this.onExitApp,
  });

  @override
  State<OwnerDashboardScreen> createState() => _OwnerDashboardScreenState();
}

class _OwnerDashboardScreenState extends State<OwnerDashboardScreen> {
  final TextEditingController _searchController = TextEditingController();

  AuthService? _ownedAuthService;
  Stream<List<UserModel>>? _usersStream;
  OwnerUserFilter _selectedFilter = OwnerUserFilter.all;
  String _searchQuery = '';
  int _streamRetryAttempt = 0;
  DateTime? _lastBackPressedAt;

  AuthService get _authService =>
      widget.authService ?? (_ownedAuthService ??= AuthService());

  bool get _hasLiveFirebase =>
      widget.firebaseAvailable && Firebase.apps.isNotEmpty;

  AuthService? get _authServiceIfAvailable =>
      (widget.authService != null || _hasLiveFirebase) ? _authService : null;

  User? get _currentFirebaseUser {
    if (widget.authService == null && !_hasLiveFirebase) {
      return null;
    }
    try {
      return _authService.currentUser;
    } catch (_) {
      return null;
    }
  }

  bool get _isAuthorizedOwner => AppConfig.isOwner(
        firebaseUser: _currentFirebaseUser,
        userProfile: widget.currentUserProfile,
      );

  DateTime get _now => (widget.nowProvider ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    if (_isAuthorizedOwner) {
      _initUsersStream();
    }
  }

  @override
  void didUpdateWidget(covariant OwnerDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isAuthorizedOwner &&
        (_usersStream == null ||
            oldWidget.usersStreamOverride != widget.usersStreamOverride ||
            oldWidget.authService != widget.authService ||
            oldWidget.firebaseAvailable != widget.firebaseAvailable ||
            oldWidget.currentUserProfile?.email !=
                widget.currentUserProfile?.email)) {
      _initUsersStream();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _initUsersStream() {
    if (!_isAuthorizedOwner) {
      _usersStream = null;
      return;
    }
    if (widget.usersStreamOverride != null) {
      _usersStream = widget.usersStreamOverride;
      return;
    }
    if (widget.authService != null || _hasLiveFirebase) {
      _usersStream = _authService.streamUsersDirectory();
      return;
    }
    final fallbackUsers = widget.currentUserProfile != null
        ? <UserModel>[widget.currentUserProfile!]
        : const <UserModel>[];
    _usersStream = Stream<List<UserModel>>.value(fallbackUsers);
  }

  void _retryUsersStream() {
    if (!_isAuthorizedOwner) {
      return;
    }
    setState(() {
      _streamRetryAttempt++;
      _initUsersStream();
    });
  }

  void _openManagerOperations() {
    if (!_isAuthorizedOwner) {
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ManagerDashboardScreen(
          authService: _authServiceIfAvailable,
          parkingService: widget.parkingService,
          bookingService: widget.bookingService,
          firebaseAvailable: widget.firebaseAvailable,
          currentUserProfile: widget.currentUserProfile,
          onSignedOut: widget.onSignedOut,
          onExitApp: widget.onExitApp,
        ),
      ),
    );
  }

  Future<void> _handleSignOut() async {
    if (widget.authService != null || _hasLiveFirebase) {
      try {
        await _authService.signOut();
      } catch (_) {}
    }
    if (!mounted) {
      return;
    }
    AppStateScope.maybeOf(context)?.resetUserSession();
    widget.onSignedOut?.call();
  }

  void _handleBackPress(bool didPop, Object? result) {
    if (didPop) {
      return;
    }

    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }

    if (_searchController.text.isNotEmpty) {
      FocusScope.of(context).unfocus();
      _searchController.clear();
      setState(() {
        _searchQuery = '';
      });
      return;
    }

    final now = _now;
    final previous = _lastBackPressedAt;
    if (previous != null && now.difference(previous) <= const Duration(seconds: 2)) {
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

  bool _isGuestUser(UserModel user) {
    return user.directoryRole?.trim().toLowerCase() == 'guest' ||
        user.email.trim().isEmpty;
  }

  String _resolvedDirectoryRole(UserModel user) {
    if (AppConfig.isOwnerEmail(user.email)) {
      return 'owner';
    }
    if (_isGuestUser(user)) {
      return 'guest';
    }
    return 'user';
  }

  List<UserModel> _applyFilters(List<UserModel> users, DateTime now) {
    final query = _searchQuery.trim().toLowerCase();

    return users.where((user) {
      switch (_selectedFilter) {
        case OwnerUserFilter.activeNow:
          if (!AppConfig.isActiveNow(user.lastActiveAt, referenceTime: now)) {
            return false;
          }
        case OwnerUserFilter.guests:
          if (!_isGuestUser(user)) {
            return false;
          }
        case OwnerUserFilter.all:
          break;
      }

      if (query.isEmpty) {
        return true;
      }

      return user.displayName.toLowerCase().contains(query) ||
          user.email.toLowerCase().contains(query) ||
          user.uid.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final appState = AppStateScope.maybeOf(context);
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (!_isAuthorizedOwner) {
      return Directionality(
        textDirection: l10n.textDirection,
        child: Scaffold(
          key: const Key('owner_unauthorized_view'),
          appBar: AppBar(
            title: Text(l10n.t('ownerDashboardTitle')),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.lock_outline_rounded,
                      size: 48,
                      color: AppTheme.parqOccupiedColor,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      l10n.t('ownerAccessDeniedTitle'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.t('ownerAccessDeniedBody'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                    if (Navigator.of(context).canPop()) ...[
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.arrow_back_rounded),
                        label: Text(l10n.t('back')),
                      ),
                    ] else if (widget.onSignedOut != null) ...[
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: _handleSignOut,
                        icon: const Icon(Icons.logout_rounded),
                        label: Text(l10n.t('signOut')),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Directionality(
      textDirection: l10n.textDirection,
      child: PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: _handleBackPress,
        child: Scaffold(
          appBar: AppBar(
            titleSpacing: 16,
            title: Text(
              l10n.t('adminTitle'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
            actions: [
              IconButton(
                key: const Key('open_manager_operations_button'),
                tooltip: l10n.t('parkingOperations'),
                onPressed: _openManagerOperations,
                icon: const Icon(Icons.analytics_outlined, size: 21),
              ),
              if (appState != null)
                IconButton(
                  key: const Key('owner_theme_toggle'),
                  tooltip: isDark
                      ? l10n.t('lightModeTooltip')
                      : l10n.t('darkModeTooltip'),
                  onPressed: () => appState.setThemeMode(
                    isDark ? ThemeMode.light : ThemeMode.dark,
                  ),
                  icon: Icon(
                    isDark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    size: 20,
                  ),
                ),
              if (appState != null)
                const LanguageMenuButton(
                  buttonKey: Key('owner_language_toggle'),
                  itemKeyPrefix: 'owner_lang',
                  pillStyle: false,
                ),
              IconButton(
                key: const Key('owner_sign_out_button'),
                tooltip: l10n.t('signOut'),
                onPressed: _handleSignOut,
                icon: const Icon(Icons.logout_rounded, size: 20),
              ),
            ],
          ),
          body: SafeArea(
            child: StreamBuilder<List<UserModel>>(
              key: ValueKey<int>(_streamRetryAttempt),
              stream: _usersStream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return Center(
                    key: const Key('owner_users_loading'),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 12),
                        Text(l10n.t('loadingUsers')),
                      ],
                    ),
                  );
                }

                if (snapshot.hasError && !snapshot.hasData) {
                  return Center(
                    key: const Key('owner_users_error'),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.cloud_off_rounded,
                              size: 44,
                              color: AppTheme.parqOccupiedColor,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              l10n.t('usersLoadErrorTitle'),
                              textAlign: TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              l10n.t('usersLoadErrorBody'),
                              textAlign: TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              key: const Key('owner_users_retry_button'),
                              onPressed: _retryUsersStream,
                              icon: const Icon(Icons.refresh_rounded),
                              label: Text(l10n.t('retry')),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }

                final allUsers = snapshot.data ?? const <UserModel>[];
                final now = _now;
                final activeCount = allUsers
                    .where(
                      (u) =>
                          AppConfig.isActiveNow(u.lastActiveAt, referenceTime: now),
                    )
                    .length;
                final guestCount = allUsers.where(_isGuestUser).length;
                final filteredUsers = _applyFilters(allUsers, now);

                final hairline = AppTheme.hairlineColor(
                  Theme.of(context).brightness,
                );

                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  children: [
                    _OperationsConsoleCard(
                      title: l10n.t('operationsConsole'),
                      subtitle: l10n.t('ownerDashboardTitle'),
                      buttonLabel: l10n.t('openOperations'),
                      onOpen: _openManagerOperations,
                    ),
                    const SizedBox(height: 12),
                    Container(
                      decoration: BoxDecoration(
                        color: colorScheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: hairline, width: 1),
                      ),
                      child: IntrinsicHeight(
                        child: Row(
                          children: [
                            Expanded(
                              child: _OwnerKpiColumn(
                                key: const Key('owner_kpi_total_users'),
                                label: l10n.t('kpiUsersShort'),
                                value: '${allUsers.length}',
                                dotColor: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            VerticalDivider(
                              width: 1,
                              thickness: 1,
                              color: hairline,
                            ),
                            Expanded(
                              child: _OwnerKpiColumn(
                                key: const Key('owner_kpi_active_now'),
                                label: l10n.t('kpiOnlineShort'),
                                value: '$activeCount',
                                dotColor: AppTheme.parqVacantColor,
                              ),
                            ),
                            VerticalDivider(
                              width: 1,
                              thickness: 1,
                              color: hairline,
                            ),
                            Expanded(
                              child: _OwnerKpiColumn(
                                key: const Key('owner_kpi_guests'),
                                label: l10n.t('kpiGuestsShort'),
                                value: '$guestCount',
                                dotColor: AppTheme.parqReservedColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('owner_user_search_field'),
                      controller: _searchController,
                      onChanged: (value) {
                        setState(() {
                          _searchQuery = value;
                        });
                      },
                      decoration: InputDecoration(
                        hintText: l10n.t('searchUsersHint'),
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                key: const Key('owner_user_search_clear'),
                                tooltip: l10n.t('clearSearch'),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() {
                                    _searchQuery = '';
                                  });
                                },
                                icon: const Icon(Icons.close_rounded, size: 18),
                              )
                            : null,
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: hairline, width: 1),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _UnderlineFilterTab(
                              key: const Key('owner_filter_all'),
                              label: l10n.t('filterAllUsers'),
                              selected: _selectedFilter == OwnerUserFilter.all,
                              onTap: () => setState(
                                () => _selectedFilter = OwnerUserFilter.all,
                              ),
                            ),
                          ),
                          Expanded(
                            child: _UnderlineFilterTab(
                              key: const Key('owner_filter_active'),
                              label: l10n.t('filterActiveNow'),
                              selected:
                                  _selectedFilter == OwnerUserFilter.activeNow,
                              onTap: () => setState(
                                () =>
                                    _selectedFilter = OwnerUserFilter.activeNow,
                              ),
                            ),
                          ),
                          Expanded(
                            child: _UnderlineFilterTab(
                              key: const Key('owner_filter_guests'),
                              label: l10n.t('filterGuests'),
                              selected:
                                  _selectedFilter == OwnerUserFilter.guests,
                              onTap: () => setState(
                                () => _selectedFilter = OwnerUserFilter.guests,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (filteredUsers.isEmpty)
                      Center(
                        key: const Key('owner_users_empty'),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 40,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.people_outline_rounded,
                                size: 40,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                allUsers.isEmpty
                                    ? l10n.t('noUsersYet')
                                    : l10n.t('noUsersFound'),
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      Container(
                        decoration: BoxDecoration(
                          color: colorScheme.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: hairline, width: 1),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: filteredUsers.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 1,
                            thickness: 1,
                            color: hairline,
                          ),
                          itemBuilder: (context, index) {
                            final user = filteredUsers[index];
                            final roleKey = _resolvedDirectoryRole(user);
                            final isActiveNow = AppConfig.isActiveNow(
                              user.lastActiveAt,
                              referenceTime: now,
                            );
                            return _UserDirectoryTile(
                              user: user,
                              roleKey: roleKey,
                              isGuest: roleKey == 'guest',
                              isActiveNow: isActiveNow,
                              relativeTime: l10n.formatRelativeTime(
                                user.lastActiveAt,
                                now: now,
                              ),
                              l10n: l10n,
                            );
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _OperationsConsoleCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String buttonLabel;
  final VoidCallback onOpen;

  const _OperationsConsoleCard({
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final colorScheme = Theme.of(context).colorScheme;
    final hairline = AppTheme.hairlineColor(brightness);
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: hairline, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: hairline),
              ),
              child: Icon(
                Icons.dashboard_customize_rounded,
                size: 19,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              key: const Key('owner_operations_banner_button'),
              onPressed: onOpen,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              ),
              child: Text(buttonLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class _OwnerKpiColumn extends StatelessWidget {
  final String label;
  final String value;
  final Color dotColor;

  const _OwnerKpiColumn({
    super.key,
    required this.label,
    required this.value,
    required this.dotColor,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: FittedBox(
                  alignment: AlignmentDirectional.centerStart,
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: AppTheme.monoStyle(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class _UnderlineFilterTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _UnderlineFilterTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? AppTheme.availableColor : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? colorScheme.onSurface
                        : colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UserDirectoryTile extends StatelessWidget {
  final UserModel user;
  final String roleKey;
  final bool isGuest;
  final bool isActiveNow;
  final String relativeTime;
  final AppLocalizations l10n;

  const _UserDirectoryTile({
    required this.user,
    required this.roleKey,
    required this.isGuest,
    required this.isActiveNow,
    required this.relativeTime,
    required this.l10n,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final displayName = user.displayName.trim().isNotEmpty
        ? user.displayName.trim()
        : l10n.t('guestProfileName');
    final photoUrl = user.photoUrl?.trim() ?? '';
    final hasValidPhoto = photoUrl.startsWith('https://');

    final Color roleBg;
    final Color roleFg;
    final String roleLabel;
    switch (roleKey) {
      case 'owner':
        roleBg = colorScheme.primaryContainer;
        roleFg = colorScheme.onPrimaryContainer;
        roleLabel = l10n.t('roleOwner');
      case 'guest':
        roleBg = AppTheme.parqReservedColor.withAlpha(32);
        roleFg = AppTheme.parqReservedColor;
        roleLabel = l10n.t('roleGuest');
      default:
        roleBg = colorScheme.secondaryContainer;
        roleFg = colorScheme.onSecondaryContainer;
        roleLabel = l10n.t('roleUser');
    }

    return Container(
      key: Key('owner_user_row_${user.uid}'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: colorScheme.primaryContainer,
                backgroundImage: hasValidPhoto ? NetworkImage(photoUrl) : null,
                onBackgroundImageError: hasValidPhoto ? (_, _) {} : null,
                child: hasValidPhoto
                    ? null
                    : Icon(
                        isGuest
                            ? Icons.person_outline_rounded
                            : Icons.person_rounded,
                        color: colorScheme.onPrimaryContainer,
                      ),
              ),
              Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isActiveNow
                        ? AppTheme.parqVacantColor
                        : colorScheme.outline,
                    border: Border.all(color: colorScheme.surface, width: 2),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      relativeTime,
                      maxLines: 1,
                      style: AppTheme.monoStyle(
                        fontSize: 11.5,
                        color: isActiveNow
                            ? AppTheme.parqVacantColor
                            : colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: roleBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        roleLabel,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: roleFg,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isGuest ? l10n.t('guestSessionBadge') : user.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 12,
                            ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
