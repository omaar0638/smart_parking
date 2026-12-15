import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/app_localizations.dart';
import '../widgets/app_theme.dart';

/// Official **Parq** logo emblem rendered from `assets/icon/parq_icon.png`
/// inside a crisp rounded frame.
class ParqEmblem extends StatelessWidget {
  /// Bounding square dimension in logical pixels.
  final double size;

  /// Corner radius for [ClipRRect] framing.
  final double borderRadius;

  /// Creates a [ParqEmblem].
  const ParqEmblem({
    super.key,
    this.size = 96,
    this.borderRadius = 20,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Image.asset(
        'assets/icon/parq_icon.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
      ),
    );
  }
}

/// Purely automatic 2.8-second intro splash screen for **Parq** with zero
/// tap gestures or skip controls, transitioning smoothly into [nextScreen].
class SplashScreen extends StatefulWidget {
  /// Target root screen displayed once the intro sequence completes.
  final Widget nextScreen;

  /// Creates a [SplashScreen].
  const SplashScreen({
    super.key,
    required this.nextScreen,
  });

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const int _totalMs = 2800;
  static const int _transitionTriggerMs = 2500;

  late final AnimationController _controller;
  late final Animation<double> _emblemOpacity;
  late final Animation<double> _emblemScale;
  late final Animation<double> _radarProgress;
  late final Animation<double> _wordmarkOpacity;
  late final Animation<double> _wordmarkSlide;
  late final Animation<double> _progressLine;

  bool _hasTriggeredNavigation = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _totalMs),
    );

    // 0.0s – 1.0s: scale-up + fade-in of the Parq emblem.
    _emblemOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 1.0 / 2.8, curve: Curves.easeOut),
    );
    _emblemScale = Tween<double>(begin: 0.78, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 1.0 / 2.8, curve: Curves.easeOutCubic),
      ),
    );
    _radarProgress = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.05, 2.3 / 2.8, curve: Curves.easeOut),
    );

    // 0.8s – 2.0s: upward fade-in of wordmark, tagline, and progress bar.
    _wordmarkOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.8 / 2.8, 1.7 / 2.8, curve: Curves.easeOut),
    );
    _wordmarkSlide = Tween<double>(begin: 16.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.8 / 2.8, 1.8 / 2.8, curve: Curves.easeOutCubic),
      ),
    );
    _progressLine = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.8 / 2.8, 2.0 / 2.8, curve: Curves.easeInOutCubic),
    );

    _controller.addListener(_checkNavigationThreshold);
    _controller.forward();
  }

  void _checkNavigationThreshold() {
    if (_hasTriggeredNavigation || !mounted) {
      return;
    }
    if (_controller.value >= _transitionTriggerMs / _totalMs) {
      _hasTriggeredNavigation = true;
      Navigator.of(context).pushReplacement(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 300),
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, _, _) => widget.nextScreen,
          transitionsBuilder: (_, animation, _, child) {
            return FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeInOut,
              ),
              child: child,
            );
          },
        ),
      );
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_checkNavigationThreshold);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context);
    final background =
        isDark ? AppTheme.darkBackground : AppTheme.lightBackground;
    final textPrimary =
        isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary;
    final textSecondary =
        isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary;
    final trackColor = isDark
        ? Colors.white.withAlpha(20)
        : const Color(0xFFE2E8F0);

    return IgnorePointer(
      child: Scaffold(
        backgroundColor: background,
        body: Center(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final pulseT = _radarProgress.value;
              final ring1Radius = 56.0 + 74.0 * pulseT;
              final ring1Alpha =
                  ((1.0 - pulseT).clamp(0.0, 1.0) * 76).round();
              final pulseT2 = ((pulseT - 0.28) / 0.72).clamp(0.0, 1.0);
              final ring2Radius = 52.0 + 62.0 * pulseT2;
              final ring2Alpha =
                  ((1.0 - pulseT2).clamp(0.0, 1.0) * 52).round();

              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 220,
                    height: 170,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (ring1Alpha > 0)
                          Container(
                            width: ring1Radius * 2,
                            height: ring1Radius * 2,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppTheme.availableColor
                                    .withAlpha(ring1Alpha),
                                width: 1.5,
                              ),
                            ),
                          ),
                        if (pulseT > 0.28 && ring2Alpha > 0)
                          Container(
                            width: ring2Radius * 2,
                            height: ring2Radius * 2,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppTheme.availableColor
                                    .withAlpha(ring2Alpha),
                                width: 1.2,
                              ),
                            ),
                          ),
                        Opacity(
                          opacity: _emblemOpacity.value,
                          child: Transform.scale(
                            scale: _emblemScale.value,
                            child: const ParqEmblem(
                              size: 104,
                              borderRadius: 20,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Opacity(
                    opacity: _wordmarkOpacity.value,
                    child: Transform.translate(
                      offset: Offset(0, _wordmarkSlide.value),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Parq',
                            style: GoogleFonts.ibmPlexSansArabic(
                              color: textPrimary,
                              fontSize: 34,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.6,
                              height: 1.1,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            l10n.t('appTagline'),
                            style: GoogleFonts.ibmPlexSansArabic(
                              color: textSecondary,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.4,
                            ),
                          ),
                          const SizedBox(height: 22),
                          Container(
                            width: 144,
                            height: 3,
                            decoration: BoxDecoration(
                              color: trackColor,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            alignment: AlignmentDirectional.centerStart,
                            child: FractionallySizedBox(
                              widthFactor: _progressLine.value,
                              child: Container(
                                height: 3,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(99),
                                  gradient: const LinearGradient(
                                    colors: <Color>[
                                      AppTheme.darkPrimaryAccent,
                                      AppTheme.availableColor,
                                    ],
                                  ),
                                  boxShadow: <BoxShadow>[
                                    BoxShadow(
                                      color: AppTheme.availableColor
                                          .withAlpha(110),
                                      blurRadius: 8,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
