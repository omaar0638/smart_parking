import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/app_config.dart';
import '../../core/app_localizations.dart';
import '../../core/app_state_controller.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/booking_service.dart';
import '../../services/parking_service.dart';
import '../../widgets/app_theme.dart';
import '../auth/login_screen.dart';
import '../home/main_shell_screen.dart';
import '../owner/owner_dashboard_screen.dart';

/// Account & Settings hub managing driver profile, saved vehicles, payment
/// methods, app-wide [ThemeMode], notification/language preferences, and sign-out.
class SettingsScreen extends StatefulWidget {
  /// Optional injected [AuthService] used when signing out of Firebase Auth.
  final AuthService? authService;

  /// Optional injected [ParkingService] forwarded to [OwnerDashboardScreen].
  final ParkingService? parkingService;

  /// Optional injected [BookingService] forwarded to [OwnerDashboardScreen].
  final BookingService? bookingService;

  /// Whether Firebase is initialized and available on this device.
  final bool firebaseAvailable;

  /// Optional signed-in user profile used for centralized owner verification.
  final UserModel? currentUserProfile;

  /// Callback invoked after the user confirms logging out or Guest taps Sign In.
  final VoidCallback? onSignedOut;

  /// Optional cross-platform avatar picker override (used for deterministic tests).
  final Future<Uint8List?> Function()? avatarPicker;

  /// Creates a [SettingsScreen].
  const SettingsScreen({
    super.key,
    this.authService,
    this.parkingService,
    this.bookingService,
    this.firebaseAvailable = true,
    this.currentUserProfile,
    this.onSignedOut,
    this.avatarPicker,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AuthService? _ownedAuthService;

  AuthService get _authService =>
      widget.authService ?? (_ownedAuthService ??= AuthService());

  bool get _hasLiveFirebase =>
      widget.firebaseAvailable && Firebase.apps.isNotEmpty;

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

  bool get _isOwnerUser => AppConfig.isOwner(
        firebaseUser: _currentFirebaseUser,
        userProfile: widget.currentUserProfile,
      );

  void _openOwnerDashboard() {
    if (!_isOwnerUser) {
      return;
    }
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => OwnerDashboardScreen(
          authService: (widget.authService != null || _hasLiveFirebase)
              ? _authService
              : null,
          parkingService: widget.parkingService,
          bookingService: widget.bookingService,
          firebaseAvailable: widget.firebaseAvailable,
          currentUserProfile: widget.currentUserProfile,
          onSignedOut: widget.onSignedOut,
        ),
      ),
    );
  }

  void _showSnackBar(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<Uint8List?> _pickAvatarBytes() async {
    final override = widget.avatarPicker;
    if (override != null) {
      return override();
    }
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 80,
    );
    if (picked == null) {
      return null;
    }
    return picked.readAsBytes();
  }

  Future<void> _routeGuestToSignIn() async {
    if (widget.authService != null || _hasLiveFirebase) {
      try {
        await _authService.signOut();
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
    final shellSignIn = MainShellScope.maybeOf(context)?.requestSignIn;
    if (shellSignIn != null) {
      shellSignIn();
      return;
    }
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => LoginScreen(
          authService: (widget.authService != null || _hasLiveFirebase)
              ? _authService
              : null,
          firebaseAvailable: widget.firebaseAvailable,
        ),
      ),
      (route) => false,
    );
  }

  Future<void> _openEditProfileDialog(AppStateController appState) async {
    final displayName = appState.fullName.trim().isNotEmpty
        ? appState.fullName.trim()
        : (appState.email.isNotEmpty
            ? appState.email.split('@').first
            : AppLocalizations.of(context).t('guestProfileName'));
    final result = await showDialog<
        ({
          String name,
          String phone,
          String plate,
          Uint8List? avatarBytes,
          bool clearAvatar,
        })>(
      context: context,
      builder: (_) => _EditProfileDialog(
        initialName: appState.fullName,
        email: appState.email,
        initialPhone: appState.phone,
        initialPlate: appState.defaultPlateNumber,
        initialAvatarBytes: appState.avatarBytes,
        initialPhotoUrl: appState.photoUrl,
        initials: _initials(displayName),
        onPickAvatar: _pickAvatarBytes,
      ),
    );

    if (result != null && mounted) {
      appState.updateProfile(
        fullName: result.name,
        phone: result.phone,
        defaultPlateNumber: result.plate,
        allowEmptyPhone: true,
        avatarBytes: result.avatarBytes,
        clearAvatar: result.clearAvatar,
      );
      final targetUid = _currentFirebaseUser?.uid ?? appState.activeUid;
      if (targetUid != null &&
          targetUid.isNotEmpty &&
          !appState.isGuest &&
          (widget.authService != null || _hasLiveFirebase)) {
        try {
          await _authService.updateUserProfileFields(
            uid: targetUid,
            fullName: result.name,
            phone: result.phone,
            plateNumber: result.plate,
          );
        } catch (_) {
          // Local per-UID copy remains persisted; retry Firestore when online.
        }
      }
      if (!mounted) {
        return;
      }
      _showSnackBar(AppLocalizations.of(context).t('profileUpdated'));
    }
  }

  Future<void> _openVehicleDialog(
    AppStateController appState, {
    SavedVehicle? existing,
  }) async {
    final result = await showDialog<({String plate, String label, bool isDefault})>(
      context: context,
      builder: (_) => _VehicleEditorDialog(existing: existing),
    );

    if (result != null && mounted) {
      if (existing == null) {
        appState.addVehicle(
          plateNumber: result.plate,
          label: result.label,
          setAsDefault: result.isDefault,
        );
        _showSnackBar(AppLocalizations.of(context).t('vehicleAdded'));
      } else {
        appState.updateVehicle(
          id: existing.id,
          plateNumber: result.plate,
          label: result.label,
        );
        _showSnackBar(AppLocalizations.of(context).t('vehicleUpdated'));
      }
    }
  }

  Future<void> _openAddCardDialog(AppStateController appState) async {
    final result = await showDialog<
        ({String brand, String number, String expiry, bool setAsDefault})>(
      context: context,
      builder: (_) => const _AddPaymentCardDialog(),
    );

    if (result != null && mounted) {
      appState.addMockCard(
        brand: result.brand,
        cardNumberOrLast4: result.number,
        expiry: result.expiry,
        setAsDefault: result.setAsDefault,
      );
      _showSnackBar(AppLocalizations.of(context).t('cardAdded'));
    }
  }

  void _openHelpAboutDialog() {
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.t('aboutTitle')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.t('aboutVersionHeading'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Text(l10n.t('aboutBulletCad')),
              const SizedBox(height: 6),
              Text(l10n.t('aboutBulletGrace')),
              const SizedBox(height: 6),
              Text(l10n.t('aboutBulletSupport')),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.t('close')),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogOut() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.t('logOut')),
        content: Text(l10n.t('logOutConfirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.t('cancel')),
          ),
          FilledButton(
            key: const Key('confirm_logout_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.occupiedColor,
              foregroundColor: Colors.white,
            ),
            child: Text(l10n.t('logOut')),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) {
      return;
    }

    if (widget.authService != null || _hasLiveFirebase) {
      try {
        await _authService.signOut();
      } catch (_) {
        // Continue invoking local sign-out callback cleanly.
      }
    }
    if (!mounted) {
      return;
    }
    AppStateScope.maybeOf(context)?.resetUserSession();
    widget.onSignedOut?.call();
  }

  String _initials(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) {
      return '?';
    }
    if (parts.length == 1) {
      return parts.first[0].toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('settingsTitle')),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                // 1. Profile Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SectionHeader(
                          title: l10n.t('profile'),
                          icon: Icons.person_outline_rounded,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Builder(
                              builder: (context) {
                                final displayName =
                                    appState.fullName.trim().isNotEmpty
                                        ? appState.fullName.trim()
                                        : (appState.isGuest
                                            ? l10n.t('guestProfileName')
                                            : (appState.email.isNotEmpty
                                                ? appState.email.split('@').first
                                                : l10n.t('guestProfileName')));
                                final localAvatar = appState.avatarBytes;
                                final hasLocalAvatar = !appState.isGuest &&
                                    localAvatar != null &&
                                    localAvatar.isNotEmpty;
                                final photo = appState.photoUrl?.trim() ?? '';
                                final hasNetworkPhoto = !appState.isGuest &&
                                    !hasLocalAvatar &&
                                    photo.startsWith('https://');
                                final ImageProvider? avatarImage = hasLocalAvatar
                                    ? MemoryImage(localAvatar)
                                    : (hasNetworkPhoto
                                        ? NetworkImage(photo)
                                        : null);
                                return CircleAvatar(
                                  radius: 28,
                                  backgroundColor: colorScheme.primaryContainer,
                                  foregroundImage: avatarImage,
                                  onForegroundImageError:
                                      avatarImage != null ? (_, _) {} : null,
                                  child: Text(
                                    _initials(displayName),
                                    style: TextStyle(
                                      color: colorScheme.onPrimaryContainer,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 18,
                                    ),
                                  ),
                                );
                              },
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          appState.fullName.trim().isNotEmpty
                                              ? appState.fullName.trim()
                                              : (appState.isGuest
                                                  ? l10n.t('guestProfileName')
                                                  : (appState.email.isNotEmpty
                                                      ? appState.email
                                                          .split('@')
                                                          .first
                                                      : l10n.t(
                                                          'guestProfileName',
                                                        ))),
                                          style: textTheme.titleMedium?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (appState.isGuest) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          key: const Key('guest_status_badge'),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppTheme.availableColor
                                                .withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(999),
                                            border: Border.all(
                                              color: AppTheme.availableColor
                                                  .withValues(alpha: 0.45),
                                            ),
                                          ),
                                          child: Text(
                                            l10n.t('guestModeBadge'),
                                            style: const TextStyle(
                                              color: AppTheme.availableColor,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  if (!appState.isGuest &&
                                      appState.email.trim().isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      appState.email.trim(),
                                      style: textTheme.bodySmall?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 2),
                                  Text(
                                    appState.isGuest
                                        ? l10n.t('guestProfileHint')
                                        : (appState.phone.trim().isNotEmpty
                                            ? appState.phone.trim()
                                            : l10n.t('noPhoneAdded')),
                                    style: textTheme.bodySmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                      fontStyle: !appState.isGuest &&
                                              appState.phone.trim().isEmpty
                                          ? FontStyle.italic
                                          : FontStyle.normal,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            if (!appState.isGuest)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.secondaryContainer,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  appState.defaultPlateNumber.isNotEmpty
                                      ? l10n.defaultPlateLabel(
                                          appState.defaultPlateNumber,
                                        )
                                      : l10n.t('noDefaultPlate'),
                                  style: TextStyle(
                                    color: colorScheme.onSecondaryContainer,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    fontFamily:
                                        appState.defaultPlateNumber.isNotEmpty
                                            ? 'monospace'
                                            : null,
                                  ),
                                ),
                              ),
                            if (appState.isGuest)
                              FilledButton.icon(
                                key: const Key('guest_profile_sign_in_button'),
                                onPressed: _routeGuestToSignIn,
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppTheme.availableColor,
                                  foregroundColor: const Color(0xFF060A0B),
                                ),
                                icon: const Icon(Icons.login_rounded, size: 18),
                                label: Text(l10n.t('signInButton')),
                              )
                            else
                              OutlinedButton.icon(
                                key: const Key('edit_profile_button'),
                                onPressed: () =>
                                    _openEditProfileDialog(appState),
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                label: Text(l10n.t('editProfile')),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // 2. My Vehicles Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SectionHeader(
                          title: l10n.t('myVehicles'),
                          icon: Icons.directions_car_filled_outlined,
                          action: TextButton.icon(
                            key: const Key('add_vehicle_button'),
                            onPressed: () => _openVehicleDialog(appState),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: Text(l10n.t('addVehicle')),
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (appState.vehicles.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              l10n.t('noVehicles'),
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          )
                        else
                          ...appState.vehicles.map(
                            (vehicle) => _VehicleRow(
                              vehicle: vehicle,
                              onSetDefault: () =>
                                  appState.setDefaultVehicle(vehicle.id),
                              onEdit: () => _openVehicleDialog(
                                appState,
                                existing: vehicle,
                              ),
                              onDelete: () =>
                                  appState.deleteVehicle(vehicle.id),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // 3. Payment Methods Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SectionHeader(
                          title: l10n.t('paymentMethods'),
                          icon: Icons.account_balance_wallet_outlined,
                          action: TextButton.icon(
                            key: const Key('add_payment_card_button'),
                            onPressed: () => _openAddCardDialog(appState),
                            icon: const Icon(Icons.add_card_rounded, size: 18),
                            label: Text(l10n.t('addCard')),
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (appState.paymentMethods.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              l10n.t('noPaymentMethods'),
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          )
                        else
                          ...appState.paymentMethods.map(
                            (method) => _PaymentMethodRow(
                              method: method,
                              canRemove: true,
                              onSetDefault: () =>
                                  appState.setDefaultPaymentMethod(method.id),
                              onRemove: () =>
                                  appState.removePaymentMethod(method.id),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // 4. Appearance / Theme Mode Card (Light / Dark / System)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SectionHeader(
                          title: l10n.t('appearance'),
                          icon: Icons.palette_outlined,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n.t('themeDescription'),
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _ThemeOptionButton(
                                key: const Key('theme_mode_light'),
                                label: l10n.t('themeLight'),
                                icon: Icons.light_mode_outlined,
                                selected: appState.themeMode == ThemeMode.light,
                                onTap: () =>
                                    appState.setThemeMode(ThemeMode.light),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _ThemeOptionButton(
                                key: const Key('theme_mode_dark'),
                                label: l10n.t('themeDark'),
                                icon: Icons.dark_mode_outlined,
                                selected: appState.themeMode == ThemeMode.dark,
                                onTap: () =>
                                    appState.setThemeMode(ThemeMode.dark),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _ThemeOptionButton(
                                key: const Key('theme_mode_system'),
                                label: l10n.t('themeSystem'),
                                icon: Icons.brightness_auto_outlined,
                                selected:
                                    appState.themeMode == ThemeMode.system,
                                onTap: () =>
                                    appState.setThemeMode(ThemeMode.system),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // 5. Preferences & Support Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                          child: _SectionHeader(
                            title: l10n.t('preferences'),
                            icon: Icons.tune_rounded,
                          ),
                        ),
                        SwitchListTile(
                          key: const Key('pref_booking_reminders'),
                          value: appState.bookingRemindersEnabled,
                          onChanged: appState.setBookingRemindersEnabled,
                          title: Text(l10n.t('bookingReminders')),
                          subtitle: Text(l10n.t('bookingRemindersSub')),
                        ),
                        SwitchListTile(
                          key: const Key('pref_grace_alerts'),
                          value: appState.gracePeriodAlertsEnabled,
                          onChanged: appState.setGracePeriodAlertsEnabled,
                          title: Text(l10n.t('graceAlerts')),
                          subtitle: Text(l10n.t('graceAlertsSub')),
                        ),
                        SwitchListTile(
                          key: const Key('pref_ev_updates'),
                          value: appState.evChargingUpdatesEnabled,
                          onChanged: appState.setEvChargingUpdatesEnabled,
                          title: Text(l10n.t('evUpdates')),
                          subtitle: Text(l10n.t('evUpdatesSub')),
                        ),
                        const Divider(height: 12),
                        Builder(
                          builder: (tileContext) {
                            final isDark = Theme.of(tileContext).brightness ==
                                Brightness.dark;
                            final activeOption =
                                AppLocalizations.supportedLanguages.firstWhere(
                              (opt) => opt.code == appState.languageCode,
                              orElse: () =>
                                  AppLocalizations.supportedLanguages[1],
                            );
                            final subtitleText = appState.isAutoLanguage
                                ? '${l10n.t('languageAuto')} • ${activeOption.nativeName}'
                                : activeOption.nativeName;
                            final badgeText = appState.isAutoLanguage
                                ? 'AUTO'
                                : activeOption.shortCode;
                            final isRtl = Directionality.of(tileContext) ==
                                TextDirection.rtl;
                            const emerald = Color(0xFF00C676);

                            return ListTile(
                              key: const Key('settings_language_tile'),
                              leading: const Icon(Icons.translate_rounded),
                              title: Text(
                                l10n.t('language'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                subtitleText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: emerald.withValues(
                                        alpha: isDark ? 0.16 : 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: emerald.withValues(
                                          alpha: isDark ? 0.45 : 0.35,
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      badgeText,
                                      style: TextStyle(
                                        color: isDark
                                            ? const Color(0xFF46FF88)
                                            : const Color(0xFF047857),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.4,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    isRtl
                                        ? Icons.chevron_left_rounded
                                        : Icons.chevron_right_rounded,
                                  ),
                                ],
                              ),
                              onTap: () =>
                                  _openLanguagePickerSheet(context, appState),
                            );
                          },
                        ),
                        const Divider(height: 12),
                        ListTile(
                          key: const Key('help_about_tile'),
                          leading: const Icon(Icons.help_outline_rounded),
                          title: Text(l10n.t('helpAbout')),
                          subtitle: Text(l10n.t('helpAboutSub')),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _openHelpAboutDialog,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_isOwnerUser) ...[
                  const SizedBox(height: 14),
                  Card(
                    key: const Key('open_owner_dashboard_card'),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: colorScheme.primaryContainer,
                        child: Icon(
                          Icons.admin_panel_settings_rounded,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                      title: Text(
                        l10n.t('openOwnerDashboard'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(l10n.t('openOwnerDashboardSubtitle')),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: _openOwnerDashboard,
                    ),
                  ),
                ],
                const SizedBox(height: 18),

                // 6. Log Out Button
                OutlinedButton.icon(
                  key: const Key('logout_button'),
                  onPressed: _confirmLogOut,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.occupiedColor,
                    side: const BorderSide(color: AppTheme.occupiedColor),
                    minimumSize: const Size.fromHeight(50),
                  ),
                  icon: const Icon(Icons.logout_rounded),
                  label: Text(l10n.t('logOut')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openLanguagePickerSheet(
    BuildContext context,
    AppStateController appState,
  ) async {
    final outerIsDark = Theme.of(context).brightness == Brightness.dark;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: outerIsDark ? const Color(0xFF141620) : Colors.white,
      barrierColor: Colors.black.withValues(alpha: outerIsDark ? 0.56 : 0.36),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(
          color: outerIsDark
              ? Colors.white.withValues(alpha: 0.10)
              : AppTheme.lightHairline,
        ),
      ),
      builder: (sheetContext) {
        final sheetState =
            AppStateScope.maybeOf(sheetContext) ?? appState;
        final sheetL10n = AppLocalizations.of(sheetContext);
        final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
        final primaryText = isDark ? Colors.white : const Color(0xFF0A0A0A);
        final handleColor = isDark
            ? Colors.white.withValues(alpha: 0.22)
            : Colors.black.withValues(alpha: 0.18);

        return Directionality(
          textDirection: sheetL10n.textDirection,
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: handleColor,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          sheetL10n.t('language'),
                          style: TextStyle(
                            color: primaryText,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: sheetL10n.t('close'),
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: Icon(
                          Icons.close_rounded,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF52525B),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _buildLanguageOption(
                    sheetContext,
                    optionKey: const Key('language_auto'),
                    label: sheetL10n.t('languageAuto'),
                    subtitle: sheetL10n.t('languageAutoSub'),
                    codeBadge: 'AUTO',
                    selected: sheetState.isAutoLanguage,
                    onSelected: () {
                      sheetState.setLanguageCode('auto');
                      Navigator.of(sheetContext).pop();
                    },
                  ),
                  const SizedBox(height: 12),
                  _buildLanguageOption(
                    sheetContext,
                    optionKey: const Key('language_en'),
                    label: 'English',
                    codeBadge: 'EN',
                    selected: !sheetState.isAutoLanguage &&
                        sheetState.languageCode == 'en',
                    onSelected: () {
                      sheetState.setLanguageCode('en');
                      Navigator.of(sheetContext).pop();
                    },
                  ),
                  const SizedBox(height: 12),
                  _buildLanguageOption(
                    sheetContext,
                    optionKey: const Key('language_tr'),
                    label: 'Türkçe',
                    codeBadge: 'TR',
                    selected: !sheetState.isAutoLanguage &&
                        sheetState.languageCode == 'tr',
                    onSelected: () {
                      sheetState.setLanguageCode('tr');
                      Navigator.of(sheetContext).pop();
                    },
                  ),
                  const SizedBox(height: 12),
                  _buildLanguageOption(
                    sheetContext,
                    optionKey: const Key('language_ar'),
                    label: 'العربية',
                    codeBadge: 'AR',
                    selected: !sheetState.isAutoLanguage &&
                        sheetState.languageCode == 'ar',
                    onSelected: () {
                      sheetState.setLanguageCode('ar');
                      Navigator.of(sheetContext).pop();
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLanguageOption(
    BuildContext context, {
    required Key optionKey,
    required String label,
    String? subtitle,
    required String codeBadge,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    const emerald = Color(0xFF00C676);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryText = isDark ? Colors.white : const Color(0xFF0A0A0A);
    final secondaryText =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF52525B);
    final tileBg = selected
        ? emerald.withValues(alpha: isDark ? 0.14 : 0.10)
        : (isDark ? const Color(0xFF0E1018) : const Color(0xFFF7F7F5));
    final borderColor = selected
        ? emerald
        : (isDark
            ? Colors.white.withValues(alpha: 0.10)
            : AppTheme.lightHairline);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: optionKey,
        onTap: onSelected,
        borderRadius: BorderRadius.circular(12),
        splashColor: emerald.withValues(alpha: 0.12),
        highlightColor: emerald.withValues(alpha: 0.06),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 12, 10),
          decoration: BoxDecoration(
            color: tileBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: borderColor,
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: primaryText,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: secondaryText,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: selected
                      ? emerald.withValues(alpha: 0.18)
                      : (isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : const Color(0xFFEFEFEA)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  codeBadge,
                  style: TextStyle(
                    color: selected
                        ? (isDark
                            ? const Color(0xFF46FF88)
                            : const Color(0xFF047857))
                        : secondaryText,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: selected
                    ? emerald
                    : secondaryText.withValues(alpha: 0.55),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget? action;

  const _SectionHeader({
    required this.title,
    required this.icon,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 20, color: colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
        ),
        ?action,
      ],
    );
  }
}

class _VehicleRow extends StatelessWidget {
  final SavedVehicle vehicle;
  final VoidCallback onSetDefault;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _VehicleRow({
    required this.vehicle,
    required this.onSetDefault,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: vehicle.isDefault
            ? colorScheme.primaryContainer.withAlpha(85)
            : colorScheme.surfaceContainerHighest.withAlpha(75),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: vehicle.isDefault
              ? colorScheme.primary
              : colorScheme.outlineVariant,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: vehicle.isDefault ? null : onSetDefault,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          vehicle.plateNumber,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      if (vehicle.isDefault) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            l10n.t('defaultBadge'),
                            style: TextStyle(
                              color: colorScheme.onPrimary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    vehicle.label,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
          ),
          if (!vehicle.isDefault)
            TextButton(
              key: Key('set_default_vehicle_${vehicle.id}'),
              onPressed: onSetDefault,
              child: Text(l10n.t('useVehicle')),
            ),
          IconButton(
            key: Key('edit_vehicle_${vehicle.id}'),
            tooltip: l10n.t('editVehicle'),
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, size: 19),
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            key: Key('delete_vehicle_${vehicle.id}'),
            tooltip: l10n.t('deleteVehicle'),
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline_rounded, size: 19),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

class _PaymentMethodRow extends StatelessWidget {
  final SavedPaymentMethod method;
  final bool canRemove;
  final VoidCallback onSetDefault;
  final VoidCallback onRemove;

  const _PaymentMethodRow({
    required this.method,
    required this.canRemove,
    required this.onSetDefault,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final icon = method.kind == PaymentMethodKind.wallet
        ? Icons.account_balance_wallet_rounded
        : Icons.credit_card_rounded;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: method.isDefault
            ? colorScheme.primaryContainer.withAlpha(85)
            : colorScheme.surfaceContainerHighest.withAlpha(75),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: method.isDefault
              ? colorScheme.primary
              : colorScheme.outlineVariant,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: InkWell(
              onTap: method.isDefault ? null : onSetDefault,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          method.displayName,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      if (method.isDefault) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            l10n.t('defaultBadge'),
                            style: TextStyle(
                              color: colorScheme.onPrimary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (method.expiry.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      method.kind == PaymentMethodKind.wallet
                          ? method.expiry
                          : l10n.expiresLabel(method.expiry),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!method.isDefault)
            TextButton(
              key: Key('set_default_payment_${method.id}'),
              onPressed: onSetDefault,
              child: Text(l10n.t('defaultBadge')),
            ),
          if (canRemove)
            IconButton(
              key: Key('remove_payment_${method.id}'),
              tooltip: l10n.t('removePaymentMethod'),
              onPressed: onRemove,
              icon: const Icon(Icons.delete_outline_rounded, size: 19),
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }
}

class _ThemeOptionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeOptionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
        decoration: BoxDecoration(
          color: selected
              ? colorScheme.primaryContainer
              : colorScheme.surfaceContainerHighest.withAlpha(80),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? colorScheme.primary : colorScheme.outlineVariant,
            width: selected ? 1.6 : 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 20,
              color: selected
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditProfileDialog extends StatefulWidget {
  final String initialName;
  final String email;
  final String initialPhone;
  final String initialPlate;
  final Uint8List? initialAvatarBytes;
  final String? initialPhotoUrl;
  final String initials;
  final Future<Uint8List?> Function() onPickAvatar;

  const _EditProfileDialog({
    required this.initialName,
    required this.email,
    required this.initialPhone,
    required this.initialPlate,
    required this.initials,
    required this.onPickAvatar,
    this.initialAvatarBytes,
    this.initialPhotoUrl,
  });

  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _plateController;
  Uint8List? _selectedAvatarBytes;
  bool _clearAvatar = false;
  bool _isPickingPhoto = false;
  String? _photoError;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _phoneController = TextEditingController(text: widget.initialPhone);
    _plateController = TextEditingController(text: widget.initialPlate);
    _selectedAvatarBytes = widget.initialAvatarBytes;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _plateController.dispose();
    super.dispose();
  }

  Future<void> _handlePickPhoto() async {
    if (_isPickingPhoto) {
      return;
    }
    setState(() {
      _isPickingPhoto = true;
      _photoError = null;
    });
    try {
      final bytes = await widget.onPickAvatar();
      if (!mounted) {
        return;
      }
      if (bytes != null && bytes.isNotEmpty) {
        setState(() {
          _selectedAvatarBytes = bytes;
          _clearAvatar = false;
        });
      }
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _photoError = AppLocalizations.of(context).t('photoPickFailed');
      });
    } finally {
      if (mounted) {
        setState(() => _isPickingPhoto = false);
      }
    }
  }

  void _handleRemovePhoto() {
    setState(() {
      _selectedAvatarBytes = null;
      _clearAvatar = true;
      _photoError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final hasLocalAvatar =
        _selectedAvatarBytes != null && _selectedAvatarBytes!.isNotEmpty;
    final networkUrl = widget.initialPhotoUrl?.trim() ?? '';
    final hasNetworkPhoto =
        !_clearAvatar && !hasLocalAvatar && networkUrl.startsWith('https://');
    final ImageProvider? avatarImage = hasLocalAvatar
        ? MemoryImage(_selectedAvatarBytes!)
        : (hasNetworkPhoto ? NetworkImage(networkUrl) : null);
    final hasAnyPhoto = hasLocalAvatar || hasNetworkPhoto;

    return AlertDialog(
      title: Text(l10n.t('editProfile')),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Avatar picker preview
              Center(
                child: Column(
                  children: [
                    GestureDetector(
                      onTap: _handlePickPhoto,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          CircleAvatar(
                            key: const Key('edit_profile_avatar_preview'),
                            radius: 38,
                            backgroundColor: colorScheme.primaryContainer,
                            foregroundImage: avatarImage,
                            onForegroundImageError:
                                avatarImage != null ? (_, _) {} : null,
                            child: Text(
                              widget.initials,
                              style: TextStyle(
                                color: colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.w800,
                                fontSize: 22,
                              ),
                            ),
                          ),
                          PositionedDirectional(
                            end: -2,
                            bottom: -2,
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: AppTheme.availableColor,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colorScheme.surface,
                                  width: 2,
                                ),
                              ),
                              child: _isPickingPhoto
                                  ? const Padding(
                                      padding: EdgeInsets.all(6),
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Color(0xFF060A0B),
                                      ),
                                    )
                                  : const Icon(
                                      Icons.camera_alt_rounded,
                                      size: 14,
                                      color: Color(0xFF060A0B),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          key: const Key('pick_profile_photo_button'),
                          onPressed: _isPickingPhoto ? null : _handlePickPhoto,
                          icon: const Icon(
                            Icons.photo_library_outlined,
                            size: 16,
                          ),
                          label: Text(l10n.t('changePhoto')),
                        ),
                        if (hasAnyPhoto)
                          TextButton.icon(
                            key: const Key('remove_profile_photo_button'),
                            onPressed: _handleRemovePhoto,
                            style: TextButton.styleFrom(
                              foregroundColor: AppTheme.occupiedColor,
                            ),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 16,
                            ),
                            label: Text(l10n.t('removePhoto')),
                          ),
                      ],
                    ),
                    if (_photoError != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        _photoError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppTheme.occupiedColor,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (widget.email.trim().isNotEmpty) ...[
                TextFormField(
                  key: const Key('edit_profile_email_field'),
                  initialValue: widget.email.trim(),
                  readOnly: true,
                  enabled: false,
                  decoration: InputDecoration(
                    labelText: l10n.t('accountEmailReadOnly'),
                    prefixIcon: const Icon(Icons.email_outlined),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                key: const Key('edit_profile_name_field'),
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: l10n.t('fullName'),
                  prefixIcon: const Icon(Icons.person_outline_rounded),
                ),
                validator: (value) {
                  if ((value ?? '').trim().isEmpty) {
                    return l10n.t('fullNameRequired');
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('edit_profile_phone_field'),
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: l10n.t('phoneNumber'),
                  prefixIcon: const Icon(Icons.phone_outlined),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('edit_profile_plate_field'),
                controller: _plateController,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: l10n.t('defaultVehiclePlate'),
                  prefixIcon: const Icon(Icons.directions_car_outlined),
                ),
                validator: (value) {
                  final trimmed = (value ?? '').trim();
                  if (trimmed.isNotEmpty && trimmed.length < 3) {
                    return l10n.t('plateMinChars');
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.t('cancel')),
        ),
        FilledButton(
          key: const Key('save_profile_button'),
          onPressed: () {
            if (_formKey.currentState?.validate() == true) {
              Navigator.of(context).pop((
                name: _nameController.text,
                phone: _phoneController.text,
                plate: _plateController.text,
                avatarBytes: _clearAvatar ? null : _selectedAvatarBytes,
                clearAvatar: _clearAvatar,
              ));
            }
          },
          child: Text(l10n.t('saveChanges')),
        ),
      ],
    );
  }
}

class _VehicleEditorDialog extends StatefulWidget {
  final SavedVehicle? existing;

  const _VehicleEditorDialog({this.existing});

  @override
  State<_VehicleEditorDialog> createState() => _VehicleEditorDialogState();
}

class _VehicleEditorDialogState extends State<_VehicleEditorDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _plateController;
  late final TextEditingController _labelController;
  late bool _setAsDefault;

  @override
  void initState() {
    super.initState();
    _plateController =
        TextEditingController(text: widget.existing?.plateNumber ?? '');
    _labelController = TextEditingController(text: widget.existing?.label ?? '');
    _setAsDefault = widget.existing?.isDefault ?? false;
  }

  @override
  void dispose() {
    _plateController.dispose();
    _labelController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isCreate = widget.existing == null;
    return AlertDialog(
      title: Text(isCreate ? l10n.t('addVehicle') : l10n.t('editVehicle')),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('vehicle_dialog_plate_field'),
                controller: _plateController,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: l10n.t('licensePlateLabel'),
                  hintText: l10n.t('licensePlateHint'),
                  prefixIcon: const Icon(Icons.pin_outlined),
                ),
                validator: (value) {
                  final trimmed = (value ?? '').trim();
                  if (trimmed.length < 3) {
                    return l10n.t('minThreeChars');
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('vehicle_dialog_label_field'),
                controller: _labelController,
                decoration: InputDecoration(
                  labelText: l10n.t('vehicleLabel'),
                  hintText: l10n.t('vehicleLabelHint'),
                  prefixIcon: const Icon(Icons.directions_car_outlined),
                ),
              ),
              if (isCreate) ...[
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _setAsDefault,
                  title: Text(l10n.t('setAsDefaultVehicle')),
                  onChanged: (value) =>
                      setState(() => _setAsDefault = value ?? false),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.t('cancel')),
        ),
        FilledButton(
          key: const Key('confirm_save_vehicle_button'),
          onPressed: () {
            if (_formKey.currentState?.validate() == true) {
              Navigator.of(context).pop((
                plate: _plateController.text,
                label: _labelController.text,
                isDefault: _setAsDefault,
              ));
            }
          },
          child: Text(l10n.t('saveVehicle')),
        ),
      ],
    );
  }
}

class _AddPaymentCardDialog extends StatefulWidget {
  const _AddPaymentCardDialog();

  @override
  State<_AddPaymentCardDialog> createState() => _AddPaymentCardDialogState();
}

class _AddPaymentCardDialogState extends State<_AddPaymentCardDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _numberController = TextEditingController();
  final TextEditingController _expiryController =
      TextEditingController(text: '10/29');
  String _selectedBrand = 'Visa';
  bool _setAsDefault = true;

  @override
  void dispose() {
    _numberController.dispose();
    _expiryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.t('addPaymentCard')),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _selectedBrand,
                decoration: InputDecoration(
                  labelText: l10n.t('cardNetwork'),
                  prefixIcon: const Icon(Icons.credit_card_rounded),
                ),
                items: const <DropdownMenuItem<String>>[
                  DropdownMenuItem(value: 'Visa', child: Text('Visa')),
                  DropdownMenuItem(
                    value: 'Mastercard',
                    child: Text('Mastercard'),
                  ),
                  DropdownMenuItem(value: 'Troy', child: Text('Troy')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _selectedBrand = value);
                  }
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('card_number_input'),
                controller: _numberController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: l10n.t('cardNumberOrLast4'),
                  hintText: l10n.t('cardNumberHint'),
                  prefixIcon: const Icon(Icons.numbers_rounded),
                ),
                validator: (value) {
                  final digits = (value ?? '').replaceAll(RegExp(r'\D'), '');
                  if (digits.length < 4) {
                    return l10n.t('cardNumberMinDigits');
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('card_expiry_input'),
                controller: _expiryController,
                decoration: InputDecoration(
                  labelText: l10n.t('expiryMmYy'),
                  prefixIcon: const Icon(Icons.date_range_rounded),
                ),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _setAsDefault,
                title: Text(l10n.t('useAsDefaultPayment')),
                onChanged: (value) =>
                    setState(() => _setAsDefault = value ?? true),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.t('cancel')),
        ),
        FilledButton(
          key: const Key('confirm_add_card_button'),
          onPressed: () {
            if (_formKey.currentState?.validate() == true) {
              Navigator.of(context).pop((
                brand: _selectedBrand,
                number: _numberController.text,
                expiry: _expiryController.text,
                setAsDefault: _setAsDefault,
              ));
            }
          },
          child: Text(l10n.t('saveCard')),
        ),
      ],
    );
  }
}
