import 'package:flutter/material.dart';

import '../core/app_localizations.dart';
import '../screens/home/main_shell_screen.dart';
import 'app_theme.dart';

/// Shows a themed dialog informing a Guest user that an account is required
/// to complete a parking reservation, offering **Sign In** and
/// **Continue Browsing** actions.
Future<void> showGuestBookingRestrictedDialog(
  BuildContext context, {
  VoidCallback? onSignIn,
}) {
  final l10n = AppLocalizations.of(context);
  final resolvedSignIn = onSignIn ?? MainShellScope.maybeOf(context)?.requestSignIn;

  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
      final surface = isDark ? const Color(0xFF141620) : AppTheme.lightSurface;
      final border = isDark ? const Color(0xFF262A36) : AppTheme.lightHairline;
      final titleColor =
          isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary;
      final bodyColor =
          isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary;

      return AlertDialog(
        key: const Key('guest_booking_restricted_dialog'),
        backgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: border),
        ),
        icon: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppTheme.availableColor.withValues(alpha: 0.14),
            border: Border.all(
              color: AppTheme.availableColor.withValues(alpha: 0.4),
            ),
          ),
          child: const Icon(
            Icons.lock_person_outlined,
            color: AppTheme.availableColor,
            size: 26,
          ),
        ),
        title: Text(
          l10n.t('guestBookingRequiredTitle'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w800,
            fontSize: 19,
          ),
        ),
        content: Text(
          l10n.t('guestBookingRequiredMessage'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: bodyColor,
            fontSize: 14,
            height: 1.45,
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actionsPadding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        actions: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                key: const Key('guest_prompt_sign_in_button'),
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  resolvedSignIn?.call();
                },
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.availableColor,
                  foregroundColor: const Color(0xFF060A0B),
                  minimumSize: const Size(double.infinity, 48),
                ),
                icon: const Icon(Icons.login_rounded, size: 19),
                label: Text(l10n.t('signInButton')),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                key: const Key('guest_prompt_continue_browsing_button'),
                onPressed: () => Navigator.of(dialogContext).pop(),
                style: OutlinedButton.styleFrom(
                  backgroundColor:
                      isDark ? const Color(0xFF1B1F2A) : AppTheme.lightElevatedCard,
                  foregroundColor: titleColor,
                  side: BorderSide(color: border),
                  minimumSize: const Size(double.infinity, 46),
                ),
                child: Text(l10n.t('continueBrowsing')),
              ),
            ],
          ),
        ],
      );
    },
  );
}
