import 'package:flutter/material.dart';

import '../core/app_localizations.dart';
import '../core/app_state_controller.dart';

/// Compact, accessible pill language selector displaying a globe icon, active
/// native code (`TR`, `EN`, `AR`), and a popup menu listing `Türkçe`, `English`,
/// and `العربية` without country flags.
class LanguageMenuButton extends StatelessWidget {
  /// Optional key applied to the [PopupMenuButton].
  final Key? buttonKey;

  /// Optional key prefix applied to individual menu items (`<prefix>_tr`, `_en`, `_ar`).
  final String itemKeyPrefix;

  /// Whether to render the elevated bordered pill surface (for Welcome/Login).
  /// When `false`, renders a compact AppBar-friendly button.
  final bool pillStyle;

  /// Creates a [LanguageMenuButton].
  const LanguageMenuButton({
    super.key,
    this.buttonKey,
    this.itemKeyPrefix = 'lang_option',
    this.pillStyle = true,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final appState = AppStateScope.maybeOf(context);
    if (appState == null) {
      return const SizedBox.shrink();
    }

    final colorScheme = Theme.of(context).colorScheme;
    final activeCode = l10n.languageCode;
    final isAuto = appState.isAutoLanguage;
    final activeOption = AppLocalizations.supportedLanguages.firstWhere(
      (option) => option.code == activeCode,
      orElse: () => AppLocalizations.supportedLanguages[1],
    );
    final selectedMenuValue = isAuto ? 'auto' : activeCode;
    final badgeCode = isAuto ? 'AUTO' : activeOption.shortCode;

    final child = Container(
      padding: pillStyle
          ? const EdgeInsets.symmetric(horizontal: 11, vertical: 6)
          : const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: pillStyle
          ? BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: colorScheme.outlineVariant),
            )
          : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.language_rounded,
            size: pillStyle ? 16 : 18,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 5),
          Text(
            badgeCode,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: colorScheme.onSurface,
            ),
          ),
          if (pillStyle) ...[
            const SizedBox(width: 2),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: colorScheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );

    return Semantics(
      button: true,
      label: l10n.t('language'),
      value: isAuto ? l10n.t('languageAuto') : activeOption.nativeName,
      child: PopupMenuButton<String>(
        key: buttonKey,
        tooltip: l10n.t('language'),
        initialValue: selectedMenuValue,
        position: PopupMenuPosition.under,
        color: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF141620)
            : colorScheme.surface,
        elevation: 4,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: Theme.of(context).brightness == Brightness.dark
                ? Colors.white.withValues(alpha: 0.12)
                : colorScheme.outlineVariant,
          ),
        ),
        onSelected: (code) => appState.setLanguageCode(code),
        itemBuilder: (menuContext) {
          final menuColors = Theme.of(menuContext).colorScheme;
          return <PopupMenuEntry<String>>[
            PopupMenuItem<String>(
              key: Key('${itemKeyPrefix}_auto'),
              value: 'auto',
              child: Row(
                children: [
                  SizedBox(
                    width: 20,
                    child: isAuto
                        ? Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: menuColors.primary,
                          )
                        : null,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.t('languageAuto'),
                      style: TextStyle(
                        fontWeight: isAuto ? FontWeight.w700 : FontWeight.w500,
                        color: isAuto
                            ? menuColors.primary
                            : menuColors.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    activeOption.shortCode,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: menuColors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const PopupMenuDivider(height: 6),
            ...AppLocalizations.supportedLanguages.map((option) {
              final isSelected = !isAuto && option.code == activeCode;
              return PopupMenuItem<String>(
                key: Key('${itemKeyPrefix}_${option.code}'),
                value: option.code,
                child: Row(
                  children: [
                    SizedBox(
                      width: 20,
                      child: isSelected
                          ? Icon(
                              Icons.check_rounded,
                              size: 18,
                              color: menuColors.primary,
                            )
                          : null,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        option.nativeName,
                        style: TextStyle(
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected
                              ? menuColors.primary
                              : menuColors.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      option.shortCode,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: menuColors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ];
        },
        child: child,
      ),
    );
  }
}
