import 'dart:math' as math;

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

/// Purely automatic 2.75-second kinetic intro splash screen for **Parq**
/// with zero tap gestures or skip controls, transitioning smoothly into
/// [nextScreen].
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
  static const int _totalMs = 2750;
  static const int _transitionTriggerMs = 2500;

  late final AnimationController _controller;
  late final Animation<double> _sweepProgress;
  late final Animation<double> _contractProgress;
  late final Animation<double> _emblemOpacity;
  late final Animation<double> _emblemScale;
  late final Animation<double> _glowPulse;
  late final Animation<double> _wordmarkOpacity;
  late final Animation<double> _wordmarkSlide;
  late final _ParqKineticLogoPainter _kineticPainter;

  bool _hasTriggeredNavigation = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _totalMs),
    );

    // 0.00 – 0.58: Emerald kinetic line starts beneath emblem and sweeps 0°–360°.
    _sweepProgress = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.58, curve: Curves.easeInOutCubic),
    );

    // 0.56 – 0.84: Sweep ring curves & contracts smoothly into the emblem frame.
    _contractProgress = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.56, 0.84, curve: Curves.easeOutCubic),
    );

    // 0.22 – 0.68: Smooth scale + fade-in of assets/icon/parq_icon.png emblem.
    _emblemOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.22, 0.66, curve: Curves.easeOut),
    );
    _emblemScale = Tween<double>(begin: 0.82, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.22, 0.72, curve: Curves.easeOutCubic),
      ),
    );

    // 0.76 – 1.00: Subtle emerald glow pulse + wordmark fade-in.
    _glowPulse = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.76, 1.0, curve: Curves.easeInOut),
    );
    _wordmarkOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.62, 0.90, curve: Curves.easeOut),
    );
    _wordmarkSlide = Tween<double>(begin: 12.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.62, 0.92, curve: Curves.easeOutCubic),
      ),
    );

    _kineticPainter = _ParqKineticLogoPainter(
      repaint: _controller,
      sweepAnimation: _sweepProgress,
      contractAnimation: _contractProgress,
      glowAnimation: _glowPulse,
      emeraldColor: AppTheme.availableColor,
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
        ? Colors.white.withAlpha(22)
        : const Color(0xFFE2E8F0);
    _kineticPainter.trackColor = trackColor;

    return IgnorePointer(
      child: Scaffold(
        backgroundColor: background,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 196,
                height: 196,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    RepaintBoundary(
                      child: CustomPaint(
                        key: const Key('splash_kinetic_painter'),
                        size: const Size(196, 196),
                        painter: _kineticPainter,
                      ),
                    ),
                    AnimatedBuilder(
                      animation: _controller,
                      child: const ParqEmblem(
                        size: 104,
                        borderRadius: 22,
                      ),
                      builder: (context, emblemChild) {
                        return Opacity(
                          opacity: _emblemOpacity.value,
                          child: Transform.scale(
                            scale: _emblemScale.value,
                            child: emblemChild,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              AnimatedBuilder(
                animation: _controller,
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
                  ],
                ),
                builder: (context, wordmarkChild) {
                  return Opacity(
                    opacity: _wordmarkOpacity.value,
                    child: Transform.translate(
                      offset: Offset(0, _wordmarkSlide.value),
                      child: wordmarkChild,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ParqKineticLogoPainter extends CustomPainter {
  final Animation<double> sweepAnimation;
  final Animation<double> contractAnimation;
  final Animation<double> glowAnimation;
  final Color emeraldColor;
  Color trackColor = const Color(0xFFE2E8F0);

  final Paint _trackPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  final Paint _arcPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  final Paint _glowPaint = Paint()
    ..style = PaintingStyle.stroke
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);

  final Paint _tipPaint = Paint()..style = PaintingStyle.fill;

  _ParqKineticLogoPainter({
    required Listenable repaint,
    required this.sweepAnimation,
    required this.contractAnimation,
    required this.glowAnimation,
    required this.emeraldColor,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final sweepT = sweepAnimation.value;
    final contractT = contractAnimation.value;
    final glowT = glowAnimation.value;
    final center = Offset(size.width / 2, size.height / 2);

    // Outer orbital ring contracts down into the 104x104 rounded emblem frame.
    const double startHalfExtent = 78.0;
    const double emblemHalfExtent = 54.0;
    final double halfExtent =
        startHalfExtent + (emblemHalfExtent - startHalfExtent) * contractT;

    const double startCorner = startHalfExtent;
    const double emblemCorner = 24.0;
    final double cornerRadius =
        startCorner + (emblemCorner - startCorner) * contractT;

    final rect = Rect.fromCenter(
      center: center,
      width: halfExtent * 2,
      height: halfExtent * 2,
    );

    // Subtle track fading out as the kinetic ring locks into the logo frame.
    final trackAlpha =
        ((1.0 - contractT).clamp(0.0, 1.0) * trackColor.a).clamp(0.0, 1.0);
    if (trackAlpha > 0.01) {
      _trackPaint
        ..color = trackColor.withValues(alpha: trackAlpha)
        ..strokeWidth = 2.0;
      canvas.drawCircle(center, startHalfExtent, _trackPaint);
    }

    if (sweepT > 0.005) {
      // Phase 1: sweep 0°–360° starting directly beneath the emblem (pi / 2).
      const double startAngle = math.pi / 2;
      final double sweepAngle = (2 * math.pi) * sweepT.clamp(0.0, 1.0);

      // Glow intensity swells during Phase 3 pulse, then settles crisply.
      final pulseWave = math.sin(glowT * math.pi).clamp(0.0, 1.0);
      final glowAlpha = (0.16 + 0.34 * pulseWave) * (0.4 + 0.6 * sweepT);
      _glowPaint
        ..color = emeraldColor.withValues(alpha: glowAlpha.clamp(0.0, 1.0))
        ..strokeWidth = 6.0 + 4.0 * pulseWave;

      _arcPaint
        ..color = emeraldColor
        ..strokeWidth = 3.2 - 0.8 * contractT;

      if (contractT < 0.02) {
        canvas.drawArc(rect, startAngle, sweepAngle, false, _glowPaint);
        canvas.drawArc(rect, startAngle, sweepAngle, false, _arcPaint);

        if (sweepT < 0.99) {
          final tipAngle = startAngle + sweepAngle;
          final tipOffset = Offset(
            center.dx + math.cos(tipAngle) * halfExtent,
            center.dy + math.sin(tipAngle) * halfExtent,
          );
          _tipPaint.color = emeraldColor;
          canvas.drawCircle(tipOffset, 3.8, _tipPaint);
        }
      } else {
        final rrect = RRect.fromRectAndRadius(
          rect,
          Radius.circular(cornerRadius),
        );
        canvas.drawRRect(rrect, _glowPaint);
        canvas.drawRRect(rrect, _arcPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ParqKineticLogoPainter oldDelegate) {
    return oldDelegate.emeraldColor != emeraldColor ||
        oldDelegate.trackColor != trackColor;
  }
}
