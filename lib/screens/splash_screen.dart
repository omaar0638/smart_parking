import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_localizations.dart';

/// Official **Parq** logo emblem rendered directly from `assets/icon/parq_icon.png`
/// (bold white `Q` with `#00C676` emerald dot on the lower right).
class ParqEmblem extends StatelessWidget {
  /// Bounding square dimension in logical pixels.
  final double size;

  /// Corner radius for [ClipRRect] framing when [seamlessDarkFade] is `false`.
  final double borderRadius;

  /// Feathers the dark background margin seamlessly onto `#0B0C12`.
  final bool seamlessDarkFade;

  /// Creates a [ParqEmblem].
  const ParqEmblem({
    super.key,
    this.size = 96,
    this.borderRadius = 20,
    this.seamlessDarkFade = false,
  });

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      'assets/icon/parq_icon.png',
      key: const Key('parq_emblem_image'),
      width: size,
      height: size,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
    );

    if (seamlessDarkFade) {
      return ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => const RadialGradient(
          colors: <Color>[
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: <double>[0.0, 0.56, 0.94],
        ).createShader(bounds),
        child: image,
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: image,
    );
  }
}

/// 3.0-second minimal smart-navigation splash screen for **Parq**.
///
/// Features:
/// - Solid Carbon Black (`#0B0C12`) base with subtle edge vignette
/// - Ultra-minimal vector city street/map contour lines (`0.75–1px` muted white
///   at ~`4.5%–6.2%` opacity), gently faded during `0.0s–1.2s`
/// - Barely-there emerald/mint ambient glow centered directly behind `Q.`
/// - Exact geometric white `Q` monogram with emerald `#00C676` dot (`qEnter` + `dotPop`)
/// - `Parq.` wordmark with emerald period & `Find • Reserve • Park` tagline (`slideUpFade`)
/// - Strictly centered vertically & horizontally across mobile and desktop/web
/// - Auto-navigates via `Navigator.pushReplacement` + `450ms` [FadeTransition] at `3.0s`.
class ParqSplashScreen extends StatefulWidget {
  /// Destination widget displayed once the 3-second splash completes.
  final Widget nextScreen;

  /// Creates a [ParqSplashScreen].
  const ParqSplashScreen({
    super.key,
    required this.nextScreen,
  });

  @override
  State<ParqSplashScreen> createState() => _ParqSplashScreenState();
}

class _ParqSplashScreenState extends State<ParqSplashScreen>
    with SingleTickerProviderStateMixin {
  static const Color _carbonBlack = Color(0xFF0B0C12);
  static const Color _electricEmerald = Color(0xFF00C676);
  static const Color _neonMint = Color(0xFF46FF88);

  static const int _totalIntroMs = 2900;

  late final AnimationController _controller;
  late final Animation<double> _mapFade;
  late final Animation<double> _glowEnter;
  late final Animation<double> _qEnter;
  late final Animation<double> _dotPopScale;
  late final Animation<double> _dotPopOpacity;
  late final Animation<double> _wordmarkSlideFade;
  late final Animation<double> _taglineSlideFade;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _totalIntroMs),
    );

    // Subtle street contour fade-in: 0.0s – 1.8s, settles cleanly before hold.
    _mapFade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 1800 / _totalIntroMs, curve: Curves.easeOut),
    );

    // Emerald ambient glow breathes in synchronously: 0.0s – 1.9s, then holds still.
    _glowEnter = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 1900 / _totalIntroMs, curve: Curves.easeOutCubic),
    );

    // Q monogram: 0.0s – 0.95s, smooth scale 0.86 → 1.0 + fade with easeOutCubic.
    _qEnter = CurvedAnimation(
      parent: _controller,
      curve: const Interval(
        0.0,
        950 / _totalIntroMs,
        curve: Curves.easeOutCubic,
      ),
    );

    // Monogram emerald dot: 0.50s – 1.25s, subtle crisp pop (0.0 → ~1.18 → 1.0).
    _dotPopScale = CurvedAnimation(
      parent: _controller,
      curve: const Interval(
        500 / _totalIntroMs,
        1250 / _totalIntroMs,
        curve: Curves.easeOutBack,
      ),
    );
    _dotPopOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(
        500 / _totalIntroMs,
        800 / _totalIntroMs,
        curve: Curves.easeOut,
      ),
    );

    // "Parq" wordmark: 0.95s – 1.75s, slide up +10px → 0px + fade.
    _wordmarkSlideFade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(
        950 / _totalIntroMs,
        1750 / _totalIntroMs,
        curve: Curves.easeOutCubic,
      ),
    );

    // "Find • Reserve • Park" tagline: 1.30s – 2.20s, slide up +10px → 0px + fade.
    // All elements hold completely still from 2.2s – 2.9s.
    _taglineSlideFade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(
        1300 / _totalIntroMs,
        2200 / _totalIntroMs,
        curve: Curves.easeOutCubic,
      ),
    );

    _controller.addStatusListener(_handleStatusChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _controller.forward(from: 0.0);
    });
  }

  void _handleStatusChanged(AnimationStatus status) {
    if (status != AnimationStatus.completed || _hasNavigated) {
      return;
    }
    if (!mounted) {
      return;
    }
    _hasNavigated = true;
    Navigator.pushReplacement(
      context,
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, _, _) => widget.nextScreen,
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: Curves.easeInOut,
          ),
          child: child,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatusChanged);
    _controller.dispose();
    super.dispose();
  }

  TextSpan _buildTaglineSpan(String text) {
    final separator = text.contains('•') ? '•' : (text.contains('·') ? '·' : null);
    if (separator == null) {
      return TextSpan(text: text);
    }
    final parts = text.split(separator);
    final spans = <InlineSpan>[];
    for (int i = 0; i < parts.length; i++) {
      spans.add(TextSpan(text: parts[i]));
      if (i < parts.length - 1) {
        spans.add(
          TextSpan(
            text: separator,
            style: const TextStyle(color: _electricEmerald),
          ),
        );
      }
    }
    return TextSpan(children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: _carbonBlack,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Minimal vector city street / map contour lines (no external assets/blurs).
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  key: const Key('parq_splash_map_contour'),
                  painter: _SubtleMapContourPainter(
                    repaint: _mapFade,
                    opacityAnimation: _mapFade,
                  ),
                ),
              ),
            ),
          ),

          // 2. Smooth edge fade + understated vignette toward screen edges.
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.center,
                    radius: 0.98,
                    stops: const <double>[0.34, 0.74, 1.0],
                    colors: <Color>[
                      Colors.transparent,
                      _carbonBlack.withValues(alpha: 0.58),
                      const Color(0xFF06070B).withValues(alpha: 0.96),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 3. Gentle center readability cushion so street lines recess behind logo stack.
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.center,
                    radius: 0.46,
                    stops: const <double>[0.0, 0.58, 1.0],
                    colors: <Color>[
                      _carbonBlack.withValues(alpha: 0.64),
                      _carbonBlack.withValues(alpha: 0.28),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 4. Subtle emerald ambient RadialGradient centered directly behind Q.
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.center,
                    radius: 0.68,
                    stops: const <double>[0.0, 0.48, 1.0],
                    colors: <Color>[
                      _electricEmerald.withValues(alpha: 0.14),
                      _electricEmerald.withValues(alpha: 0.045),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 5. Strictly centered logo stage, wordmark, and tagline across all viewports.
          SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 240,
                      height: 168,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          // Emerald ambient glow breathes in synchronously (0.0–1.9s),
                          // then holds completely still during 2.2s–2.9s settle phase.
                          AnimatedBuilder(
                            animation: _glowEnter,
                            builder: (context, child) {
                              final t = _glowEnter.value;
                              final breathe = math.sin(t * math.pi) * 0.08;
                              final glowScale = 0.88 + 0.12 * t + breathe;
                              final glowOpacity = (t * 0.94 + breathe * 0.7)
                                  .clamp(0.0, 1.0);

                              return Transform.scale(
                                scale: glowScale,
                                child: Opacity(
                                  key: const Key('parq_splash_ambient_glow'),
                                  opacity: glowOpacity,
                                  child: child,
                                ),
                              );
                            },
                            child: Container(
                              width: 240,
                              height: 240,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: <Color>[
                                    _neonMint.withValues(alpha: 0.15),
                                    _electricEmerald.withValues(alpha: 0.06),
                                    Colors.transparent,
                                  ],
                                  stops: const <double>[0.0, 0.48, 1.0],
                                ),
                              ),
                            ),
                          ),

                          // Geometric white Q monogram + emerald dot (qEnter + dotPop).
                          AnimatedBuilder(
                            animation: _controller,
                            builder: (context, _) {
                              final qT = _qEnter.value;
                              final qOpacity = qT.clamp(0.0, 1.0);
                              final qScale = 0.86 + 0.14 * qT;
                              final qTranslateY = 8.0 * (1.0 - qT);

                              return Opacity(
                                key: const Key('parq_splash_q_opacity'),
                                opacity: qOpacity,
                                child: Transform.translate(
                                  offset: Offset(0, qTranslateY),
                                  child: Transform.scale(
                                    scale: qScale,
                                    child: RepaintBoundary(
                                      child: CustomPaint(
                                        key: const Key(
                                          'parq_splash_q_monogram',
                                        ),
                                        size: const Size.square(128),
                                        painter: _ParqQMonogramPainter(
                                          repaint: _controller,
                                          dotScale: _dotPopScale,
                                          dotOpacity: _dotPopOpacity,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Clean "Parq" wordmark (no trailing green dot).
                    AnimatedBuilder(
                      animation: _wordmarkSlideFade,
                      builder: (context, child) {
                        final t = _wordmarkSlideFade.value;
                        return Opacity(
                          key: const Key('parq_splash_wordmark_opacity'),
                          opacity: t.clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(0, 10.0 * (1.0 - t)),
                            child: child,
                          ),
                        );
                      },
                      child: const Text(
                        'Parq',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 40,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.9,
                          height: 1.0,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // "Find • Reserve • Park" tagline (slideUpFade).
                    AnimatedBuilder(
                      animation: _taglineSlideFade,
                      builder: (context, child) {
                        final t = _taglineSlideFade.value;
                        return Opacity(
                          key: const Key('parq_splash_tagline_opacity'),
                          opacity: t.clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(0, 10.0 * (1.0 - t)),
                            child: child,
                          ),
                        );
                      },
                      child: Text.rich(
                        _buildTaglineSpan(l10n.t('taglineFindReservePark')),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Renders the exact SVG geometric white `Q` monogram and independently popped
/// emerald `#00C676` dot from `Parq 3s Cinematic Splash Preview_2.html`.
class _ParqQMonogramPainter extends CustomPainter {
  static const Color _electricEmerald = Color(0xFF00C676);

  final Animation<double> dotScale;
  final Animation<double> dotOpacity;

  const _ParqQMonogramPainter({
    required Listenable repaint,
    required this.dotScale,
    required this.dotOpacity,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 140.0;
    final sy = size.height / 140.0;

    canvas.save();
    canvas.scale(sx, sy);

    final qPath = Path()
      ..fillType = PathFillType.evenOdd
      // Outer Q path:
      // M64 16 C34.1766 16 10 40.1766 10 70 C10 99.8234 34.1766 124 64 124
      // H106.5 L88.8 106.3 C108.5 96.6 118 74.5 118 70 C118 40.1766 93.8234 16 64 16 Z
      ..moveTo(64, 16)
      ..cubicTo(34.1766, 16, 10, 40.1766, 10, 70)
      ..cubicTo(10, 99.8234, 34.1766, 124, 64, 124)
      ..lineTo(106.5, 124)
      ..lineTo(88.8, 106.3)
      ..cubicTo(108.5, 96.6, 118, 74.5, 118, 70)
      ..cubicTo(118, 40.1766, 93.8234, 16, 64, 16)
      ..close()
      // Inner counter path:
      // M64 36.5 C82.5015 36.5 97.5 51.4985 97.5 70 C97.5 77.7 94.9 84.8 90.5 90.5
      // L75.4 75.4 L60.8 90 L76.1 103.3 C72.3 103.4 68.2 103.5 64 103.5
      // C45.4985 103.5 30.5 88.5015 30.5 70 C30.5 51.4985 45.4985 36.5 64 36.5 Z
      ..moveTo(64, 36.5)
      ..cubicTo(82.5015, 36.5, 97.5, 51.4985, 97.5, 70)
      ..cubicTo(97.5, 77.7, 94.9, 84.8, 90.5, 90.5)
      ..lineTo(75.4, 75.4)
      ..lineTo(60.8, 90)
      ..lineTo(76.1, 103.3)
      ..cubicTo(72.3, 103.4, 68.2, 103.5, 64, 103.5)
      ..cubicTo(45.4985, 103.5, 30.5, 88.5015, 30.5, 70)
      ..cubicTo(30.5, 51.4985, 45.4985, 36.5, 64, 36.5)
      ..close();

    canvas.drawPath(
      qPath,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );

    // Emerald dot at (118, 115), radius 11.5 with dotPop scale & opacity.
    final opacity = dotOpacity.value.clamp(0.0, 1.0);
    final scale = math.max(0.0, dotScale.value);
    if (opacity > 0.005 && scale > 0.005) {
      canvas.drawCircle(
        const Offset(118, 115),
        11.5 * scale,
        Paint()
          ..color = _electricEmerald.withValues(alpha: opacity)
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ParqQMonogramPainter oldDelegate) => false;
}

/// Renders ultra-minimal vector city street blocks, arterial curves, and quiet
/// roundabout contours for the dark smart-navigation splash background.
///
/// Uses only lightweight `Canvas` paths (`1.0–1.2px`) with zero blurs, external
/// map tiles, or image assets so rendering stays crisp and smooth on low-end
/// Android devices and wide desktop/web viewports alike.
class _SubtleMapContourPainter extends CustomPainter {
  final Animation<double> opacityAnimation;

  const _SubtleMapContourPainter({
    required Listenable repaint,
    required this.opacityAnimation,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final t = opacityAnimation.value.clamp(0.0, 1.0);
    if (t <= 0.005) {
      return;
    }

    final w = size.width;
    final h = size.height;

    final secondaryPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.10 * t)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final primaryPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.14 * t)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    // 1. Subtle tilted urban street grid spanning full viewport (mobile & desktop).
    canvas.save();
    canvas.translate(w * 0.5, h * 0.5);
    canvas.rotate(-0.22);

    final diag = math.sqrt(w * w + h * h);
    final halfSpan = diag * 0.62;
    final blockStep = math.max(58.0, math.min(w, h) * 0.145);

    final int gridCount = (halfSpan / blockStep).ceil();
    for (int i = -gridCount; i <= gridCount; i++) {
      final pos = i * blockStep;
      final isMajor = i % 3 == 0;
      final paint = isMajor ? primaryPaint : secondaryPaint;

      // Occasional subtle break creates organic city-block gaps instead of rigid graph paper.
      if (!isMajor && i.abs() % 2 == 1) {
        canvas.drawLine(
          Offset(pos, -halfSpan),
          Offset(pos, -blockStep * 0.6),
          paint,
        );
        canvas.drawLine(
          Offset(pos, blockStep * 0.8),
          Offset(pos, halfSpan),
          paint,
        );
      } else {
        canvas.drawLine(Offset(pos, -halfSpan), Offset(pos, halfSpan), paint);
      }

      if (!isMajor && (i + 1).abs() % 3 == 1) {
        canvas.drawLine(
          Offset(-halfSpan, pos),
          Offset(-blockStep * 1.1, pos),
          paint,
        );
        canvas.drawLine(
          Offset(blockStep * 0.9, pos),
          Offset(halfSpan, pos),
          paint,
        );
      } else {
        canvas.drawLine(Offset(-halfSpan, pos), Offset(halfSpan, pos), paint);
      }
    }

    // Subtle inset rectangular city-block contours for authentic navigation feel.
    const blockInset = 8.5;
    final blocks = <(int, int, int, int)>[
      (-4, -3, 2, 1),
      (2, -4, 1, 2),
      (-3, 2, 2, 1),
      (1, 2, 2, 1),
      (-5, 0, 1, 2),
      (3, -1, 1, 2),
    ];
    for (final (col, row, spanX, spanY) in blocks) {
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          col * blockStep + blockInset,
          row * blockStep + blockInset,
          spanX * blockStep - blockInset * 2,
          spanY * blockStep - blockInset * 2,
        ),
        const Radius.circular(6),
      );
      canvas.drawRRect(rect, secondaryPaint);
    }

    canvas.restore();

    // 2. Gently curving arterial avenues & ring-road contours.
    final upperArtery = Path()
      ..moveTo(-w * 0.08, h * 0.24)
      ..cubicTo(
        w * 0.22,
        h * 0.14,
        w * 0.56,
        h * 0.30,
        w * 1.08,
        h * 0.12,
      );
    canvas.drawPath(upperArtery, primaryPaint);

    final lowerArtery = Path()
      ..moveTo(-w * 0.06, h * 0.80)
      ..cubicTo(
        w * 0.30,
        h * 0.68,
        w * 0.66,
        h * 0.88,
        w * 1.08,
        h * 0.72,
      );
    canvas.drawPath(lowerArtery, primaryPaint);

    final diagonalFeederA = Path()
      ..moveTo(w * 0.14, -h * 0.05)
      ..quadraticBezierTo(w * 0.24, h * 0.38, w * 0.06, h * 1.05);
    canvas.drawPath(diagonalFeederA, secondaryPaint);

    final diagonalFeederB = Path()
      ..moveTo(w * 0.86, -h * 0.05)
      ..quadraticBezierTo(w * 0.74, h * 0.54, w * 0.94, h * 1.05);
    canvas.drawPath(diagonalFeederB, secondaryPaint);

    // 3. Quiet circular plaza / roundabout contours off-center (top-left & bottom-right).
    final baseUnit = math.min(w, h);
    final plazaTopLeft = Offset(w * 0.22, h * 0.21);
    canvas.drawCircle(plazaTopLeft, baseUnit * 0.042, primaryPaint);
    canvas.drawCircle(plazaTopLeft, baseUnit * 0.068, secondaryPaint);

    final plazaBottomRight = Offset(w * 0.78, h * 0.79);
    canvas.drawCircle(plazaBottomRight, baseUnit * 0.048, primaryPaint);
    canvas.drawCircle(plazaBottomRight, baseUnit * 0.076, secondaryPaint);
  }

  @override
  bool shouldRepaint(covariant _SubtleMapContourPainter oldDelegate) => false;
}
